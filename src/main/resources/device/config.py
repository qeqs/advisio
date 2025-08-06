#!/usr/bin/env python3
"""
Конфигурационный модуль для Advisio Display Service
"""
import os
from dataclasses import dataclass
from typing import Optional


@dataclass
class Config:
    """Конфигурация приложения"""
    
    # Пути к файлам
    serial_file: str = "/etc/advisio_device_id"
    default_image: str = "/tmp/default.jpg"
    current_image: str = "/tmp/current.jpg"
    image_url_cache: str = "/tmp/last_image_url.txt"
    log_file: str = "/var/log/advisio_display.log"
    
    # Сетевые настройки
    context_path: str = "http://185.129.146.54:8181/advisio"
    request_timeout: int = 15
    max_retries: int = 3
    retry_delay: int = 5
    
    # Интервалы
    update_interval: int = 60  # секунд между обновлениями
    error_retry_delay: int = 10  # задержка при ошибках
    
    # Настройки изображений
    image_min_size: int = 1024  # минимальный размер изображения в байтах
    image_quality: int = 85  # качество JPEG
    image_size: tuple = (800, 600)  # размер изображения по умолчанию
    
    # Настройки логирования
    log_level: str = "INFO"
    log_format: str = "%(asctime)s - %(levelname)s - %(message)s"
    
    # Настройки отображения
    fbi_timeout: int = 10
    fbi_display: str = "1"  # номер дисплея
    
    @classmethod
    def from_env(cls) -> 'Config':
        """Создание конфигурации из переменных окружения"""
        return cls(
            serial_file=os.getenv('ADVISIO_SERIAL_FILE', cls.serial_file),
            context_path=os.getenv('ADVISIO_CONTEXT_PATH', cls.context_path),
            default_image=os.getenv('ADVISIO_DEFAULT_IMAGE', cls.default_image),
            current_image=os.getenv('ADVISIO_CURRENT_IMAGE', cls.current_image),
            image_url_cache=os.getenv('ADVISIO_IMAGE_URL_CACHE', cls.image_url_cache),
            log_file=os.getenv('ADVISIO_LOG_FILE', cls.log_file),
            request_timeout=int(os.getenv('ADVISIO_REQUEST_TIMEOUT', cls.request_timeout)),
            max_retries=int(os.getenv('ADVISIO_MAX_RETRIES', cls.max_retries)),
            retry_delay=int(os.getenv('ADVISIO_RETRY_DELAY', cls.retry_delay)),
            update_interval=int(os.getenv('ADVISIO_UPDATE_INTERVAL', cls.update_interval)),
            error_retry_delay=int(os.getenv('ADVISIO_ERROR_RETRY_DELAY', cls.error_retry_delay)),
            image_min_size=int(os.getenv('ADVISIO_IMAGE_MIN_SIZE', cls.image_min_size)),
            image_quality=int(os.getenv('ADVISIO_IMAGE_QUALITY', cls.image_quality)),
            log_level=os.getenv('ADVISIO_LOG_LEVEL', cls.log_level),
            fbi_timeout=int(os.getenv('ADVISIO_FBI_TIMEOUT', cls.fbi_timeout)),
            fbi_display=os.getenv('ADVISIO_FBI_DISPLAY', cls.fbi_display),
        )


# Глобальный экземпляр конфигурации
config = Config.from_env() 