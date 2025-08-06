#!/usr/bin/env python3
"""
Advisio Display Service - модульная система отображения изображений
"""

__version__ = "2.0.0"
__author__ = "Advisio Team"

from .service import AdvisioDisplayService, main
from .config import config
from .exceptions import AdvisioError

__all__ = [
    'AdvisioDisplayService',
    'main',
    'config',
    'AdvisioError'
] 