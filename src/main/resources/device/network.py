#!/usr/bin/env python3
"""
Модуль сетевых операций для Advisio Display Service
"""
import time
import requests
from typing import Optional
from .config import config
from .exceptions import NetworkError, DeviceRegistrationError
from .logger import get_logger

logger = get_logger(__name__)


class HttpClient:
    """HTTP клиент с поддержкой повторных попыток"""
    
    def __init__(self):
        self.session = requests.Session()
        self.session.timeout = config.request_timeout
    
    def request(self, url: str, method: str = 'GET', **kwargs) -> requests.Response:
        """
        Выполнение HTTP запроса с повторными попытками
        
        Args:
            url: URL для запроса
            method: HTTP метод
            **kwargs: Дополнительные параметры запроса
            
        Returns:
            Response объект
            
        Raises:
            NetworkError: При ошибке сети
        """
        last_exception = None
        
        for attempt in range(1, config.max_retries + 1):
            try:
                logger.debug(f"Attempt {attempt}/{config.max_retries}: {method.upper()} {url}")
                
                response = self.session.request(
                    method.upper(),
                    url,
                    **kwargs
                )
                response.raise_for_status()
                
                logger.debug(f"Request successful (status {response.status_code})")
                return response
                
            except requests.RequestException as e:
                last_exception = e
                logger.warning(f"Attempt {attempt} failed: {str(e)}")
                
                if attempt < config.max_retries:
                    time.sleep(config.retry_delay)
        
        logger.error(f"All attempts failed for {url}")
        raise NetworkError(f"Request failed after {config.max_retries} attempts: {str(last_exception)}") from last_exception


class ApiClient:
    """Клиент для работы с API Advisio"""
    
    def __init__(self):
        self.http_client = HttpClient()
        self.base_url = config.context_path
    
    def check_registration(self, serial: str) -> bool:
        """
        Проверка регистрации устройства
        
        Args:
            serial: Серийный номер устройства
            
        Returns:
            True если устройство зарегистрировано
            
        Raises:
            DeviceRegistrationError: При ошибке проверки регистрации
        """
        try:
            logger.info(f"Checking registration for device {serial}")
            
            url = f"{self.base_url}/is_register?serial={serial}"
            response = self.http_client.request(url)
            result = response.text.strip().lower()
            
            if result == "false":
                logger.info("Device not registered, attempting registration")
                return self.register_device(serial)
            elif result == "true":
                logger.info("Device is already registered")
                return True
            else:
                raise DeviceRegistrationError(f"Unexpected response: {result}")
                
        except NetworkError:
            raise
        except Exception as e:
            raise DeviceRegistrationError(f"Registration check failed: {str(e)}") from e
    
    def register_device(self, serial: str) -> bool:
        """
        Регистрация нового устройства
        
        Args:
            serial: Серийный номер устройства
            
        Returns:
            True при успешной регистрации
            
        Raises:
            DeviceRegistrationError: При ошибке регистрации
        """
        try:
            logger.info(f"Registering device {serial}")
            
            url = f"{self.base_url}/register?serial={serial}"
            self.http_client.request(url, method='POST')
            
            logger.info("Device registration successful")
            return True
            
        except NetworkError:
            raise
        except Exception as e:
            raise DeviceRegistrationError(f"Registration failed: {str(e)}") from e
    
    def get_image_url(self, serial: str) -> Optional[str]:
        """
        Получение URL изображения для устройства
        
        Args:
            serial: Серийный номер устройства
            
        Returns:
            URL изображения или None если URL не изменился
        """
        try:
            logger.debug(f"Fetching image URL for device {serial}")
            
            url = f"{self.base_url}/upload?serial={serial}"
            response = self.http_client.request(url)
            image_url = response.text.strip()
            
            if not image_url.startswith(('http://', 'https://')):
                raise NetworkError(f"Invalid URL format: {image_url}")
            
            return image_url
            
        except Exception as e:
            logger.error(f"Failed to get image URL: {str(e)}")
            return None
    
    def download_image(self, url: str) -> bytes:
        """
        Загрузка изображения
        
        Args:
            url: URL изображения
            
        Returns:
            Байты изображения
            
        Raises:
            NetworkError: При ошибке загрузки
        """
        try:
            logger.info(f"Starting image download from {url}")
            
            response = self.http_client.request(url, stream=True)
            content_length = int(response.headers.get('Content-Length', 0))
            content_type = response.headers.get('Content-Type', 'unknown')
            
            logger.debug(f"Content-Type: {content_type}, Size: {content_length} bytes")
            
            if content_length < config.image_min_size:
                raise NetworkError(f"Image too small ({content_length} bytes)")
            
            # Потоковая загрузка
            image_data = b''
            for chunk in response.iter_content(chunk_size=8192):
                if chunk:
                    image_data += chunk
            
            if not image_data:
                raise NetworkError("Received empty image data")
            
            logger.debug(f"Downloaded {len(image_data)} bytes")
            return image_data
            
        except NetworkError:
            raise
        except Exception as e:
            raise NetworkError(f"Image download failed: {str(e)}") from e 