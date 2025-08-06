#!/bin/bash
# Advisio Display Service - Установщик Docker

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

# Проверка Docker
check_docker() {
    if ! command -v docker &> /dev/null; then
        log_error "Docker не установлен"
        echo "Установите Docker: https://docs.docker.com/get-docker/"
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        log_error "Docker не запущен или нет прав"
        echo "Запустите Docker и убедитесь, что у вас есть права на его использование"
        exit 1
    fi
    
    log_success "Docker доступен"
}

# Создание Dockerfile
create_dockerfile() {
    log_info "Создание Dockerfile..."
    
    cat > Dockerfile << 'EOF'
FROM python:3.9-slim

# Установка системных зависимостей
RUN apt-get update && apt-get install -y \
    fbi \
    imagemagick \
    curl \
    wget \
    && rm -rf /var/lib/apt/lists/*

# Создание пользователя
RUN useradd -r -s /bin/false -d /opt/advisio advisio

# Создание директорий
RUN mkdir -p /opt/advisio/device \
    /var/log/advisio \
    /etc/advisio \
    /tmp/advisio

# Установка прав
RUN chown -R advisio:advisio /opt/advisio \
    /var/log/advisio \
    /tmp/advisio

# Копирование файлов приложения
COPY *.py /opt/advisio/device/
COPY requirements.txt /opt/advisio/device/
COPY __init__.py /opt/advisio/device/

# Установка Python зависимостей
WORKDIR /opt/advisio/device
RUN pip install --no-cache-dir -r requirements.txt

# Установка прав на выполнение
RUN chmod +x /opt/advisio/device/advisio_display.py
RUN chown -R advisio:advisio /opt/advisio/device

# Переключение на пользователя advisio
USER advisio

# Переменные окружения по умолчанию
ENV ADVISIO_LOG_LEVEL=INFO
ENV ADVISIO_UPDATE_INTERVAL=60
ENV ADVISIO_MAX_RETRIES=3
ENV PYTHONUNBUFFERED=1

# Точка входа
ENTRYPOINT ["python3", "/opt/advisio/device/advisio_display.py"]
EOF
    
    log_success "Dockerfile создан"
}

# Создание docker-compose.yml
create_docker_compose() {
    log_info "Создание docker-compose.yml..."
    
    cat > docker-compose.yml << 'EOF'
version: '3.8'

services:
  advisio-display:
    build: .
    container_name: advisio-display
    restart: unless-stopped
    environment:
      - ADVISIO_CONTEXT_PATH=http://185.129.146.54:8181/advisio
      - ADVISIO_LOG_LEVEL=INFO
      - ADVISIO_UPDATE_INTERVAL=60
      - ADVISIO_MAX_RETRIES=3
      - ADVISIO_REQUEST_TIMEOUT=15
      - ADVISIO_ERROR_RETRY_DELAY=10
      - ADVISIO_IMAGE_MIN_SIZE=1024
      - ADVISIO_IMAGE_QUALITY=85
      - ADVISIO_FBI_TIMEOUT=10
      - ADVISIO_FBI_DISPLAY=0
      - ADVISIO_SERIAL_FILE=/etc/advisio/device_id
      - ADVISIO_DEFAULT_IMAGE=/tmp/advisio/default.jpg
      - ADVISIO_CURRENT_IMAGE=/tmp/advisio/current.jpg
      - ADVISIO_IMAGE_URL_CACHE=/tmp/advisio/last_image_url.txt
      - ADVISIO_LOG_FILE=/var/log/advisio/advisio_display.log
    volumes:
      - advisio_logs:/var/log/advisio
      - advisio_config:/etc/advisio
      - advisio_temp:/tmp/advisio
    devices:
      - /dev/fb0:/dev/fb0  # Framebuffer device
    privileged: true  # Для доступа к framebuffer
    networks:
      - advisio_network

volumes:
  advisio_logs:
    driver: local
  advisio_config:
    driver: local
  advisio_temp:
    driver: local

networks:
  advisio_network:
    driver: bridge
EOF
    
    log_success "docker-compose.yml создан"
}

# Создание .dockerignore
create_dockerignore() {
    log_info "Создание .dockerignore..."
    
    cat > .dockerignore << 'EOF'
# Git
.git
.gitignore

# Docker
Dockerfile
docker-compose.yml
.dockerignore

# Scripts
install.sh
install-raspberry-pi.sh
install-docker.sh
uninstall.sh

# Documentation
README.md
*.md

# Logs
*.log

# Temporary files
/tmp
*.tmp

# IDE
.vscode
.idea
*.swp
*.swo

# OS
.DS_Store
Thumbs.db
EOF
    
    log_success ".dockerignore создан"
}

# Создание скрипта управления
create_management_script() {
    log_info "Создание скрипта управления Docker..."
    
    cat > manage-docker.sh << 'EOF'
#!/bin/bash
# Скрипт управления Advisio Display Service в Docker

set -e

# Цвета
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

# Проверка Docker
check_docker() {
    if ! command -v docker &> /dev/null; then
        log_error "Docker не установлен"
        exit 1
    fi
    
    if ! docker info &> /dev/null; then
        log_error "Docker не запущен"
        exit 1
    fi
}

# Сборка образа
build_image() {
    log_info "Сборка Docker образа..."
    docker-compose build
    log_success "Образ собран"
}

# Запуск сервиса
start_service() {
    log_info "Запуск сервиса..."
    docker-compose up -d
    log_success "Сервис запущен"
}

# Остановка сервиса
stop_service() {
    log_info "Остановка сервиса..."
    docker-compose down
    log_success "Сервис остановлен"
}

# Перезапуск сервиса
restart_service() {
    log_info "Перезапуск сервиса..."
    docker-compose restart
    log_success "Сервис перезапущен"
}

# Просмотр логов
show_logs() {
    log_info "Просмотр логов..."
    docker-compose logs -f advisio-display
}

# Статус сервиса
show_status() {
    log_info "Статус сервиса..."
    docker-compose ps
}

# Обновление сервиса
update_service() {
    log_info "Обновление сервиса..."
    docker-compose pull
    docker-compose up -d --build
    log_success "Сервис обновлен"
}

# Очистка
cleanup() {
    log_info "Очистка Docker ресурсов..."
    docker-compose down -v
    docker system prune -f
    log_success "Очистка завершена"
}

# Показать справку
show_help() {
    echo "Использование: $0 {build|start|stop|restart|logs|status|update|cleanup}"
    echo
    echo "Команды:"
    echo "  build     - Собрать Docker образ"
    echo "  start     - Запустить сервис"
    echo "  stop      - Остановить сервис"
    echo "  restart   - Перезапустить сервис"
    echo "  logs      - Показать логи"
    echo "  status    - Показать статус"
    echo "  update    - Обновить сервис"
    echo "  cleanup   - Очистить Docker ресурсы"
    echo "  help      - Показать эту справку"
}

# Основная логика
main() {
    check_docker
    
    case "$1" in
        build)
            build_image
            ;;
        start)
            start_service
            ;;
        stop)
            stop_service
            ;;
        restart)
            restart_service
            ;;
        logs)
            show_logs
            ;;
        status)
            show_status
            ;;
        update)
            update_service
            ;;
        cleanup)
            cleanup
            ;;
        help|--help|-h)
            show_help
            ;;
        *)
            log_error "Неизвестная команда: $1"
            show_help
            exit 1
            ;;
    esac
}

# Запуск
main "$@"
EOF
    
    chmod +x manage-docker.sh
    log_success "Скрипт управления создан: manage-docker.sh"
}

# Создание конфигурационного файла
create_env_file() {
    log_info "Создание .env файла..."
    
    cat > .env << 'EOF'
# Advisio Display Service - Docker Configuration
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

# Изображения
ADVISIO_IMAGE_MIN_SIZE=1024
ADVISIO_IMAGE_QUALITY=85

# Отображение
ADVISIO_FBI_TIMEOUT=10
ADVISIO_FBI_DISPLAY=0

# Пути
ADVISIO_SERIAL_FILE=/etc/advisio/device_id
ADVISIO_DEFAULT_IMAGE=/tmp/advisio/default.jpg
ADVISIO_CURRENT_IMAGE=/tmp/advisio/current.jpg
ADVISIO_IMAGE_URL_CACHE=/tmp/advisio/last_image_url.txt
ADVISIO_LOG_FILE=/var/log/advisio/advisio_display.log
EOF
    
    log_success ".env файл создан"
}

# Сборка и запуск
build_and_run() {
    log_info "Сборка и запуск Docker контейнера..."
    
    # Сборка образа
    docker-compose build
    
    # Запуск сервиса
    docker-compose up -d
    
    log_success "Docker контейнер запущен"
}

# Проверка работы
verify_installation() {
    log_info "Проверка работы Docker контейнера..."
    
    # Проверка статуса контейнера
    if docker-compose ps | grep -q "Up"; then
        log_success "Контейнер запущен"
    else
        log_error "Контейнер не запущен"
        return 1
    fi
    
    # Проверка логов
    if docker-compose logs advisio-display | grep -q "Advisio Display Service"; then
        log_success "Сервис инициализирован"
    else
        log_warning "Не удалось проверить логи сервиса"
    fi
    
    return 0
}

# Вывод инструкций
show_instructions() {
    echo
    log_success "=== DOCKER УСТАНОВКА ЗАВЕРШЕНА ==="
    echo
    echo "Для управления сервисом используйте:"
    echo "  ./manage-docker.sh start      # Запуск"
    echo "  ./manage-docker.sh stop       # Остановка"
    echo "  ./manage-docker.sh restart    # Перезапуск"
    echo "  ./manage-docker.sh logs       # Логи"
    echo "  ./manage-docker.sh status     # Статус"
    echo "  ./manage-docker.sh update     # Обновление"
    echo "  ./manage-docker.sh cleanup    # Очистка"
    echo
    echo "Или используйте docker-compose напрямую:"
    echo "  docker-compose up -d          # Запуск"
    echo "  docker-compose down           # Остановка"
    echo "  docker-compose logs -f        # Логи"
    echo
    echo "Конфигурация: .env"
    echo "Docker файлы: Dockerfile, docker-compose.yml"
    echo
    log_warning "Убедитесь, что у вас есть доступ к framebuffer (/dev/fb0)"
    log_warning "Для работы с дисплеем контейнер запущен в privileged режиме"
    echo
}

# Основная функция
main() {
    echo "=== Advisio Display Service - Docker Установщик ==="
    echo
    
    check_docker
    create_dockerfile
    create_docker_compose
    create_dockerignore
    create_management_script
    create_env_file
    build_and_run
    
    if verify_installation; then
        show_instructions
    else
        log_error "Установка завершена с ошибками"
        exit 1
    fi
}

# Запуск
main "$@" 