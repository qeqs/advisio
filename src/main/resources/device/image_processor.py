#!/usr/bin/env python3
"""
Модуль обработки изображений для Advisio Display Service
"""
import os
from io import BytesIO
from typing import Optional
from PIL import Image
from .config import config
from .exceptions import ImageProcessingError
from .logger import get_logger

logger = get_logger(__name__)


class ImageProcessor:
    """Процессор изображений"""
    
    def __init__(self):
        self.supported_formats = {'JPEG', 'JPG', 'PNG', 'BMP', 'GIF'}
    
    def process_image(self, image_data: bytes, output_path: str) -> bool:
        """
        Обработка и сохранение изображения
        
        Args:
            image_data: Байты изображения
            output_path: Путь для сохранения
            
        Returns:
            True при успешной обработке
            
        Raises:
            ImageProcessingError: При ошибке обработки
        """
        try:
            # Валидация изображения
            self._validate_image(image_data)
            
            # Конвертация и сохранение
            self._convert_and_save(image_data, output_path)
            
            logger.info("Image successfully processed")
            return True
            
        except Exception as e:
            raise ImageProcessingError(f"Image processing failed: {str(e)}") from e
    
    def _validate_image(self, image_data: bytes) -> None:
        """
        Валидация изображения
        
        Args:
            image_data: Байты изображения
            
        Raises:
            ImageProcessingError: При ошибке валидации
        """
        try:
            buffer = BytesIO(image_data)
            with Image.open(buffer) as img:
                logger.debug(f"Image format: {img.format}, Mode: {img.mode}, Size: {img.size}")
                
                # Проверка формата
                if img.format and img.format.upper() not in self.supported_formats:
                    raise ImageProcessingError(f"Unsupported image format: {img.format}")
                
                # Проверка размера
                if img.size[0] < 100 or img.size[1] < 100:
                    raise ImageProcessingError(f"Image too small: {img.size}")
                
                # Проверка целостности
                img.verify()
                
        except Exception as e:
            raise ImageProcessingError(f"Image validation failed: {str(e)}") from e
    
    def _convert_and_save(self, image_data: bytes, output_path: str) -> None:
        """
        Конвертация и сохранение изображения
        
        Args:
            image_data: Байты изображения
            output_path: Путь для сохранения
            
        Raises:
            ImageProcessingError: При ошибке сохранения
        """
        try:
            buffer = BytesIO(image_data)
            with Image.open(buffer) as img:
                # Конвертация в RGB если необходимо
                if img.mode != 'RGB':
                    logger.debug(f"Converting from {img.mode} to RGB")
                    img = img.convert('RGB')
                
                # Сохранение во временный файл
                temp_path = f"{output_path}.tmp"
                img.save(
                    temp_path, 
                    'JPEG', 
                    quality=config.image_quality, 
                    optimize=True
                )
                
                # Дополнительная проверка сохраненного файла
                with Image.open(temp_path) as saved_img:
                    saved_img.verify()
                
                # Атомарная замена файла
                os.replace(temp_path, output_path)
                
        except Exception as e:
            # Очистка временного файла при ошибке
            temp_path = f"{output_path}.tmp"
            if os.path.exists(temp_path):
                try:
                    os.remove(temp_path)
                except OSError:
                    pass
            raise ImageProcessingError(f"Failed to save image: {str(e)}") from e


class ImageCache:
    """Кэш URL изображений"""
    
    def __init__(self):
        self.cache_file = config.image_url_cache
    
    def get_cached_url(self) -> Optional[str]:
        """
        Получение закэшированного URL
        
        Returns:
            Закэшированный URL или None
        """
        try:
            if os.path.exists(self.cache_file):
                with open(self.cache_file, "r") as f:
                    cached_url = f.read().strip()
                    if cached_url:
                        return cached_url
        except Exception as e:
            logger.warning(f"Failed to read cached URL: {e}")
        
        return None
    
    def save_url(self, url: str) -> None:
        """
        Сохранение URL в кэш
        
        Args:
            url: URL для сохранения
        """
        try:
            with open(self.cache_file, "w") as f:
                f.write(url)
            logger.debug(f"URL cached: {url}")
        except Exception as e:
            logger.warning(f"Failed to cache URL: {e}")
    
    def is_url_changed(self, new_url: str) -> bool:
        """
        Проверка изменения URL
        
        Args:
            new_url: Новый URL
            
        Returns:
            True если URL изменился
        """
        cached_url = self.get_cached_url()
        return cached_url != new_url 