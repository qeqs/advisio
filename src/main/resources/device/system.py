#!/usr/bin/env python3
"""
Модуль системных операций для Advisio Display Service
"""
import os
import subprocess
import uuid
from typing import Optional
from .config import config
from .exceptions import SystemInitializationError, SerialError
from .logger import get_logger

logger = get_logger(__name__)


class SystemManager:
    """Менеджер системных операций"""
    
    def __init__(self):
        self.required_tools = ['fbi', 'convert']
    
    def initialize_system(self) -> None:
        """
        Инициализация системы и проверка зависимостей
        
        Raises:
            SystemInitializationError: При ошибке инициализации
        """
        logger.info("Initializing system...")
        try:
            # Проверка необходимых утилит
            self._check_dependencies()
            
            # Создание необходимых директорий
            self._create_directories()
            
            logger.info("System initialization completed")
        except Exception as e:
            raise SystemInitializationError(f"Initialization failed: {str(e)}") from e
    
    def _check_dependencies(self) -> None:
        """Проверка наличия необходимых утилит"""
        for tool in self.required_tools:
            try:
                subprocess.run(
                    ["which", tool], 
                    check=True,
                    stdout=subprocess.PIPE, 
                    stderr=subprocess.PIPE,
                    timeout=10
                )
                logger.debug(f"Tool {tool} found")
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
                raise SystemInitializationError(f"Missing dependency: {tool}") from e
    
    def _create_directories(self) -> None:
        """Создание необходимых директорий"""
        directories = [
            os.path.dirname(config.serial_file),
            os.path.dirname(config.image_url_cache),
            os.path.dirname(config.log_file)
        ]
        
        for directory in directories:
            if directory:
                os.makedirs(directory, exist_ok=True)
                logger.debug(f"Created directory: {directory}")


class DeviceManager:
    """Менеджер устройства"""
    
    def __init__(self):
        self.serial: Optional[str] = None
    
    def get_or_create_serial(self) -> str:
        """
        Генерация/получение уникального идентификатора устройства
        
        Returns:
            Серийный номер устройства
            
        Raises:
            SerialError: При ошибке работы с серийным номером
        """
        try:
            # Попытка чтения существующего serial
            if os.path.exists(config.serial_file):
                with open(config.serial_file, "r") as f:
                    serial = f.read().strip()
                    if self._validate_serial(serial):
                        logger.info(f"Using existing serial: {serial}")
                        self.serial = serial
                        return serial
            
            # Генерация нового serial
            return self._create_new_serial()
            
        except Exception as e:
            raise SerialError(f"Serial error: {str(e)}") from e
    
    def _validate_serial(self, serial: str) -> bool:
        """Валидация серийного номера"""
        if not serial or len(serial) != 36:
            return False
        
        try:
            uuid.UUID(serial)
            return True
        except ValueError:
            return False
    
    def _create_new_serial(self) -> str:
        """Создание нового серийного номера"""
        serial = str(uuid.uuid4())
        
        try:
            with open(config.serial_file, "w") as f:
                f.write(serial)
            os.chmod(config.serial_file, 0o644)
            logger.info(f"Generated new serial: {serial}")
            self.serial = serial
            return serial
        except Exception as e:
            # Fallback - временный serial
            logger.warning(f"Could not save serial to file: {e}")
            temp_serial = str(uuid.uuid4())
            logger.warning(f"Using temporary serial: {temp_serial}")
            self.serial = temp_serial
            return temp_serial
    
    def create_default_image(self) -> None:
        """
        Создание изображения-заглушки
        
        Raises:
            SystemInitializationError: При ошибке создания изображения
        """
        if os.path.exists(config.default_image):
            logger.debug("Default image already exists")
            return
        
        logger.info("Creating default image...")
        try:
            width, height = config.image_size
            subprocess.run(
                [
                    "convert", "-size", f"{width}x{height}", "xc:black",
                    "-pointsize", "72", "-fill", "white",
                    "-gravity", "center", "-annotate", "0",
                    "Loading...", config.default_image
                ],
                check=True,
                timeout=30,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE
            )
            logger.info("Default image created successfully")
        except subprocess.CalledProcessError as e:
            raise SystemInitializationError(f"Failed to create default image: {e.stderr.decode().strip()}") from e
        except subprocess.TimeoutExpired:
            raise SystemInitializationError("Default image creation timed out") from e
        except Exception as e:
            raise SystemInitializationError(f"Failed to create default image: {str(e)}") from e 