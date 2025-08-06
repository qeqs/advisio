# Advisio Display Service - Руководство по установке

## Обзор

Advisio Display Service - это модульная система отображения изображений для Linux-устройств, включая Raspberry Pi. Поддерживаются различные способы установки и развертывания.

## Способы установки

### 1. Стандартная установка (Linux)

Подходит для большинства Linux-дистрибутивов: Ubuntu, Debian, CentOS, RHEL.

```bash
# Скачивание и установка
sudo chmod +x install.sh
sudo ./install.sh
```

**Что делает установщик:**
- Определяет дистрибутив Linux
- Устанавливает системные зависимости
- Создает пользователя `advisio`
- Копирует файлы приложения в `/opt/advisio/device/`
- Настраивает systemd сервис
- Создает конфигурационный файл
- Настраивает логирование

### 2. Установка на Raspberry Pi

Специализированный установщик с оптимизациями для Raspberry Pi.

```bash
# Скачивание и установка
sudo chmod +x install-raspberry-pi.sh
sudo ./install-raspberry-pi.sh
```

**Дополнительные возможности для Raspberry Pi:**
- Автоматическое определение Raspberry Pi
- Оптимизация настроек `/boot/config.txt`
- Отключение ненужных сервисов (Bluetooth)
- Настройка GPU памяти
- Создание скрипта мониторинга
- Оптимизированные настройки systemd

### 3. Docker установка

Для изолированного развертывания в контейнерах.

```bash
# Скачивание и установка
chmod +x install-docker.sh
./install-docker.sh
```

**Особенности Docker установки:**
- Создание Dockerfile и docker-compose.yml
- Изолированная среда выполнения
- Простое управление через скрипт `manage-docker.sh`
- Поддержка переменных окружения через `.env`

## Управление сервисом

### Systemd (стандартная установка)

```bash
# Запуск
sudo systemctl start advisio-display

# Остановка
sudo systemctl stop advisio-display

# Перезапуск
sudo systemctl restart advisio-display

# Статус
sudo systemctl status advisio-display

# Включение автозапуска
sudo systemctl enable advisio-display

# Просмотр логов
sudo journalctl -u advisio-display -f
```

### Docker

```bash
# Управление через скрипт
./manage-docker.sh start      # Запуск
./manage-docker.sh stop       # Остановка
./manage-docker.sh restart    # Перезапуск
./manage-docker.sh logs       # Логи
./manage-docker.sh status     # Статус

# Или напрямую через docker-compose
docker-compose up -d          # Запуск
docker-compose down           # Остановка
docker-compose logs -f        # Логи
```

## Конфигурация

### Переменные окружения

Основные настройки можно изменить через переменные окружения:

```bash
# API настройки
ADVISIO_CONTEXT_PATH=http://185.129.146.54:8181/advisio

# Интервалы
ADVISIO_UPDATE_INTERVAL=60          # секунд между обновлениями
ADVISIO_ERROR_RETRY_DELAY=10        # задержка при ошибках

# Сетевые настройки
ADVISIO_REQUEST_TIMEOUT=15          # таймаут HTTP запросов
ADVISIO_MAX_RETRIES=3               # максимальное количество попыток
ADVISIO_RETRY_DELAY=5               # задержка между попытками

# Логирование
ADVISIO_LOG_LEVEL=INFO              # уровень логирования
ADVISIO_LOG_FILE=/var/log/advisio/advisio_display.log

# Изображения
ADVISIO_IMAGE_MIN_SIZE=1024         # минимальный размер изображения
ADVISIO_IMAGE_QUALITY=85            # качество JPEG
ADVISIO_IMAGE_SIZE=800,600          # размер изображения

# Отображение
ADVISIO_FBI_TIMEOUT=10              # таймаут для fbi
ADVISIO_FBI_DISPLAY=0               # номер дисплея
```

### Файлы конфигурации

**Стандартная установка:**
- `/etc/advisio/config.env` - основной конфигурационный файл

**Docker установка:**
- `.env` - файл переменных окружения для docker-compose

## Структура файлов

### Стандартная установка

```
/opt/advisio/device/          # Файлы приложения
├── advisio_display.py        # Основной скрипт
├── service.py               # Сервисный модуль
├── config.py                # Конфигурация
├── logger.py                # Логирование
├── exceptions.py            # Исключения
├── system.py                # Системные операции
├── network.py               # Сетевое взаимодействие
├── image_processor.py       # Обработка изображений
├── display.py               # Отображение
├── __init__.py              # Инициализация пакета
└── requirements.txt         # Python зависимости

/etc/advisio/                # Конфигурация
├── config.env               # Переменные окружения
└── device_id                # ID устройства

/var/log/advisio/            # Логи
├── advisio_display.log      # Основной лог
└── monitor.log              # Лог мониторинга (Raspberry Pi)

/etc/systemd/system/         # Systemd сервисы
└── advisio-display.service  # Service файл
```

### Docker установка

```
./                          # Корневая директория проекта
├── Dockerfile              # Docker образ
├── docker-compose.yml      # Docker Compose конфигурация
├── .env                    # Переменные окружения
├── .dockerignore           # Исключения для Docker
├── manage-docker.sh        # Скрипт управления
└── *.py                    # Файлы приложения
```

## Мониторинг и логирование

### Логи

**Стандартная установка:**
```bash
# Systemd логи
sudo journalctl -u advisio-display -f

# Файловые логи
tail -f /var/log/advisio/advisio_display.log

# Логи мониторинга (Raspberry Pi)
tail -f /var/log/advisio/monitor.log
```

**Docker установка:**
```bash
# Логи контейнера
docker-compose logs -f advisio-display
```

### Мониторинг (Raspberry Pi)

Автоматический скрипт мониторинга проверяет:
- Статус сервиса (автоматический перезапуск при сбое)
- Использование памяти
- Температуру процессора

Запускается каждые 5 минут через crontab.

## Удаление

### Стандартная установка

```bash
sudo chmod +x uninstall.sh
sudo ./uninstall.sh
```

**Что удаляется:**
- Systemd сервис
- Файлы приложения из `/opt/advisio/`
- Конфигурация из `/etc/advisio/`
- Логи из `/var/log/advisio/`
- Пользователь `advisio` (если не используется)
- Crontab записи
- Временные файлы

### Docker установка

```bash
# Остановка и удаление контейнеров
docker-compose down

# Удаление образов и томов
docker-compose down -v
docker system prune -f

# Или через скрипт
./manage-docker.sh cleanup
```

## Требования к системе

### Минимальные требования

- **ОС:** Linux (Ubuntu 18.04+, Debian 9+, CentOS 7+)
- **Python:** 3.7+
- **RAM:** 256 MB
- **Диск:** 100 MB свободного места
- **Сеть:** Интернет-соединение

### Системные зависимости

**Ubuntu/Debian/Raspberry Pi:**
```bash
python3 python3-pip python3-pil python3-pil.imagetk
fbi imagemagick curl wget git
```

**CentOS/RHEL:**
```bash
python3 python3-pip python3-pillow
fbi ImageMagick curl wget git
```

### Python зависимости

```
requests>=2.28.0
Pillow>=9.0.0
```

## Устранение неполадок

### Частые проблемы

**1. Сервис не запускается**
```bash
# Проверка статуса
sudo systemctl status advisio-display

# Просмотр логов
sudo journalctl -u advisio-display -n 50
```

**2. Проблемы с отображением**
```bash
# Проверка framebuffer
ls -la /dev/fb*

# Проверка fbi
fbi --version

# Проверка прав доступа
sudo chmod 666 /dev/fb0
```

**3. Проблемы с сетью**
```bash
# Проверка подключения к API
curl -v http://185.129.146.54:8181/advisio/health

# Проверка DNS
nslookup 185.129.146.54
```

**4. Проблемы с Docker**
```bash
# Проверка статуса контейнера
docker-compose ps

# Просмотр логов
docker-compose logs advisio-display

# Проверка доступа к framebuffer
ls -la /dev/fb0
```

### Диагностика

**Проверка всех компонентов:**
```bash
# Проверка Python модулей
python3 -c "import requests, PIL; print('OK')"

# Проверка системных утилит
which fbi convert python3

# Проверка прав доступа
ls -la /opt/advisio/device/
ls -la /var/log/advisio/
```

## Обновление

### Стандартная установка

```bash
# Остановка сервиса
sudo systemctl stop advisio-display

# Обновление файлов
sudo cp -r *.py /opt/advisio/device/
sudo chown -R advisio:advisio /opt/advisio/device/

# Запуск сервиса
sudo systemctl start advisio-display
```

### Docker установка

```bash
# Обновление
./manage-docker.sh update

# Или вручную
docker-compose pull
docker-compose up -d --build
```

## Безопасность

### Рекомендации

1. **Пользователь:** Сервис запускается под непривилегированным пользователем `advisio`
2. **Сеть:** Используйте HTTPS для API соединений
3. **Файлы:** Ограниченные права доступа к файлам
4. **Логи:** Ротация логов для экономии места
5. **Обновления:** Регулярно обновляйте систему и зависимости

### Docker безопасность

- Контейнер запускается в `privileged` режиме для доступа к framebuffer
- Используйте `--security-opt` для дополнительных ограничений
- Рассмотрите использование `--device` вместо `privileged`

## Поддержка

При возникновении проблем:

1. Проверьте логи сервиса
2. Убедитесь в корректности конфигурации
3. Проверьте системные требования
4. Обратитесь к разделу "Устранение неполадок"

Для получения дополнительной помощи создайте issue в репозитории проекта. 