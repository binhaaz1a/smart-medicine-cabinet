@echo off
powershell.exe -NoProfile -Command "Get-NetTCPConnection -LocalPort 8787 -State Listen -ErrorAction SilentlyContinue | ForEach-Object { Get-CimInstance Win32_Process -Filter ('ProcessId=' + $_.OwningProcess) } | Where-Object { $_.Name -eq 'python.exe' -and $_.CommandLine -match 'serve_iphone[.]py' } | ForEach-Object { Stop-Process -Id $_.ProcessId }"
