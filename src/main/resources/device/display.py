#!/usr/bin/env python3
"""
Модуль отображения изображений для Advisio Display Service
"""
import os
import subprocess
from typing import Optional
from .config import config
from .exceptions import DisplayError
from .logger import get_logger

logger = get_logger(__name__)


class DisplayManager:
    """Менеджер отображения изображений"""
    
    def __init__(self):
        self.fbi_process: Optional[subprocess.Popen] = None
    
    def display_image(self, image_path: str) -> bool:
        """
        Отображение изображения на экране
        
        Args:
            image_path: Путь к изображению
            
        Returns:
            True при успешном отображении
            
        Raises:
            DisplayError: При ошибке отображения
        """
        try:
            if not os.path.exists(image_path):
                raise DisplayError(f"Image file not found: {image_path}")
            
            logger.debug(f"Attempting to display {image_path}")
            
            # Остановка предыдущего процесса fbi если он запущен
            self._stop_fbi()
            
            # Запуск нового процесса fbi
            self.fbi_process = subprocess.Popen(
                [
                    "fbi", 
                    "-T", config.fbi_display, 
                    "-noverbose", 
                    "-a", 
                    "-once", 
                    image_path
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE
            )
            
            # Проверка успешности запуска
            try:
                self.fbi_process.wait(timeout=config.fbi_timeout)
                if self.fbi_process.returncode != 0:
                    stderr = self.fbi_process.stderr.read().decode().strip()
                    raise DisplayError(f"fbi failed: {stderr}")
            except subprocess.TimeoutExpired:
                # fbi работает в фоновом режиме, это нормально
                logger.debug("fbi started successfully")
            
            logger.info("Image displayed successfully")
            return True
            
        except subprocess.TimeoutExpired:
            logger.error("fbi command timed out")
            return False
        except subprocess.CalledProcessError as e:
            logger.error(f"fbi failed: {e.stderr.decode().strip()}")
            return False
        except Exception as e:
            logger.error(f"Display error: {str(e)}")
            return False
    
    def _stop_fbi(self) -> None:
        """Остановка процесса fbi"""
        if self.fbi_process and self.fbi_process.poll() is None:
            try:
                logger.debug("Stopping previous fbi process")
                self.fbi_process.terminate()
                self.fbi_process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                logger.warning("Force killing fbi process")
                self.fbi_process.kill()
            except Exception as e:
                logger.warning(f"Error stopping fbi: {e}")
    
    def cleanup(self) -> None:
        """Очистка ресурсов"""
        self._stop_fbi()
    
    def get_current_image_path(self) -> str:
        """
        Получение пути к текущему изображению
        
        Returns:
            Путь к изображению для отображения
        """
        if os.path.exists(config.current_image):
            return config.current_image
        else:
            return config.default_image 