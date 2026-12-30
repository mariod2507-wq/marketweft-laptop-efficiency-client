@echo off
setlocal
cd /d "%~dp0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -File "%~dp0Marketweft-Laptop.ps1" -Mode Restore
echo.
echo If an error appeared, review the README. Do not change security settings.
pause
