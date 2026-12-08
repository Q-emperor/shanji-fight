@echo off
chcp 65001 >nul
cd /d "%~dp0"
title 山鸡杀服务器

echo ============================================
echo  山鸡杀服务器 · 守护启动
echo  Ctrl+C 或关闭窗口即停止
echo ============================================

:loop
echo.
echo [%date% %time%] 启动服务器...
山鸡杀服务器.exe
echo [%date% %time%] 服务器退出（崩溃/被关），5 秒后自动重启
timeout /t 5 /nobreak >nul
goto loop
