#!/bin/bash
# Advisio Display Service - Полная установка (сеть + сервис)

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

# Определение дистрибутива
detect_distro() {
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        DISTRO=$ID
        VERSION=$VERSION_ID
    elif [[ -f /etc/debian_version ]]; then
        DISTRO="debian"
    elif [[ -f /etc/redhat-release ]]; then
        DISTRO="rhel"
    else
        log_error "Не удалось определить дистрибутив Linux"
        exit 1
    fi
    
    log_info "Обнаружен дистрибутив: $DISTRO $VERSION"
}

# Обновление системы
update_system() {
    log_info "Обновление системы..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get update
            apt-get upgrade -y
            ;;
        centos|rhel|fedora)
            yum update -y
            ;;
    esac
    
    log_success "Система обновлена"
}

# Установка всех зависимостей
install_dependencies() {
    log_info "Установка всех зависимостей..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get install -y \
                python3 python3-pip python3-pil python3-pil.imagetk \
                fbi imagemagick curl wget git \
                network-manager wpasupplicant openssh-server \
                net-tools iw wireless-tools \
                ufw fail2ban
            ;;
        centos|rhel|fedora)
            yum install -y \
                python3 python3-pip python3-pillow \
                fbi ImageMagick curl wget git \
                NetworkManager wpa_supplicant openssh-server \
                net-tools iw wireless-tools \
                firewalld fail2ban
            ;;
    esac
    
    log_success "Все зависимости установлены"
}

# Настройка WiFi и сети
setup_network() {
    log_info "Настройка сети и WiFi..."
    
    # Запуск NetworkManager
    systemctl enable NetworkManager
    systemctl start NetworkManager
    
    # Ожидание запуска NetworkManager
    sleep 5
    
    # Проверка доступных WiFi сетей
    log_info "Поиск доступных WiFi сетей..."
    nmcli device wifi list --rescan yes
    
    # Запрос данных для подключения
    echo
    read -p "Введите SSID WiFi сети: " WIFI_SSID
    read -s -p "Введите пароль WiFi сети: " WIFI_PASSWORD
    echo
    
    # Подключение к WiFi
    if [[ -n "$WIFI_SSID" && -n "$WIFI_PASSWORD" ]]; then
        log_info "Подключение к WiFi сети: $WIFI_SSID"
        
        # Создание подключения
        nmcli device wifi connect "$WIFI_SSID" password "$WIFI_PASSWORD"
        
        if [[ $? -eq 0 ]]; then
            log_success "Подключение к WiFi установлено"
        else
            log_error "Ошибка подключения к WiFi"
            return 1
        fi
    else
        log_warning "SSID или пароль не указаны, пропускаем настройку WiFi"
    fi
    
    # Настройка SSH
    setup_ssh
    
    # Настройка VPN (опционально)
    setup_vpn_optional
    
    # Настройка безопасности
    setup_security
}

# Настройка SSH сервера
setup_ssh() {
    log_info "Настройка SSH сервера..."
    
    # Создание SSH директории
    mkdir -p /etc/ssh
    
    # Генерация SSH ключей (если не существуют)
    if [[ ! -f /etc/ssh/ssh_host_rsa_key ]]; then
        ssh-keygen -A
        log_info "SSH ключи сгенерированы"
    fi
    
    # Настройка SSH конфигурации
    cat > /etc/ssh/sshd_config << 'EOF'
# Advisio Display Service SSH Configuration
Port 22
Protocol 2
HostKey /etc/ssh/ssh_host_rsa_key
HostKey /etc/ssh/ssh_host_ecdsa_key
HostKey /etc/ssh/ssh_host_ed25519_key

# Безопасность
PermitRootLogin no
PasswordAuthentication yes
PubkeyAuthentication yes
AuthorizedKeysFile .ssh/authorized_keys

# Настройки сессии
ClientAliveInterval 60
ClientAliveCountMax 3
MaxSessions 10

# Логирование
SyslogFacility AUTH
LogLevel INFO

# Ограничения
AllowUsers advisio pi
EOF
    
    # Создание пользователя для SSH (если не существует)
    if ! id "advisio" &>/dev/null; then
        useradd -m -s /bin/bash advisio
        echo "advisio:advisio123" | chpasswd
        log_info "Пользователь advisio создан с паролем: advisio123"
    fi
    
    # Создание SSH директории для пользователя
    mkdir -p /home/advisio/.ssh
    chown -R advisio:advisio /home/advisio/.ssh
    chmod 700 /home/advisio/.ssh
    
    # Включение и запуск SSH сервера
    systemctl enable ssh
    systemctl start ssh
    
    log_success "SSH сервер настроен и запущен"
}

# Опциональная настройка VPN
setup_vpn_optional() {
    log_info "Настройка VPN (опционально)..."
    
    read -p "Настроить VPN подключение? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        read -p "Введите тип VPN (wireguard/openvpn): " VPN_TYPE
        
        case $VPN_TYPE in
            wireguard)
                install_wireguard
                ;;
            openvpn)
                install_openvpn
                ;;
            *)
                log_error "Неподдерживаемый тип VPN: $VPN_TYPE"
                ;;
        esac
    fi
}

# Установка WireGuard
install_wireguard() {
    log_info "Установка WireGuard..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get install -y wireguard
            ;;
        centos|rhel|fedora)
            yum install -y wireguard-tools
            ;;
    esac
    
    # Генерация ключей
    mkdir -p /etc/wireguard
    wg genkey | tee /etc/wireguard/private.key | wg pubkey > /etc/wireguard/public.key
    
    # Запрос данных для подключения
    read -p "Введите адрес VPN сервера: " VPN_SERVER
    read -p "Введите порт VPN сервера (51820): " VPN_PORT
    VPN_PORT=${VPN_PORT:-51820}
    read -p "Введите публичный ключ сервера: " SERVER_PUBLIC_KEY
    read -p "Введите VPN IP адрес (10.0.0.2): " VPN_IP
    VPN_IP=${VPN_IP:-10.0.0.2}
    
    # Создание конфигурации WireGuard
    cat > /etc/wireguard/wg0.conf << EOF
[Interface]
PrivateKey = $(cat /etc/wireguard/private.key)
Address = $VPN_IP/24
DNS = 8.8.8.8

[Peer]
PublicKey = $SERVER_PUBLIC_KEY
Endpoint = $VPN_SERVER:$VPN_PORT
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
EOF
    
    chmod 600 /etc/wireguard/wg0.conf
    
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
    
    log_success "WireGuard настроен"
}

# Установка OpenVPN
install_openvpn() {
    log_info "Установка OpenVPN..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get install -y openvpn
            ;;
        centos|rhel|fedora)
            yum install -y openvpn
            ;;
    esac
    
    # Запрос данных для подключения
    read -p "Введите адрес VPN сервера: " VPN_SERVER
    read -p "Введите порт VPN сервера (1194): " VPN_PORT
    VPN_PORT=${VPN_PORT:-1194}
    
    # Создание конфигурации OpenVPN
    cat > /etc/openvpn/advisio.conf << EOF
client
dev tun
proto udp
remote $VPN_SERVER $VPN_PORT
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-CBC
verb 3
EOF
    
    systemctl enable openvpn@advisio
    systemctl start openvpn@advisio
    
    log_success "OpenVPN настроен"
}

# Настройка безопасности
setup_security() {
    log_info "Настройка безопасности..."
    
    # Настройка UFW (Ubuntu/Debian)
    if command -v ufw &> /dev/null; then
        ufw default deny incoming
        ufw default allow outgoing
        ufw allow 22/tcp  # SSH
        ufw allow 51820/udp  # WireGuard
        ufw allow 1194/udp  # OpenVPN
        ufw --force enable
        log_info "UFW Firewall настроен"
    fi
    
    # Настройка firewalld (CentOS/RHEL)
    if command -v firewall-cmd &> /dev/null; then
        firewall-cmd --permanent --add-service=ssh
        firewall-cmd --permanent --add-port=51820/udp
        firewall-cmd --permanent --add-port=1194/udp
        firewall-cmd --reload
        log_info "Firewalld настроен"
    fi
    
    # Настройка Fail2ban
    if command -v fail2ban &> /dev/null; then
        systemctl enable fail2ban
        systemctl start fail2ban
        log_info "Fail2ban настроен"
    fi
    
    log_success "Безопасность настроена"
}

# Создание пользователя и директорий
setup_directories() {
    log_info "Создание директорий и пользователя..."
    
    # Создание пользователя advisio (если не существует)
    if ! id "advisio" &>/dev/null; then
        useradd -r -s /bin/false -d /opt/advisio advisio
        log_info "Создан пользователь advisio"
    fi
    
    # Создание директорий
    mkdir -p /opt/advisio/device
    mkdir -p /var/log/advisio
    mkdir -p /etc/advisio
    mkdir -p /tmp/advisio
    
    # Установка прав
    chown -R advisio:advisio /opt/advisio
    chown -R advisio:advisio /var/log/advisio
    chown -R advisio:advisio /tmp/advisio
    chmod 755 /opt/advisio/device
    chmod 755 /var/log/advisio
    chmod 755 /tmp/advisio
    
    log_success "Директории созданы"
}

# Копирование файлов приложения
copy_files() {
    log_info "Копирование файлов приложения..."
    
    # Определение директории скрипта
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    
    # Копирование Python файлов
    cp -r "$SCRIPT_DIR"/*.py /opt/advisio/device/
    cp "$SCRIPT_DIR"/requirements.txt /opt/advisio/device/
    cp "$SCRIPT_DIR"/__init__.py /opt/advisio/device/
    
    # Установка прав на выполнение
    chmod +x /opt/advisio/device/advisio_display.py
    
    # Установка владельца
    chown -R advisio:advisio /opt/advisio/device
    
    log_success "Файлы приложения скопированы"
}

# Установка Python зависимостей
install_python_deps() {
    log_info "Установка Python зависимостей..."
    
    cd /opt/advisio/device
    
    # Обновление pip
    python3 -m pip install --upgrade pip
    
    # Установка зависимостей
    python3 -m pip install -r requirements.txt
    
    log_success "Python зависимости установлены"
}

# Настройка systemd сервиса
setup_service() {
    log_info "Настройка systemd сервиса..."
    
    # Определение директории скрипта
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    
    # Копирование service файла
    cp "$SCRIPT_DIR"/advisio-display.service /etc/systemd/system/
    
    # Перезагрузка systemd
    systemctl daemon-reload
    
    # Включение автозапуска
    systemctl enable advisio-display
    
    log_success "Systemd сервис настроен"
}

# Создание конфигурационного файла
create_config() {
    log_info "Создание конфигурационного файла..."
    
    cat > /etc/advisio/config.env << EOF
# Advisio Display Service Configuration
# Измените эти значения под ваши требования

# API настройки
ADVISIO_CONTEXT_PATH=http://185.129.146.54:8181/advisio

# Интервалы
ADVISIO_UPDATE_INTERVAL=60
ADVISIO_ERROR_RETRY_DELAY=10

# Сетевые настройки
ADVISIO_REQUEST_TIMEOUT=15
ADVISIO_MAX_RETRIES=3
ADVISIO_RETRY_DELAY=5

# Логирование
ADVISIO_LOG_LEVEL=INFO
ADVISIO_LOG_FILE=/var/log/advisio/advisio_display.log

# Изображения
ADVISIO_IMAGE_MIN_SIZE=1024
ADVISIO_IMAGE_QUALITY=85
ADVISIO_IMAGE_SIZE=800,600

# Отображение
ADVISIO_FBI_TIMEOUT=10
ADVISIO_FBI_DISPLAY=0

# Пути
ADVISIO_SERIAL_FILE=/etc/advisio/device_id
ADVISIO_DEFAULT_IMAGE=/tmp/advisio/default.jpg
ADVISIO_CURRENT_IMAGE=/tmp/advisio/current.jpg
ADVISIO_IMAGE_URL_CACHE=/tmp/advisio/last_image_url.txt
EOF
    
    chown advisio:advisio /etc/advisio/config.env
    chmod 644 /etc/advisio/config.env
    
    log_success "Конфигурационный файл создан: /etc/advisio/config.env"
}

# Настройка логирования
setup_logging() {
    log_info "Настройка логирования..."
    
    # Создание файла лога
    touch /var/log/advisio/advisio_display.log
    chown advisio:advisio /var/log/advisio/advisio_display.log
    chmod 644 /var/log/advisio/advisio_display.log
    
    # Настройка logrotate
    cat > /etc/logrotate.d/advisio-display << EOF
/var/log/advisio/*.log {
    daily
    missingok
    rotate 7
    compress
    delaycompress
    notifempty
    create 644 advisio advisio
    postrotate
        systemctl reload advisio-display > /dev/null 2>&1 || true
    endscript
}
EOF
    
    log_success "Логирование настроено"
}

# Создание скриптов мониторинга
create_monitoring_scripts() {
    log_info "Создание скриптов мониторинга..."
    
    # Скрипт обновления IP
    cat > /opt/advisio/update_ip.sh << 'EOF'
#!/bin/bash
# Скрипт обновления IP адреса

LOG_FILE="/var/log/advisio/ip_update.log"
API_URL="http://185.129.146.54:8181/advisio/device/update-ip"
DEVICE_ID_FILE="/etc/advisio/device_id"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

# Получение текущего IP
CURRENT_IP=$(curl -s ifconfig.me)

if [[ -z "$CURRENT_IP" ]]; then
    log "Ошибка получения IP адреса"
    exit 1
fi

# Получение ID устройства
if [[ -f "$DEVICE_ID_FILE" ]]; then
    DEVICE_ID=$(cat "$DEVICE_ID_FILE")
else
    log "Файл ID устройства не найден"
    exit 1
fi

# Отправка IP на сервер
RESPONSE=$(curl -s -X POST "$API_URL" \
    -H "Content-Type: application/json" \
    -d "{\"deviceId\":\"$DEVICE_ID\",\"ipAddress\":\"$CURRENT_IP\"}")

if [[ $? -eq 0 ]]; then
    log "IP адрес обновлен: $CURRENT_IP"
else
    log "Ошибка обновления IP: $RESPONSE"
fi
EOF
    
    chmod +x /opt/advisio/update_ip.sh
    chown advisio:advisio /opt/advisio/update_ip.sh
    
    # Скрипт мониторинга системы
    cat > /opt/advisio/system_monitor.sh << 'EOF'
#!/bin/bash
# Мониторинг системы

LOG_FILE="/var/log/advisio/system_monitor.log"
SERVICE_NAME="advisio-display"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

# Проверка статуса сервиса
if ! systemctl is-active --quiet "$SERVICE_NAME"; then
    log "Сервис $SERVICE_NAME не запущен, перезапуск..."
    systemctl restart "$SERVICE_NAME"
    log "Сервис перезапущен"
fi

# Проверка использования памяти
MEMORY_USAGE=$(free | grep Mem | awk '{printf "%.1f", $3/$2 * 100.0}')
if (( $(echo "$MEMORY_USAGE > 80" | bc -l) )); then
    log "Высокое использование памяти: ${MEMORY_USAGE}%"
fi

# Проверка температуры (если доступно)
if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
    TEMP=$(cat /sys/class/thermal/thermal_zone0/temp)
    TEMP_C=$((TEMP / 1000))
    if [[ $TEMP_C -gt 70 ]]; then
        log "Высокая температура: ${TEMP_C}°C"
    fi
fi

# Проверка сетевого подключения
if ! ping -c 1 -W 5 8.8.8.8 > /dev/null 2>&1; then
    log "Нет подключения к интернету"
fi
EOF
    
    chmod +x /opt/advisio/system_monitor.sh
    chown advisio:advisio /opt/advisio/system_monitor.sh
    
    # Добавление в crontab
    (crontab -l 2>/dev/null; echo "*/5 * * * * /opt/advisio/update_ip.sh") | crontab -
    (crontab -l 2>/dev/null; echo "*/2 * * * * /opt/advisio/system_monitor.sh") | crontab -
    
    log_success "Скрипты мониторинга созданы"
}

# Проверка установки
verify_installation() {
    log_info "Проверка установки..."
    
    # Проверка файлов
    if [[ ! -f /opt/advisio/device/advisio_display.py ]]; then
        log_error "Основной файл не найден"
        return 1
    fi
    
    # Проверка зависимостей
    if ! command -v fbi &> /dev/null; then
        log_error "fbi не установлен"
        return 1
    fi
    
    if ! command -v convert &> /dev/null; then
        log_error "ImageMagick не установлен"
        return 1
    fi
    
    # Проверка Python модулей
    if ! python3 -c "import requests, PIL" 2>/dev/null; then
        log_error "Python зависимости не установлены"
        return 1
    fi
    
    # Проверка сетевого подключения
    if ! ping -c 1 -W 5 8.8.8.8 > /dev/null 2>&1; then
        log_warning "Нет подключения к интернету"
    fi
    
    log_success "Установка проверена успешно"
    return 0
}

# Вывод итоговой информации
show_final_info() {
    echo
    log_success "=== ПОЛНАЯ УСТАНОВКА ЗАВЕРШЕНА ==="
    echo
    echo "Информация о системе:"
    echo "  IP адрес: $(hostname -I | awk '{print $1}')"
    echo "  WiFi сеть: $(nmcli -t -f DEVICE,TYPE,CONNECTION device | grep wifi | cut -d: -f3)"
    echo "  SSH порт: 22"
    echo "  SSH пользователь: advisio"
    echo "  SSH пароль: advisio123"
    echo
    echo "Для управления сервисом используйте:"
    echo "  sudo systemctl start advisio-display    # Запуск"
    echo "  sudo systemctl stop advisio-display     # Остановка"
    echo "  sudo systemctl status advisio-display   # Статус"
    echo "  sudo systemctl restart advisio-display  # Перезапуск"
    echo
    echo "Для подключения по SSH:"
    echo "  ssh advisio@$(hostname -I | awk '{print $1}')"
    echo
    echo "Для просмотра логов:"
    echo "  sudo journalctl -u advisio-display -f"
    echo "  tail -f /var/log/advisio/advisio_display.log"
    echo
    echo "Конфигурация: /etc/advisio/config.env"
    echo "Файлы приложения: /opt/advisio/device/"
    echo
    log_warning "Не забудьте изменить пароль по умолчанию!"
    log_warning "Настройте конфигурацию в /etc/advisio/config.env"
    echo
}

# Основная функция
main() {
    echo "=== Advisio Display Service - Полная установка ==="
    echo
    
    check_root
    detect_distro
    update_system
    install_dependencies
    setup_network
    setup_directories
    copy_files
    install_python_deps
    setup_service
    create_config
    setup_logging
    create_monitoring_scripts
    
    if verify_installation; then
        show_final_info
    else
        log_error "Установка завершена с ошибками"
        exit 1
    fi
}

# Запуск
main "$@" 