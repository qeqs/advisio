# Настройка инфраструктуры в Яндекс.Облаке для Advisio Display Service

## Обзор

Для управления большим количеством устройств (500+) рекомендуется использовать Яндекс.Облако с автоматизированной инфраструктурой.

## Архитектура в Яндекс.Облаке

### Компоненты:

1. **VPN Gateway** - центральная точка подключения устройств
2. **Load Balancer** - распределение нагрузки
3. **Managed PostgreSQL** - база данных устройств
4. **Compute Instances** - API серверы
5. **Object Storage** - хранение изображений и логов
6. **Monitoring** - мониторинг и алерты

## 1. Создание VPN Gateway

### Terraform конфигурация:

```hcl
# vpn-gateway.tf
terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
      version = "~> 0.84"
    }
  }
}

provider "yandex" {
  token     = var.yc_token
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = var.zone
}

# VPC сеть
resource "yandex_vpc_network" "advisio-network" {
  name = "advisio-network"
}

# Подсеть для VPN
resource "yandex_vpc_subnet" "vpn-subnet" {
  name           = "vpn-subnet"
  network_id     = yandex_vpc_network.advisio-network.id
  v4_cidr_blocks = ["10.0.0.0/24"]
  zone           = var.zone
}

# Подсеть для API серверов
resource "yandex_vpc_subnet" "api-subnet" {
  name           = "api-subnet"
  network_id     = yandex_vpc_network.advisio-network.id
  v4_cidr_blocks = ["10.0.1.0/24"]
  zone           = var.zone
}

# VPN Gateway
resource "yandex_vpc_gateway" "vpn-gateway" {
  name = "advisio-vpn-gateway"
  
  shared_egress_gateway {}
}

# Таблица маршрутизации
resource "yandex_vpc_route_table" "vpn-routes" {
  name       = "vpn-routes"
  network_id = yandex_vpc_network.advisio-network.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.vpn-gateway.id
  }
}

# Привязка таблицы маршрутизации к подсети
resource "yandex_vpc_subnet" "vpn-subnet" {
  name           = "vpn-subnet"
  network_id     = yandex_vpc_network.advisio-network.id
  v4_cidr_blocks = ["10.0.0.0/24"]
  zone           = var.zone
  route_table_id = yandex_vpc_route_table.vpn-routes.id
}
```

### Настройка WireGuard на VPN Gateway:

```bash
#!/bin/bash
# setup-vpn-gateway.sh

# Установка WireGuard
apt-get update
apt-get install -y wireguard iptables

# Генерация ключей сервера
wg genkey | tee /etc/wireguard/private.key | wg pubkey > /etc/wireguard/public.key

# Конфигурация WireGuard сервера
cat > /etc/wireguard/wg0.conf << 'EOF'
[Interface]
PrivateKey = $(cat /etc/wireguard/private.key)
Address = 10.0.0.1/24
ListenPort = 51820
SaveConfig = true

# Включение IP forwarding
PostUp = echo 1 > /proc/sys/net/ipv4/ip_forward
PostUp = iptables -A FORWARD -i wg0 -j ACCEPT
PostUp = iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -o eth0 -j MASQUERADE
EOF

# Запуск WireGuard
systemctl enable wg-quick@wg0
systemctl start wg-quick@wg0

# Настройка firewall
ufw allow 51820/udp
ufw allow 22/tcp
ufw enable
```

## 2. Создание API серверов

### Terraform для API серверов:

```hcl
# api-servers.tf

# Instance Group для API серверов
resource "yandex_compute_instance_group" "api-servers" {
  name                = "advisio-api-servers"
  folder_id           = var.folder_id
  service_account_id  = yandex_iam_service_account.api-sa.id
  deletion_protection = false

  instance_template {
    platform_id = "standard-v1"
    
    resources {
      cores         = 2
      memory        = 4
      core_fraction = 20
    }

    boot_disk {
      mode = "READ_WRITE"
      initialize_params {
        image_id = var.api_image_id
        size     = 20
      }
    }

    network_interface {
      network_id = yandex_vpc_network.advisio-network.id
      subnet_ids = [yandex_vpc_subnet.api-subnet.id]
      nat        = true
    }

    metadata = {
      user-data = file("${path.module}/cloud-init-api.yml")
    }
  }

  scale_policy {
    fixed_scale {
      size = 3
    }
  }

  allocation_policy {
    zone = var.zone
  }

  deploy_policy {
    max_unavailable = 1
    max_expansion   = 1
  }
}

# Load Balancer
resource "yandex_lb_network_load_balancer" "api-lb" {
  name = "advisio-api-lb"

  listener {
    name = "api-listener"
    port = 80
    external_address_spec {
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.api-tg.id

    healthcheck {
      name = "api-healthcheck"
      http_options {
        port = 80
        path = "/health"
      }
    }
  }
}

# Target Group
resource "yandex_lb_target_group" "api-tg" {
  name = "advisio-api-tg"

  target {
    subnet_id = yandex_vpc_subnet.api-subnet.id
    address   = yandex_compute_instance_group.api-servers.instances[0].network_interface[0].ip_address
  }
}
```

### Cloud-init для API серверов:

```yaml
# cloud-init-api.yml
#cloud-config
package_update: true
package_upgrade: true

packages:
  - python3
  - python3-pip
  - nginx
  - postgresql-client

users:
  - name: advisio
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC...

write_files:
  - path: /etc/nginx/sites-available/advisio-api
    content: |
      server {
          listen 80;
          server_name _;
          
          location / {
              proxy_pass http://127.0.0.1:8000;
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
          }
      }

runcmd:
  - systemctl enable nginx
  - systemctl start nginx
  - ln -s /etc/nginx/sites-available/advisio-api /etc/nginx/sites-enabled/
  - systemctl reload nginx
```

## 3. База данных PostgreSQL

### Terraform для Managed PostgreSQL:

```hcl
# database.tf

# Managed PostgreSQL кластер
resource "yandex_mdb_postgresql_cluster" "advisio-db" {
  name        = "advisio-database"
  environment = "PRODUCTION"
  network_id  = yandex_vpc_network.advisio-network.id

  config {
    version = 15
    resources {
      resource_preset_id = "s2.micro"
      disk_type_id       = "network-ssd"
      disk_size          = 20
    }
  }

  host {
    zone      = var.zone
    subnet_id = yandex_vpc_subnet.api-subnet.id
  }
}

# База данных
resource "yandex_mdb_postgresql_database" "advisio-db" {
  cluster_id = yandex_mdb_postgresql_cluster.advisio-db.id
  name       = "advisio"
  owner      = "advisio"
}

# Пользователь
resource "yandex_mdb_postgresql_user" "advisio-user" {
  cluster_id = yandex_mdb_postgresql_cluster.advisio-db.id
  name       = "advisio"
  password   = var.db_password
}
```

## 4. API сервер (FastAPI)

### Основной API код:

```python
# main.py
from fastapi import FastAPI, HTTPException, Depends
from sqlalchemy.orm import Session
from typing import List
import models
import schemas
import crud
from database import SessionLocal, engine

models.Base.metadata.create_all(bind=engine)

app = FastAPI(title="Advisio Device Management API")

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

@app.get("/health")
def health_check():
    return {"status": "healthy"}

@app.get("/api/devices", response_model=List[schemas.Device])
def get_devices(skip: int = 0, limit: int = 100, db: Session = Depends(get_db)):
    devices = crud.get_devices(db, skip=skip, limit=limit)
    return devices

@app.post("/api/devices/{device_id}/update")
def update_device_ip(device_id: str, ip_data: schemas.IPUpdate, db: Session = Depends(get_db)):
    device = crud.update_device_ip(db, device_id, ip_data.ip_address, ip_data.vpn_ip)
    if not device:
        raise HTTPException(status_code=404, detail="Device not found")
    return device

@app.post("/api/devices/{device_id}/ssh")
def execute_ssh_command(device_id: str, command: schemas.SSHCommand, db: Session = Depends(get_db)):
    device = crud.get_device(db, device_id)
    if not device:
        raise HTTPException(status_code=404, detail="Device not found")
    
    # Выполнение SSH команды
    result = execute_remote_command(device.vpn_ip, command.command)
    return {"result": result}

@app.get("/api/devices/{device_id}/logs")
def get_device_logs(device_id: str, lines: int = 100, db: Session = Depends(get_db)):
    device = crud.get_device(db, device_id)
    if not device:
        raise HTTPException(status_code=404, detail="Device not found")
    
    # Получение логов с устройства
    logs = get_remote_logs(device.vpn_ip, lines)
    return {"logs": logs}
```

## 5. Автоматизация развертывания устройств

### Ansible Playbook для массового развертывания:

```yaml
# deploy-devices.yml
---
- name: Deploy Advisio Display Service to multiple devices
  hosts: all
  become: yes
  vars:
    vpn_server: "185.129.146.54"
    vpn_port: "51820"
    api_url: "http://api.advisio.com"
  
  tasks:
    - name: Install dependencies
      apt:
        name: "{{ item }}"
        state: present
      loop:
        - python3
        - python3-pip
        - wireguard
        - openssh-server
        - network-manager
        - fbi
        - imagemagick

    - name: Generate WireGuard keys
      command: wg genkey
      register: private_key
      changed_when: false

    - name: Get public key
      command: echo "{{ private_key.stdout }}" | wg pubkey
      register: public_key
      changed_when: false

    - name: Configure WireGuard
      template:
        src: wg0.conf.j2
        dest: /etc/wireguard/wg0.conf
        mode: '0600'
      vars:
        private_key: "{{ private_key.stdout }}"
        vpn_server: "{{ vpn_server }}"
        vpn_port: "{{ vpn_port }}"

    - name: Start WireGuard
      systemd:
        name: wg-quick@wg0
        state: started
        enabled: yes

    - name: Deploy application
      copy:
        src: ../device/
        dest: /opt/advisio/device/
        owner: advisio
        group: advisio
        mode: '0755'

    - name: Start service
      systemd:
        name: advisio-display
        state: started
        enabled: yes

    - name: Register device with API
      uri:
        url: "{{ api_url }}/api/devices/register"
        method: POST
        body_format: json
        body:
          device_id: "{{ inventory_hostname }}"
          public_key: "{{ public_key.stdout }}"
          location: "{{ hostvars[inventory_hostname].location | default('Unknown') }}"
```

## 6. Мониторинг и алерты

### Prometheus конфигурация:

```yaml
# prometheus.yml
global:
  scrape_interval: 15s

scrape_configs:
  - job_name: 'advisio-devices'
    static_configs:
      - targets: ['10.0.0.2:9100', '10.0.0.3:9100', '10.0.0.4:9100']
    
  - job_name: 'advisio-api'
    static_configs:
      - targets: ['api.advisio.com:8000']

  - job_name: 'vpn-gateway'
    static_configs:
      - targets: ['10.0.0.1:9100']
```

### Grafana Dashboard:

```json
{
  "dashboard": {
    "title": "Advisio Devices Monitoring",
    "panels": [
      {
        "title": "Device Status",
        "type": "stat",
        "targets": [
          {
            "expr": "count(advisio_device_status{status=\"online\"})",
            "legendFormat": "Online Devices"
          }
        ]
      },
      {
        "title": "Network Traffic",
        "type": "graph",
        "targets": [
          {
            "expr": "rate(advisio_network_bytes_total[5m])",
            "legendFormat": "{{device_id}}"
          }
        ]
      }
    ]
  }
}
```

## 7. Масштабирование

### Автоскейлинг для API серверов:

```hcl
# autoscaling.tf

resource "yandex_compute_instance_group" "api-servers" {
  # ... существующая конфигурация ...

  scale_policy {
    auto_scale {
      initial_size = 3
      max_size     = 10
      min_size     = 2
      
      cpu_utilization_target = 70
      
      custom_rules {
        metric_name = "cpu_utilization"
        labels = {
          service = "advisio-api"
        }
        target = 70
      }
    }
  }
}
```

## 8. Безопасность

### Security Groups:

```hcl
# security.tf

resource "yandex_vpc_security_group" "api-sg" {
  name        = "advisio-api-sg"
  network_id  = yandex_vpc_network.advisio-network.id

  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["10.0.0.0/24"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
```

## 9. Развертывание

### Команды для развертывания:

```bash
# 1. Инициализация Terraform
terraform init

# 2. Планирование развертывания
terraform plan

# 3. Применение конфигурации
terraform apply

# 4. Развертывание устройств
ansible-playbook -i inventory.ini deploy-devices.yml

# 5. Проверка статуса
curl http://api.advisio.com/health
```

## 10. Мониторинг и поддержка

### Логирование:

```python
# logging.py
import logging
from yandexcloud import SDK
from yandex.cloud.logging.v1 import log_ingestion_service_pb2_grpc

# Настройка логирования в Yandex Cloud Logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)

# Отправка логов в Yandex Cloud Logging
def send_logs_to_cloud(log_data):
    sdk = SDK()
    log_service = sdk.client(log_ingestion_service_pb2_grpc.LogIngestionServiceStub)
    
    # Отправка логов
    log_service.Write(log_data)
```

Этот подход обеспечивает:
- ✅ Масштабируемость до тысяч устройств
- ✅ Высокую доступность
- ✅ Автоматическое восстановление
- ✅ Централизованное управление
- ✅ Мониторинг и алерты
- ✅ Безопасность
- ✅ Оптимизацию затрат 