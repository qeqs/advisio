#!/bin/bash
# Advisio Display Service - Автоматический установщик
# Поддерживает: Ubuntu, Debian, Raspberry Pi OS, CentOS, RHEL

set -e  # Остановка при ошибке

# Цвета для вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Функции для вывода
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

# Установка системных зависимостей
install_system_deps() {
    log_info "Установка системных зависимостей..."
    
    case $DISTRO in
        ubuntu|debian|raspbian)
            apt-get update
            apt-get install -y python3 python3-pip python3-pil python3-pil.imagetk \
                              fbi imagemagick curl wget git
            ;;
        centos|rhel|fedora)
            yum update -y
            yum install -y python3 python3-pip python3-pillow \
                          fbi ImageMagick curl wget git
            ;;
        *)
            log_error "Неподдерживаемый дистрибутив: $DISTRO"
            exit 1
            ;;
    esac
    
    log_success "Системные зависимости установлены"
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
    
    # Установка прав
    chown -R advisio:advisio /opt/advisio
    chown -R advisio:advisio /var/log/advisio
    chmod 755 /opt/advisio/device
    chmod 755 /var/log/advisio
    
    log_success "Директории созданы"
}

# Копирование файлов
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

# Отображение
ADVISIO_FBI_TIMEOUT=10
ADVISIO_FBI_DISPLAY=1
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

# Вывод инструкций
show_instructions() {
    echo
    log_success "=== УСТАНОВКА ЗАВЕРШЕНА ==="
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
    echo
    echo "Конфигурация: /etc/advisio/config.env"
    echo "Файлы приложения: /opt/advisio/device/"
    echo
    log_warning "Не забудьте настроить конфигурацию в /etc/advisio/config.env"
    echo
}

# Основная функция
main() {
    echo "=== Advisio Display Service - Автоматический установщик ==="
    echo
    
    check_root
    detect_distro
    install_system_deps
    setup_directories
    copy_files
    install_python_deps
    setup_service
    create_config
    setup_logging
    
    if verify_installation; then
        show_instructions
    else
        log_error "Установка завершена с ошибками"
        exit 1
    fi
}

# Запуск
main "$@" 