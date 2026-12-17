@echo off
cd /d C:\dev\smart-medicine-cabinet\software
start "face_service" cmd /k ".venv\Scripts\python face_service.py"
start "bridge" cmd /k ".venv\Scripts\python bridge.py"
start "dashboard" cmd /k ".venv\Scripts\python -m streamlit run dashboard.py --server.address 0.0.0.0"