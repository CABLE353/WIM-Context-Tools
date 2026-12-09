@echo off
setlocal

:: Self-elevate cleanly using [char]34 to avoid cmd.exe quote-stripping
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    powershell -NoProfile -Command "$q=[char]34; Start-Process cmd.exe -Verb RunAs -ArgumentList ('/c ' + $q + $q + $env:ELEV_SCRIPT + $q + $q)"
    exit /b
)

set "INSTALL_DIR=%ProgramFiles%\WIMContextTools"
set "SRC_DIR=%~dp0src"

if not exist "%SRC_DIR%\Split-WIM.bat" (
    echo [ERROR] Could not find "%SRC_DIR%\Split-WIM.bat".
    echo Run this installer from the extracted repository root folder.
    pause
    exit /b 1
)

echo [INFO] Installing WIM Context Tools to "%INSTALL_DIR%"...
if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"
copy /y "%SRC_DIR%\Split-WIM.bat" "%INSTALL_DIR%\Split-WIM.bat" >nul
copy /y "%SRC_DIR%\Combine-SWM.bat" "%INSTALL_DIR%\Combine-SWM.bat" >nul

echo [INFO] Registering Explorer context menus...

:: === Split WIM (.wim) ===
set "WIM_KEY=HKCR\SystemFileAssociations\.wim\shell\SplitWIM_Admin"
reg add "%WIM_KEY%" /ve /t REG_SZ /d "Split WIM (Admin)" /f >nul
reg add "%WIM_KEY%" /v "HasLUAShield" /t REG_SZ /d "" /f >nul
reg add "%WIM_KEY%" /v "Icon" /t REG_SZ /d "imageres.dll,-5302" /f >nul
reg add "%WIM_KEY%" /v "MultiSelectModel" /t REG_SZ /d "Single" /f >nul
reg add "%WIM_KEY%\command" /ve /t REG_SZ /d "\"%INSTALL_DIR%\Split-WIM.bat\" \"%%1\"" /f >nul

:: === Combine SWM (.swm) ===
set "SWM_KEY=HKCR\SystemFileAssociations\.swm\shell\CombineSWM_Admin"
reg add "%SWM_KEY%" /ve /t REG_SZ /d "Combine SWM to WIM (Admin)" /f >nul
reg add "%SWM_KEY%" /v "HasLUAShield" /t REG_SZ /d "" /f >nul
reg add "%SWM_KEY%" /v "Icon" /t REG_SZ /d "imageres.dll,-5302" /f >nul
reg add "%SWM_KEY%" /v "MultiSelectModel" /t REG_SZ /d "Single" /f >nul
reg add "%SWM_KEY%\command" /ve /t REG_SZ /d "\"%INSTALL_DIR%\Combine-SWM.bat\" \"%%1\"" /f >nul

echo [SUCCESS] Installation complete. Right-click any .wim or .swm file to use.
pause
endlocal