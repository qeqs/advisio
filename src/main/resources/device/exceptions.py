#!/usr/bin/env python3
"""
Пользовательские исключения для Advisio Display Service
"""


class AdvisioError(Exception):
    """Базовое исключение для всех ошибок Advisio"""
    pass


class SystemInitializationError(AdvisioError):
    """Ошибка инициализации системы"""
    pass


class DeviceRegistrationError(AdvisioError):
    """Ошибка регистрации устройства"""
    pass


class ImageDownloadError(AdvisioError):
    """Ошибка загрузки изображения"""
    pass


class ImageProcessingError(AdvisioError):
    """Ошибка обработки изображения"""
    pass


class DisplayError(AdvisioError):
    """Ошибка отображения"""
    pass


class NetworkError(AdvisioError):
    """Ошибка сети"""
    pass


class ConfigurationError(AdvisioError):
    """Ошибка конфигурации"""
    pass


class SerialError(AdvisioError):
    """Ошибка работы с серийным номером устройства"""
    pass 