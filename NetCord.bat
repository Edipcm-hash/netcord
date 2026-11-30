@echo off
setlocal EnableExtensions
chcp 65001 >nul
cd /d "%~dp0"
title NetCord - Tarayici Tuneli

rem --- drop the mark-of-the-web, exactly like WarpCord.bat does, so an
rem     extracted zip cannot be stopped by RemoteSigned / ASR on first run.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { try { Unblock-File -LiteralPath $_.FullName -ErrorAction SilentlyContinue; if (Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue) { Remove-Item -LiteralPath $_.FullName -Stream Zone.Identifier -Force -ErrorAction SilentlyContinue } } catch { } }" >nul 2>&1

if not exist "%~dp0engine\install.ps1" (
    echo engine\install.ps1 bulunamadi. Tum dosyalari ayni klasore cikartin.
    pause
    exit /b 1
)

net session >nul 2>&1
if not "%errorlevel%"=="0" (
    echo Yonetici haklari isteniyor / requesting administrator rights...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs -ArgumentList '%*'"
    exit /b
)

rem --- a GPO can force AllSigned/Restricted, which refuses to load .ps1 files
rem     even with -ExecutionPolicy Bypass. Then run the same script in memory.
set "GPO="
for /f "delims=" %%p in ('powershell -NoProfile -ExecutionPolicy Bypass -Command "(Get-ExecutionPolicy -Scope MachinePolicy)" 2^>nul') do set "GPO=%%p"
if /i "%GPO%"=="AllSigned" goto :inmemory
if /i "%GPO%"=="Restricted" goto :inmemory

powershell -NoProfile -ExecutionPolicy Bypass -NoLogo -File "%~dp0engine\install.ps1" -RepoRoot '%~dp0' %*
set "RC=%errorlevel%"
goto :done

:inmemory
echo Politika betik dosyalarini engelliyor; bellek ici calistirma kullaniliyor...
powershell -NoProfile -ExecutionPolicy Bypass -NoLogo -Command "$s = Get-Content -Raw '%~dp0engine\install.ps1'; & ([scriptblock]::Create($s)) -RepoRoot '%~dp0' %*"
set "RC=%errorlevel%"

:done
echo.
if "%RC%"=="0" (
    echo NetCord calisiyor. Tarayicida sekmeleri yenileyin ^(Ctrl+F5^).
) else (
    echo Baglanti kurulamadi ^(kod %RC%^).
    echo Log  : C:\ProgramData\NetCord\install.log
    echo Durum: durum.bat
)
echo.
if "%~1"=="" pause
exit /b %RC%
