#!/bin/bash
# Advisio Display Service - Настройка сети и WiFi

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

# Установка сетевых зависимостей
install_network_deps() {
    log_info "Установка сетевых зависимостей..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get update
            apt-get install -y \
                network-manager \
                wpasupplicant \
                openssh-server \
                curl \
                wget \
                net-tools \
                iw \
                wireless-tools
            ;;
        centos|rhel|fedora)
            yum update -y
            yum install -y \
                NetworkManager \
                wpa_supplicant \
                openssh-server \
                curl \
                wget \
                net-tools \
                iw \
                wireless-tools
            ;;
        *)
            log_error "Неподдерживаемый дистрибутив: $DISTRO"
            exit 1
            ;;
    esac
    
    log_success "Сетевые зависимости установлены"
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

# Настройка WiFi через NetworkManager
setup_wifi() {
    log_info "Настройка WiFi..."
    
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
}

# Настройка статического IP (опционально)
setup_static_ip() {
    log_info "Настройка статического IP..."
    
    read -p "Использовать статический IP? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        read -p "Введите статический IP адрес: " STATIC_IP
        read -p "Введите маску подсети (например, 24): " NETMASK
        read -p "Введите шлюз: " GATEWAY
        read -p "Введите DNS серверы (например, 8.8.8.8,8.8.4.4): " DNS
        
        if [[ -n "$STATIC_IP" && -n "$NETMASK" && -n "$GATEWAY" ]]; then
            # Получение имени интерфейса
            INTERFACE=$(nmcli -t -f DEVICE,TYPE device | grep wifi | cut -d: -f1 | head -1)
            
            if [[ -n "$INTERFACE" ]]; then
                # Настройка статического IP
                nmcli connection modify "$INTERFACE" ipv4.addresses "$STATIC_IP/$NETMASK"
                nmcli connection modify "$INTERFACE" ipv4.gateway "$GATEWAY"
                nmcli connection modify "$INTERFACE" ipv4.dns "$DNS"
                nmcli connection modify "$INTERFACE" ipv4.method manual
                
                # Перезапуск подключения
                nmcli connection down "$INTERFACE"
                nmcli connection up "$INTERFACE"
                
                log_success "Статический IP настроен: $STATIC_IP"
            else
                log_error "Не удалось определить WiFi интерфейс"
            fi
        else
            log_error "Не все параметры указаны"
        fi
    fi
}

# Настройка динамического DNS
setup_dynamic_dns() {
    log_info "Настройка динамического DNS..."
    
    # Создание скрипта для обновления IP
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
    
    # Добавление в crontab для периодического обновления
    (crontab -l 2>/dev/null; echo "*/5 * * * * /opt/advisio/update_ip.sh") | crontab -
    
    # Первоначальное обновление IP
    /opt/advisio/update_ip.sh
    
    log_success "Динамический DNS настроен"
}

# Настройка VPN (опционально)
setup_vpn() {
    log_info "Настройка VPN..."
    
    read -p "Настроить VPN подключение? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        read -p "Введите тип VPN (openvpn/wireguard): " VPN_TYPE
        read -p "Введите адрес VPN сервера: " VPN_SERVER
        read -p "Введите порт VPN сервера: " VPN_PORT
        
        case $VPN_TYPE in
            openvpn)
                install_openvpn
                ;;
            wireguard)
                install_wireguard
                ;;
            *)
                log_error "Неподдерживаемый тип VPN: $VPN_TYPE"
                ;;
        esac
    fi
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
    wg genkey | tee /etc/wireguard/private.key | wg pubkey > /etc/wireguard/public.key
    
    # Создание конфигурации WireGuard
    cat > /etc/wireguard/wg0.conf << EOF
[Interface]
PrivateKey = $(cat /etc/wireguard/private.key)
Address = 10.0.0.2/24
DNS = 8.8.8.8

[Peer]
PublicKey = <SERVER_PUBLIC_KEY>
Endpoint = $VPN_SERVER:$VPN_PORT
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
EOF
    
    systemctl enable wg-quick@wg0
    systemctl start wg-quick@wg0
    
    log_success "WireGuard настроен"
}

# Настройка мониторинга сети
setup_network_monitoring() {
    log_info "Настройка мониторинга сети..."
    
    # Создание скрипта мониторинга сети
    cat > /opt/advisio/network_monitor.sh << 'EOF'
#!/bin/bash
# Мониторинг сетевого подключения

LOG_FILE="/var/log/advisio/network_monitor.log"
PING_HOST="8.8.8.8"
MAX_FAILURES=3

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

# Проверка подключения к интернету
if ! ping -c 1 -W 5 "$PING_HOST" > /dev/null 2>&1; then
    log "Нет подключения к интернету, перезапуск NetworkManager"
    systemctl restart NetworkManager
    sleep 10
    
    # Повторная проверка
    if ! ping -c 1 -W 5 "$PING_HOST" > /dev/null 2>&1; then
        log "Подключение не восстановлено, перезагрузка системы"
        reboot
    fi
fi

# Проверка WiFi подключения
WIFI_STATUS=$(nmcli -t -f DEVICE,TYPE,STATE device | grep wifi | cut -d: -f3)
if [[ "$WIFI_STATUS" != "connected" ]]; then
    log "WiFi не подключен, попытка переподключения"
    nmcli device wifi rescan
    sleep 5
fi
EOF
    
    chmod +x /opt/advisio/network_monitor.sh
    chown advisio:advisio /opt/advisio/network_monitor.sh
    
    # Добавление в crontab
    (crontab -l 2>/dev/null; echo "*/2 * * * * /opt/advisio/network_monitor.sh") | crontab -
    
    log_success "Мониторинг сети настроен"
}

# Вывод информации о подключении
show_connection_info() {
    echo
    log_success "=== НАСТРОЙКА СЕТИ ЗАВЕРШЕНА ==="
    echo
    echo "Информация о подключении:"
    echo "  IP адрес: $(hostname -I | awk '{print $1}')"
    echo "  WiFi сеть: $(nmcli -t -f DEVICE,TYPE,CONNECTION device | grep wifi | cut -d: -f3)"
    echo "  SSH порт: 22"
    echo "  SSH пользователь: advisio"
    echo "  SSH пароль: advisio123"
    echo
    echo "Для подключения по SSH:"
    echo "  ssh advisio@$(hostname -I | awk '{print $1}')"
    echo
    echo "Для изменения пароля:"
    echo "  sudo passwd advisio"
    echo
    log_warning "Не забудьте изменить пароль по умолчанию!"
    echo
}

# Основная функция
main() {
    echo "=== Advisio Display Service - Настройка сети ==="
    echo
    
    check_root
    detect_distro
    install_network_deps
    setup_ssh
    setup_wifi
    setup_static_ip
    setup_dynamic_dns
    setup_vpn
    setup_network_monitoring
    
    show_connection_info
}

# Запуск
main "$@" 