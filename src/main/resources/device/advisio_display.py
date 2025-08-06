#!/usr/bin/env python3
"""
Advisio Display Service
Основной скрипт для запуска сервиса отображения
"""
import sys
import os

# Добавление текущей директории в путь для импорта модулей
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from service import main

if __name__ == "__main__":
    main() 