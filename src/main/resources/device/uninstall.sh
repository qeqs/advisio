#!/bin/bash
# Advisio Display Service - Скрипт удаления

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

# Подтверждение удаления
confirm_uninstall() {
    echo "=== Advisio Display Service - Удаление ==="
    echo
    echo "Этот скрипт удалит:"
    echo "  - Сервис advisio-display"
    echo "  - Файлы приложения из /opt/advisio/"
    echo "  - Конфигурацию из /etc/advisio/"
    echo "  - Логи из /var/log/advisio/"
    echo "  - Пользователя advisio (если не используется другими сервисами)"
    echo
    read -p "Вы уверены, что хотите продолжить? (y/N): " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "Удаление отменено"
        exit 0
    fi
}

# Остановка и удаление сервиса
remove_service() {
    log_info "Остановка и удаление сервиса..."
    
    # Остановка сервиса
    if systemctl is-active --quiet advisio-display; then
        systemctl stop advisio-display
        log_info "Сервис остановлен"
    fi
    
    # Отключение автозапуска
    if systemctl is-enabled --quiet advisio-display; then
        systemctl disable advisio-display
        log_info "Автозапуск отключен"
    fi
    
    # Удаление service файла
    if [[ -f /etc/systemd/system/advisio-display.service ]]; then
        rm -f /etc/systemd/system/advisio-display.service
        log_info "Service файл удален"
    fi
    
    # Перезагрузка systemd
    systemctl daemon-reload
    
    log_success "Сервис удален"
}

# Удаление файлов приложения
remove_application_files() {
    log_info "Удаление файлов приложения..."
    
    # Удаление директории приложения
    if [[ -d /opt/advisio ]]; then
        rm -rf /opt/advisio
        log_info "Директория /opt/advisio удалена"
    fi
    
    log_success "Файлы приложения удалены"
}

# Удаление конфигурации
remove_configuration() {
    log_info "Удаление конфигурации..."
    
    # Удаление конфигурационной директории
    if [[ -d /etc/advisio ]]; then
        rm -rf /etc/advisio
        log_info "Конфигурация удалена"
    fi
    
    log_success "Конфигурация удалена"
}

# Удаление логов
remove_logs() {
    log_info "Удаление логов..."
    
    # Удаление логов
    if [[ -d /var/log/advisio ]]; then
        rm -rf /var/log/advisio
        log_info "Логи удалены"
    fi
    
    # Удаление logrotate конфигурации
    if [[ -f /etc/logrotate.d/advisio-display ]]; then
        rm -f /etc/logrotate.d/advisio-display
        log_info "Logrotate конфигурация удалена"
    fi
    
    log_success "Логи удалены"
}

# Удаление временных файлов
remove_temp_files() {
    log_info "Удаление временных файлов..."
    
    # Удаление временных файлов
    if [[ -d /tmp/advisio ]]; then
        rm -rf /tmp/advisio
        log_info "Временные файлы удалены"
    fi
    
    # Удаление файлов из /tmp
    rm -f /tmp/advisio_* 2>/dev/null || true
    rm -f /tmp/default.jpg 2>/dev/null || true
    rm -f /tmp/current.jpg 2>/dev/null || true
    rm -f /tmp/last_image_url.txt 2>/dev/null || true
    
    log_success "Временные файлы удалены"
}

# Удаление пользователя
remove_user() {
    log_info "Проверка пользователя advisio..."
    
    # Проверка, используется ли пользователь другими сервисами
    if id "advisio" &>/dev/null; then
        # Проверка, есть ли другие файлы, принадлежащие пользователю
        OTHER_FILES=$(find /opt /etc /var -user advisio 2>/dev/null | grep -v advisio | head -5)
        
        if [[ -n "$OTHER_FILES" ]]; then
            log_warning "Пользователь advisio используется другими файлами:"
            echo "$OTHER_FILES"
            read -p "Удалить пользователя advisio? (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                userdel advisio 2>/dev/null || true
                log_info "Пользователь advisio удален"
            else
                log_info "Пользователь advisio оставлен"
            fi
        else
            userdel advisio 2>/dev/null || true
            log_info "Пользователь advisio удален"
        fi
    fi
}

# Удаление crontab записей
remove_crontab() {
    log_info "Удаление crontab записей..."
    
    # Удаление записей мониторинга из crontab
    if crontab -l 2>/dev/null | grep -q "advisio"; then
        crontab -l 2>/dev/null | grep -v "advisio" | crontab -
        log_info "Crontab записи удалены"
    fi
}

# Очистка journald логов
cleanup_journald() {
    log_info "Очистка journald логов..."
    
    # Очистка логов сервиса из journald
    journalctl --vacuum-time=1s --unit=advisio-display 2>/dev/null || true
    
    log_success "Journald логи очищены"
}

# Проверка полного удаления
verify_removal() {
    log_info "Проверка удаления..."
    
    local errors=0
    
    # Проверка сервиса
    if systemctl list-unit-files | grep -q advisio-display; then
        log_error "Сервис все еще зарегистрирован в systemd"
        errors=$((errors + 1))
    fi
    
    # Проверка файлов
    if [[ -d /opt/advisio ]]; then
        log_error "Директория /opt/advisio все еще существует"
        errors=$((errors + 1))
    fi
    
    if [[ -d /etc/advisio ]]; then
        log_error "Директория /etc/advisio все еще существует"
        errors=$((errors + 1))
    fi
    
    if [[ -d /var/log/advisio ]]; then
        log_error "Директория /var/log/advisio все еще существует"
        errors=$((errors + 1))
    fi
    
    if [[ $errors -eq 0 ]]; then
        log_success "Удаление проверено успешно"
        return 0
    else
        log_error "Обнаружено $errors ошибок при удалении"
        return 1
    fi
}

# Вывод итоговой информации
show_final_info() {
    echo
    log_success "=== УДАЛЕНИЕ ЗАВЕРШЕНО ==="
    echo
    echo "Advisio Display Service полностью удален из системы."
    echo
    echo "Если вы хотите переустановить сервис, используйте:"
    echo "  sudo ./install.sh"
    echo
    echo "Для Raspberry Pi используйте:"
    echo "  sudo ./install-raspberry-pi.sh"
    echo
}

# Основная функция
main() {
    check_root
    confirm_uninstall
    
    remove_service
    remove_application_files
    remove_configuration
    remove_logs
    remove_temp_files
    remove_user
    remove_crontab
    cleanup_journald
    
    if verify_removal; then
        show_final_info
    else
        log_warning "Удаление завершено с предупреждениями"
        show_final_info
    fi
}

# Запуск
main "$@" 