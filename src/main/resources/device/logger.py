#!/usr/bin/env python3
"""
Модуль настройки логирования для Advisio Display Service
"""
import logging
import sys
from typing import Optional
from .config import config


def setup_logger(name: str = __name__, level: Optional[str] = None) -> logging.Logger:
    """
    Настройка логгера с файловым и консольным выводом
    
    Args:
        name: Имя логгера
        level: Уровень логирования (если None, берется из конфигурации)
    
    Returns:
        Настроенный логгер
    """
    logger = logging.getLogger(name)
    
    # Установка уровня логирования
    log_level = getattr(logging, level or config.log_level.upper())
    logger.setLevel(log_level)
    
    # Очистка существующих обработчиков
    logger.handlers.clear()
    
    # Создание форматтера
    formatter = logging.Formatter(config.log_format)
    
    # Файловый обработчик
    try:
        file_handler = logging.FileHandler(config.log_file)
        file_handler.setLevel(log_level)
        file_handler.setFormatter(formatter)
        logger.addHandler(file_handler)
    except (PermissionError, FileNotFoundError) as e:
        # Если не удается создать файловый логгер, используем только консольный
        print(f"Warning: Could not create file logger: {e}", file=sys.stderr)
    
    # Консольный обработчик
    console_handler = logging.StreamHandler()
    console_handler.setLevel(log_level)
    console_handler.setFormatter(formatter)
    logger.addHandler(console_handler)
    
    return logger


def get_logger(name: str = __name__) -> logging.Logger:
    """
    Получение настроенного логгера
    
    Args:
        name: Имя логгера
    
    Returns:
        Настроенный логгер
    """
    return logging.getLogger(name) 