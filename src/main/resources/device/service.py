#!/usr/bin/env python3
"""
Основной сервисный модуль для Advisio Display Service
"""
import time
import signal
import sys
from typing import Optional
from .config import config
from .exceptions import AdvisioError
from .logger import setup_logger, get_logger
from .system import SystemManager, DeviceManager
from .network import ApiClient
from .image_processor import ImageProcessor, ImageCache
from .display import DisplayManager

logger = get_logger(__name__)


class AdvisioDisplayService:
    """Основной сервис отображения Advisio"""
    
    def __init__(self):
        self.running = False
        self.serial: Optional[str] = None
        
        # Инициализация компонентов
        self.system_manager = SystemManager()
        self.device_manager = DeviceManager()
        self.api_client = ApiClient()
        self.image_processor = ImageProcessor()
        self.image_cache = ImageCache()
        self.display_manager = DisplayManager()
        
        # Настройка обработчиков сигналов
        self._setup_signal_handlers()
    
    def _setup_signal_handlers(self) -> None:
        """Настройка обработчиков сигналов для graceful shutdown"""
        signal.signal(signal.SIGINT, self._signal_handler)
        signal.signal(signal.SIGTERM, self._signal_handler)
    
    def _signal_handler(self, signum, frame) -> None:
        """Обработчик сигналов для остановки сервиса"""
        logger.info(f"Received signal {signum}, shutting down...")
        self.running = False
    
    def initialize(self) -> None:
        """
        Инициализация сервиса
        
        Raises:
            AdvisioError: При ошибке инициализации
        """
        try:
            logger.info("=== Starting Advisio Display Service ===")
            
            # Инициализация системы
            self.system_manager.initialize_system()
            
            # Получение серийного номера
            self.serial = self.device_manager.get_or_create_serial()
            
            # Создание изображения по умолчанию
            self.device_manager.create_default_image()
            
            logger.info("Service initialized successfully")
            
        except Exception as e:
            raise AdvisioError(f"Initialization failed: {str(e)}") from e
    
    def check_registration(self) -> bool:
        """
        Проверка регистрации устройства
        
        Returns:
            True если устройство зарегистрировано
        """
        try:
            return self.api_client.check_registration(self.serial)
        except Exception as e:
            logger.error(f"Registration check failed: {e}")
            return False
    
    def update_image(self) -> bool:
        """
        Обновление изображения
        
        Returns:
            True если изображение обновлено
        """
        try:
            # Получение URL изображения
            image_url = self.api_client.get_image_url(self.serial)
            if not image_url:
                logger.debug("No new image URL received")
                return True
            
            # Проверка изменения URL
            if not self.image_cache.is_url_changed(image_url):
                logger.info("Image URL unchanged, using cached version")
                return True
            
            # Загрузка изображения
            logger.info("Downloading new image...")
            image_data = self.api_client.download_image(image_url)
            
            # Обработка изображения
            if self.image_processor.process_image(image_data, config.current_image):
                # Сохранение нового URL в кэш
                self.image_cache.save_url(image_url)
                logger.info("Image updated successfully")
                return True
            else:
                logger.error("Failed to process image")
                return False
                
        except Exception as e:
            logger.error(f"Image update failed: {e}")
            return False
    
    def display_current_image(self) -> bool:
        """
        Отображение текущего изображения
        
        Returns:
            True если изображение отображено
        """
        try:
            image_path = self.display_manager.get_current_image_path()
            return self.display_manager.display_image(image_path)
        except Exception as e:
            logger.error(f"Display failed: {e}")
            return False
    
    def run(self) -> None:
        """
        Основной цикл работы сервиса
        """
        self.running = True
        logger.info(f"Starting main loop for device {self.serial}")
        
        # Первоначальная проверка регистрации
        if not self.check_registration():
            logger.warning("Using default image due to registration failure")
            if not self.display_current_image():
                logger.critical("Failed to display default image")
                return
        
        # Основной цикл
        while self.running:
            try:
                # Обновление изображения
                if not self.update_image():
                    logger.warning("Image update failed, using cached version")
                
                # Отображение изображения
                if not self.display_current_image():
                    logger.error("Display failed, attempting to show default image")
                    self.display_manager.display_image(config.default_image)
                
                # Ожидание следующего цикла
                logger.debug(f"Waiting {config.update_interval} seconds before next update")
                time.sleep(config.update_interval)
                
            except KeyboardInterrupt:
                logger.info("Service stopped by user")
                break
            except Exception as e:
                logger.error(f"Main loop error: {str(e)}")
                logger.info("Attempting to display default image")
                self.display_manager.display_image(config.default_image)
                time.sleep(config.error_retry_delay)
    
    def cleanup(self) -> None:
        """Очистка ресурсов"""
        try:
            self.display_manager.cleanup()
            logger.info("Service stopped")
        except Exception as e:
            logger.error(f"Cleanup error: {e}")


def main():
    """Точка входа в приложение"""
    # Настройка логирования
    setup_logger()
    
    service = None
    try:
        # Создание и инициализация сервиса
        service = AdvisioDisplayService()
        service.initialize()
        
        # Запуск основного цикла
        service.run()
        
    except KeyboardInterrupt:
        logger.info("Service interrupted by user")
    except Exception as e:
        logger.critical(f"Fatal error: {str(e)}", exc_info=True)
        sys.exit(1)
    finally:
        if service:
            service.cleanup()


if __name__ == "__main__":
    main() 