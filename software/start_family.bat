@echo off
setlocal
cd /d "%~dp0"
set "GOOGLE_APPLICATION_CREDENTIALS=C:\dev\firebase-secrets\serviceAccountKey.json"
set "DEVICE_ID=cabinet01"
if not "%~1"=="" set "DEVICE_ID=%~1"
.venv\Scripts\python.exe cloud_sync.py --family
pause
