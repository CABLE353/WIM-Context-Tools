@echo off
setlocal

net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    powershell -NoProfile -Command "$q=[char]34; Start-Process cmd.exe -Verb RunAs -ArgumentList ('/c ' + $q + $q + $env:ELEV_SCRIPT + $q + $q)"
    exit /b
)

set "INSTALL_DIR=%ProgramFiles%\WIMContextTools"

echo [INFO] Removing registry entries...
reg delete "HKCR\SystemFileAssociations\.wim\shell\SplitWIM_Admin" /f >nul 2>&1
reg delete "HKCR\SystemFileAssociations\.swm\shell\CombineSWM_Admin" /f >nul 2>&1

if exist "%INSTALL_DIR%" (
    echo [INFO] Removing "%INSTALL_DIR%"...
    rmdir /s /q "%INSTALL_DIR%"
)

echo [SUCCESS] WIM Context Tools uninstalled cleanly.
pause
endlocal