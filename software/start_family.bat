@echo off
setlocal
cd /d "%~dp0"
set "DEVICE_ID=cabinet01"
if not "%~1"=="" set "DEVICE_ID=%~1"
if "%DEVICE_ID%"=="cabinet01" start "Quan ly thanh vien" .venv\Scripts\python.exe membership.py
.venv\Scripts\python.exe cloud_sync.py --family
pause
