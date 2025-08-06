#!/bin/bash
# Advisio Display Service - Установщик для Raspberry Pi
# Оптимизирован для Raspberry Pi OS (Raspbian)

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

# Проверка что это Raspberry Pi
check_raspberry_pi() {
    if [[ ! -f /proc/device-tree/model ]] || ! grep -q "Raspberry Pi" /proc/device-tree/model; then
        log_warning "Этот скрипт оптимизирован для Raspberry Pi"
        read -p "Продолжить установку? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
    
    log_info "Обнаружен Raspberry Pi"
}

# Проверка root прав
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "Этот скрипт должен запускаться с правами root (sudo)"
        exit 1
    fi
}

# Обновление системы
update_system() {
    log_info "Обновление системы..."
    
    apt-get update
    apt-get upgrade -y
    
    log_success "Система обновлена"
}

# Установка системных зависимостей для Raspberry Pi
install_system_deps() {
    log_info "Установка системных зависимостей для Raspberry Pi..."
    
    # Основные пакеты
    apt-get install -y python3 python3-pip python3-pil python3-pil.imagetk \
                      fbi imagemagick curl wget git
    
    # Дополнительные пакеты для Raspberry Pi
    apt-get install -y python3-gpiozero python3-rpi.gpio \
                      libraspberrypi-bin libraspberrypi-dev
    
    # Установка дополнительных утилит
    apt-get install -y htop iotop nethogs
    
    log_success "Системные зависимости установлены"
}

# Оптимизация для Raspberry Pi
optimize_raspberry_pi() {
    log_info "Оптимизация настроек для Raspberry Pi..."
    
    # Отключение ненужных сервисов
    systemctl disable bluetooth.service 2>/dev/null || true
    systemctl disable hciuart.service 2>/dev/null || true
    
    # Настройка GPU памяти (если есть config.txt)
    if [[ -f /boot/config.txt ]]; then
        # Резервное копирование
        cp /boot/config.txt /boot/config.txt.backup.$(date +%Y%m%d_%H%M%S)
        
        # Добавление настроек для дисплея
        if ! grep -q "gpu_mem=" /boot/config.txt; then
            echo "gpu_mem=128" >> /boot/config.txt
        fi
        
        if ! grep -q "disable_overscan=" /boot/config.txt; then
            echo "disable_overscan=1" >> /boot/config.txt
        fi
        
        if ! grep -q "hdmi_force_hotplug=" /boot/config.txt; then
            echo "hdmi_force_hotplug=1" >> /boot/config.txt
        fi
        
        log_info "Настройки /boot/config.txt обновлены"
    fi
    
    # Настройка энергосбережения
    if [[ -f /boot/config.txt ]]; then
        if ! grep -q "dtparam=watchdog=" /boot/config.txt; then
            echo "dtparam=watchdog=on" >> /boot/config.txt
        fi
    fi
    
    log_success "Оптимизация завершена"
}

# Создание пользователя и директорий
setup_directories() {
    log_info "Создание директорий и пользователя..."
    
    # Создание пользователя advisio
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

# Копирование файлов
copy_files() {
    log_info "Копирование файлов приложения..."
    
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

# Настройка systemd сервиса для Raspberry Pi
setup_service() {
    log_info "Настройка systemd сервиса для Raspberry Pi..."
    
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    
    # Создание оптимизированного service файла для Raspberry Pi
    cat > /etc/systemd/system/advisio-display.service << EOF
[Unit]
Description=Advisio Display Service v2.0 (Raspberry Pi)
After=network.target local-fs.target
Wants=network.target

[Service]
Type=simple
User=advisio
Group=advisio
WorkingDirectory=/opt/advisio/device
ExecStart=/usr/bin/python3 /opt/advisio/device/advisio_display.py
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

# Переменные окружения для Raspberry Pi
Environment=ADVISIO_LOG_LEVEL=INFO
Environment=ADVISIO_UPDATE_INTERVAL=60
Environment=ADVISIO_MAX_RETRIES=3
Environment=ADVISIO_FBI_DISPLAY=0
Environment=PYTHONUNBUFFERED=1

# Оптимизации для Raspberry Pi
Nice=10
IOSchedulingClass=2
IOSchedulingPriority=4
CPUSchedulingPolicy=1
CPUSchedulingPriority=50

# Безопасность
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=/tmp /var/log /etc /opt/advisio

# Ограничения ресурсов
MemoryMax=256M
CPUQuota=50%

[Install]
WantedBy=multi-user.target
EOF
    
    # Перезагрузка systemd
    systemctl daemon-reload
    
    # Включение автозапуска
    systemctl enable advisio-display
    
    log_success "Systemd сервис настроен для Raspberry Pi"
}

# Создание конфигурационного файла для Raspberry Pi
create_config() {
    log_info "Создание конфигурационного файла для Raspberry Pi..."
    
    cat > /etc/advisio/config.env << EOF
# Advisio Display Service Configuration - Raspberry Pi
# Оптимизированные настройки для Raspberry Pi

# API настройки
ADVISIO_CONTEXT_PATH=http://185.129.146.54:8181/advisio

# Интервалы (оптимизировано для Raspberry Pi)
ADVISIO_UPDATE_INTERVAL=60
ADVISIO_ERROR_RETRY_DELAY=15

# Сетевые настройки
ADVISIO_REQUEST_TIMEOUT=20
ADVISIO_MAX_RETRIES=3
ADVISIO_RETRY_DELAY=10

# Логирование
ADVISIO_LOG_LEVEL=INFO
ADVISIO_LOG_FILE=/var/log/advisio/advisio_display.log

# Изображения (оптимизировано для Raspberry Pi)
ADVISIO_IMAGE_MIN_SIZE=512
ADVISIO_IMAGE_QUALITY=80
ADVISIO_IMAGE_SIZE=800,600

# Отображение (оптимизировано для Raspberry Pi)
ADVISIO_FBI_TIMEOUT=15
ADVISIO_FBI_DISPLAY=0

# Пути (оптимизировано для Raspberry Pi)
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
    
    # Настройка logrotate для Raspberry Pi
    cat > /etc/logrotate.d/advisio-display << EOF
/var/log/advisio/*.log {
    daily
    missingok
    rotate 5
    compress
    delaycompress
    notifempty
    create 644 advisio advisio
    size 10M
    postrotate
        systemctl reload advisio-display > /dev/null 2>&1 || true
    endscript
}
EOF
    
    log_success "Логирование настроено"
}

# Создание скрипта мониторинга
create_monitoring_script() {
    log_info "Создание скрипта мониторинга..."
    
    cat > /opt/advisio/monitor.sh << 'EOF'
#!/bin/bash
# Скрипт мониторинга для Raspberry Pi

LOG_FILE="/var/log/advisio/monitor.log"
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
EOF
    
    chmod +x /opt/advisio/monitor.sh
    chown advisio:advisio /opt/advisio/monitor.sh
    
    # Добавление в crontab
    (crontab -l 2>/dev/null; echo "*/5 * * * * /opt/advisio/monitor.sh") | crontab -
    
    log_success "Скрипт мониторинга создан"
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
    
    log_success "Установка проверена успешно"
    return 0
}

# Вывод инструкций для Raspberry Pi
show_instructions() {
    echo
    log_success "=== УСТАНОВКА НА RASPBERRY PI ЗАВЕРШЕНА ==="
    echo
    echo "Для управления сервисом используйте:"
    echo "  sudo systemctl start advisio-display    # Запуск"
    echo "  sudo systemctl stop advisio-display     # Остановка"
    echo "  sudo systemctl status advisio-display   # Статус"
    echo "  sudo systemctl restart advisio-display  # Перезапуск"
    echo
    echo "Для просмотра логов:"
    echo "  sudo journalctl -u advisio-display -f"
    echo "  tail -f /var/log/advisio/advisio_display.log"
    echo "  tail -f /var/log/advisio/monitor.log"
    echo
    echo "Конфигурация: /etc/advisio/config.env"
    echo "Файлы приложения: /opt/advisio/device/"
    echo "Мониторинг: /opt/advisio/monitor.sh"
    echo
    log_warning "Не забудьте настроить конфигурацию в /etc/advisio/config.env"
    log_warning "Перезагрузите Raspberry Pi для применения всех настроек"
    echo
}

# Основная функция
main() {
    echo "=== Advisio Display Service - Установщик для Raspberry Pi ==="
    echo
    
    check_root
    check_raspberry_pi
    update_system
    install_system_deps
    optimize_raspberry_pi
    setup_directories
    copy_files
    install_python_deps
    setup_service
    create_config
    setup_logging
    create_monitoring_script
    
    if verify_installation; then
        show_instructions
    else
        log_error "Установка завершена с ошибками"
        exit 1
    fi
}

# Запуск
main "$@" 