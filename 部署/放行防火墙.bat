@echo off
chcp 65001 >nul
title 放行 8765 端口

echo 正在添加 Windows 防火墙入站规则（需要管理员权限，会弹 UAC）...
netsh advfirewall firewall delete rule name="山鸡杀 8765" >nul 2>nul
netsh advfirewall firewall add rule name="山鸡杀 8765" dir=in action=allow protocol=TCP localport=8765
if errorlevel 1 (
    echo [失败] 请右键本文件，选择「以管理员身份运行」。
) else (
    echo [成功] 已放行 TCP 8765。
)
echo.
echo 注意：云服务器的「安全组 / 防火墙」还要在网页控制台单独放行 8765/TCP。
pause
