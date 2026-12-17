@echo off
cd /d "%~dp0"
python serve_iphone.py
if errorlevel 1 pause
