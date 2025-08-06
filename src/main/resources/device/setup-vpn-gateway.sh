#!/bin/bash
# Настройка VPN Gateway для Advisio Display Service в Яндекс.Облаке

set -e

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Проверка root прав
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "Этот скрипт должен запускаться с правами root (sudo)"
        exit 1
    fi
}

# Проверка зависимостей
check_dependencies() {
    log_info "Проверка зависимостей..."
    
    # Проверка yc CLI
    if ! command -v yc &> /dev/null; then
        log_error "Yandex Cloud CLI (yc) не установлен"
        echo "Установите: https://cloud.yandex.ru/docs/cli/quickstart"
        exit 1
    fi
    
    # Проверка terraform
    if ! command -v terraform &> /dev/null; then
        log_error "Terraform не установлен"
        echo "Установите: https://www.terraform.io/downloads"
        exit 1
    fi
    
    # Проверка jq
    if ! command -v jq &> /dev/null; then
        log_error "jq не установлен"
        apt-get install -y jq
    fi
    
    log_success "Все зависимости установлены"
}

# Аутентификация в Yandex Cloud
authenticate_yc() {
    log_info "Аутентификация в Yandex Cloud..."
    
    if ! yc config list &> /dev/null; then
        log_info "Требуется настройка Yandex Cloud CLI"
        yc init
    fi
    
    # Проверка аутентификации
    if ! yc iam token list &> /dev/null; then
        log_error "Ошибка аутентификации в Yandex Cloud"
        exit 1
    fi
    
    log_success "Аутентификация успешна"
}

# Создание переменных окружения
create_variables() {
    log_info "Создание переменных окружения..."
    
    # Получение текущих настроек
    FOLDER_ID=$(yc config get folder-id)
    CLOUD_ID=$(yc config get cloud-id)
    ZONE=$(yc config get compute-default-zone)
    
    # Создание файла переменных
    cat > terraform.tfvars << EOF
# Yandex Cloud настройки
yc_token     = "$(yc iam create-token)"
cloud_id     = "$CLOUD_ID"
folder_id    = "$FOLDER_ID"
zone         = "$ZONE"

# VPN настройки
vpn_network  = "10.0.0.0/24"
vpn_port     = 51820

# API настройки
api_network  = "10.0.1.0/24"
api_instances = 3

# База данных
db_password  = "$(openssl rand -base64 32)"
EOF
    
    log_success "Переменные созданы в terraform.tfvars"
}

# Создание Terraform конфигурации
create_terraform_config() {
    log_info "Создание Terraform конфигурации..."
    
    # Основной файл
    cat > main.tf << 'EOF'
terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
      version = "~> 0.84"
    }
  }
  
  backend "s3" {
    endpoint   = "storage.yandexcloud.net"
    bucket     = "advisio-terraform-state"
    region     = "ru-central1"
    key        = "terraform.tfstate"
    
    skip_region_validation      = true
    skip_credentials_validation = true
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
  description = "Сеть для Advisio Display Service"
}

# Подсеть для VPN
resource "yandex_vpc_subnet" "vpn-subnet" {
  name           = "vpn-subnet"
  network_id     = yandex_vpc_network.advisio-network.id
  v4_cidr_blocks = [var.vpn_network]
  zone           = var.zone
}

# Подсеть для API серверов
resource "yandex_vpc_subnet" "api-subnet" {
  name           = "api-subnet"
  network_id     = yandex_vpc_network.advisio-network.id
  v4_cidr_blocks = [var.api_network]
  zone           = var.zone
}

# VPN Gateway (Compute Instance)
resource "yandex_compute_instance" "vpn-gateway" {
  name        = "advisio-vpn-gateway"
  platform_id = "standard-v1"
  zone        = var.zone

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = "fd80qm01ah03dkqb14lc"  # Ubuntu 20.04 LTS
      size     = 20
    }
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.vpn-subnet.id
    nat       = true
  }

  metadata = {
    user-data = file("${path.module}/cloud-init-vpn.yml")
  }

  scheduling_policy {
    preemptible = false
  }
}

# Service Account для API серверов
resource "yandex_iam_service_account" "api-sa" {
  name        = "advisio-api-sa"
  description = "Service account for Advisio API servers"
}

# Роли для Service Account
resource "yandex_resourcemanager_folder_iam_member" "api-sa-roles" {
  folder_id = var.folder_id
  role      = "compute.admin"
  member    = "serviceAccount:${yandex_iam_service_account.api-sa.id}"
}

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
        image_id = "fd80qm01ah03dkqb14lc"  # Ubuntu 20.04 LTS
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
      size = var.api_instances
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

  dynamic "target" {
    for_each = yandex_compute_instance_group.api-servers.instances
    content {
      subnet_id = yandex_vpc_subnet.api-subnet.id
      address   = target.value.network_interface[0].ip_address
    }
  }
}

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

# Пользователь базы данных
resource "yandex_mdb_postgresql_user" "advisio-user" {
  cluster_id = yandex_mdb_postgresql_cluster.advisio-db.id
  name       = "advisio"
  password   = var.db_password
}

# Security Group для API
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
    v4_cidr_blocks = [var.vpn_network]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# Security Group для VPN
resource "yandex_vpc_security_group" "vpn-sg" {
  name        = "advisio-vpn-sg"
  network_id  = yandex_vpc_network.advisio-network.id

  ingress {
    protocol       = "UDP"
    port           = var.vpn_port
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
EOF

    # Файл переменных
    cat > variables.tf << 'EOF'
variable "yc_token" {
  description = "Yandex Cloud OAuth token"
  type        = string
  sensitive   = true
}

variable "cloud_id" {
  description = "Yandex Cloud ID"
  type        = string
}

variable "folder_id" {
  description = "Yandex Cloud Folder ID"
  type        = string
}

variable "zone" {
  description = "Yandex Cloud Zone"
  type        = string
  default     = "ru-central1-a"
}

variable "vpn_network" {
  description = "VPN network CIDR"
  type        = string
  default     = "10.0.0.0/24"
}

variable "vpn_port" {
  description = "VPN port"
  type        = number
  default     = 51820
}

variable "api_network" {
  description = "API network CIDR"
  type        = string
  default     = "10.0.1.0/24"
}

variable "api_instances" {
  description = "Number of API instances"
  type        = number
  default     = 3
}

variable "db_password" {
  description = "Database password"
  type        = string
  sensitive   = true
}

output "vpn_gateway_ip" {
  description = "VPN Gateway external IP"
  value       = yandex_compute_instance.vpn-gateway.network_interface[0].nat_ip_address
}

output "api_lb_ip" {
  description = "API Load Balancer IP"
  value       = yandex_lb_network_load_balancer.api-lb.listener[0].external_address_spec[0].address
}

output "database_host" {
  description = "Database host"
  value       = yandex_mdb_postgresql_cluster.advisio-db.host[0].fqdn
}
EOF

    log_success "Terraform конфигурация создана"
}

# Создание Cloud-init файлов
create_cloud_init() {
    log_info "Создание Cloud-init файлов..."
    
    # Cloud-init для VPN Gateway
    cat > cloud-init-vpn.yml << 'EOF'
#cloud-config
package_update: true
package_upgrade: true

packages:
  - wireguard
  - iptables
  - ufw
  - curl
  - wget
  - python3
  - python3-pip

users:
  - name: advisio
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQC...

write_files:
  - path: /etc/wireguard/setup.sh
    content: |
      #!/bin/bash
      # Генерация ключей сервера
      wg genkey | tee /etc/wireguard/private.key | wg pubkey > /etc/wireguard/public.key
      
      # Конфигурация WireGuard сервера
      cat > /etc/wireguard/wg0.conf << 'WGEOF'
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
      WGEOF
      
      # Запуск WireGuard
      systemctl enable wg-quick@wg0
      systemctl start wg-quick@wg0
      
      # Настройка firewall
      ufw allow 51820/udp
      ufw allow 22/tcp
      ufw --force enable
      
      # Создание API для управления устройствами
      cat > /opt/advisio/vpn-api.py << 'APIEOF'
      #!/usr/bin/env python3
      from flask import Flask, request, jsonify
      import subprocess
      import json
      
      app = Flask(__name__)
      
      @app.route('/api/devices/register', methods=['POST'])
      def register_device():
          data = request.json
          device_id = data['device_id']
          public_key = data['public_key']
          
          # Добавление устройства в WireGuard
          cmd = f"wg set wg0 peer {public_key} allowed-ips 10.0.0.{device_id}/32"
          subprocess.run(cmd.split(), check=True)
          
          return jsonify({"status": "success", "vpn_ip": f"10.0.0.{device_id}"})
      
      @app.route('/api/devices/list', methods=['GET'])
      def list_devices():
          # Получение списка устройств из WireGuard
          result = subprocess.run(['wg', 'show', 'wg0', 'peers'], 
                                capture_output=True, text=True)
          return jsonify({"devices": result.stdout.split('\n')})
      
      if __name__ == '__main__':
          app.run(host='0.0.0.0', port=8080)
      APIEOF
      
      chmod +x /opt/advisio/vpn-api.py
      
      # Создание systemd сервиса для VPN API
      cat > /etc/systemd/system/vpn-api.service << 'SERVICEEOF'
      [Unit]
      Description=Advisio VPN API
      After=network.target
      
      [Service]
      Type=simple
      User=advisio
      WorkingDirectory=/opt/advisio
      ExecStart=/usr/bin/python3 /opt/advisio/vpn-api.py
      Restart=always
      
      [Install]
      WantedBy=multi-user.target
      SERVICEEOF
      
      systemctl enable vpn-api
      systemctl start vpn-api

runcmd:
  - chmod +x /etc/wireguard/setup.sh
  - /etc/wireguard/setup.sh
EOF

    # Cloud-init для API серверов
    cat > cloud-init-api.yml << 'EOF'
#cloud-config
package_update: true
package_upgrade: true

packages:
  - python3
  - python3-pip
  - nginx
  - postgresql-client
  - git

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
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          }
      }

  - path: /opt/advisio/api/requirements.txt
    content: |
      fastapi==0.104.1
      uvicorn==0.24.0
      sqlalchemy==2.0.23
      psycopg2-binary==2.9.9
      pydantic==2.5.0
      python-multipart==0.0.6

  - path: /opt/advisio/api/main.py
    content: |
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
      
      @app.get("/api/devices")
      def get_devices(skip: int = 0, limit: int = 100, db: Session = Depends(get_db)):
          devices = crud.get_devices(db, skip=skip, limit=limit)
          return devices
      
      @app.post("/api/devices/{device_id}/update")
      def update_device_ip(device_id: str, ip_data: dict, db: Session = Depends(get_db)):
          device = crud.update_device_ip(db, device_id, ip_data.get("ip_address"), ip_data.get("vpn_ip"))
          if not device:
              raise HTTPException(status_code=404, detail="Device not found")
          return device

  - path: /etc/systemd/system/advisio-api.service
    content: |
      [Unit]
      Description=Advisio API Server
      After=network.target
      
      [Service]
      Type=simple
      User=advisio
      WorkingDirectory=/opt/advisio/api
      ExecStart=/usr/bin/python3 -m uvicorn main:app --host 0.0.0.0 --port 8000
      Restart=always
      
      [Install]
      WantedBy=multi-user.target

runcmd:
  - systemctl enable nginx
  - systemctl start nginx
  - ln -s /etc/nginx/sites-available/advisio-api /etc/nginx/sites-enabled/
  - systemctl reload nginx
  - cd /opt/advisio/api && pip3 install -r requirements.txt
  - systemctl enable advisio-api
  - systemctl start advisio-api
EOF

    log_success "Cloud-init файлы созданы"
}

# Создание S3 bucket для Terraform state
create_s3_bucket() {
    log_info "Создание S3 bucket для Terraform state..."
    
    BUCKET_NAME="advisio-terraform-state"
    
    # Создание bucket
    yc storage bucket create --name $BUCKET_NAME --default-storage-class standard
    
    # Настройка версионирования
    yc storage bucket update --name $BUCKET_NAME --versioning enabled
    
    log_success "S3 bucket создан: $BUCKET_NAME"
}

# Развертывание инфраструктуры
deploy_infrastructure() {
    log_info "Развертывание инфраструктуры..."
    
    # Инициализация Terraform
    terraform init
    
    # Планирование развертывания
    terraform plan -out=tfplan
    
    # Применение конфигурации
    terraform apply tfplan
    
    log_success "Инфраструктура развернута"
}

# Получение информации о развертывании
get_deployment_info() {
    log_info "Получение информации о развертывании..."
    
    # Получение IP адресов
    VPN_IP=$(terraform output -raw vpn_gateway_ip)
    API_IP=$(terraform output -raw api_lb_ip)
    DB_HOST=$(terraform output -raw database_host)
    
    echo
    log_success "=== РАЗВЕРТЫВАНИЕ ЗАВЕРШЕНО ==="
    echo
    echo "Информация о развертывании:"
    echo "  VPN Gateway IP: $VPN_IP"
    echo "  API Load Balancer IP: $API_IP"
    echo "  Database Host: $DB_HOST"
    echo
    echo "Для подключения к VPN Gateway:"
    echo "  ssh advisio@$VPN_IP"
    echo
    echo "Для проверки API:"
    echo "  curl http://$API_IP/health"
    echo
    echo "Следующие шаги:"
    echo "  1. Настройте устройства для подключения к VPN"
    echo "  2. Обновите конфигурацию устройств с новыми IP"
    echo "  3. Запустите мониторинг"
    echo
}

# Основная функция
main() {
    echo "=== Настройка VPN Gateway в Яндекс.Облаке ==="
    echo
    
    check_root
    check_dependencies
    authenticate_yc
    create_variables
    create_terraform_config
    create_cloud_init
    create_s3_bucket
    deploy_infrastructure
    get_deployment_info
}

# Запуск
main "$@" 