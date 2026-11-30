@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"
title NetCord - Durum

powershell -NoProfile -ExecutionPolicy Bypass -NoLogo -File "%~dp0engine\status.ps1" -RepoRoot '%~dp0' %*
echo.
pause
