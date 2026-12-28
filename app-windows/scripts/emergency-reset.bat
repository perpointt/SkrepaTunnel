@echo off
chcp 65001 >nul
echo === SkrepaTunnel — Аварийное восстановление сети Windows ===
echo.

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Запрашиваем права администратора...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo [1/4] Останавливаем sing-box.exe...
taskkill /F /IM sing-box.exe >nul 2>&1

echo [2/4] Восстанавливаем политику Windows Firewall...
netsh advfirewall set allprofiles firewallpolicy blockinbound,allowoutbound >nul 2>&1

echo [3/4] Удаляем правила Kill Switch SkrepaTunnel...
for %%R in (
    SkrepaTunnel-KS-SingBox
    SkrepaTunnel-KS-TUN
    SkrepaTunnel-KS-DHCP
    SkrepaTunnel-KS-LAN-TCP
    SkrepaTunnel-KS-LAN-UDP
    SkrepaTunnel-KS-LAN-ICMPv4
    SkrepaTunnel-KS-LAN-ICMPv6
    SkrepaTunnel-KS-Loopback
) do (
    netsh advfirewall firewall delete rule name="%%R" >nul 2>&1
)

if exist "%APPDATA%\SkrepaTunnel\killswitch-state.json" (
    del /F /Q "%APPDATA%\SkrepaTunnel\killswitch-state.json" >nul 2>&1
)

echo [4/4] Сбрасываем кэш DNS...
ipconfig /flushdns >nul 2>&1

echo.
echo Готово! Сеть возвращена в обычный режим.
pause
