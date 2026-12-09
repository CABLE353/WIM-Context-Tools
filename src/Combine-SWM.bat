@echo off
setlocal enabledelayedexpansion

if "%~1"=="" (
    echo [ERROR] No SWM file specified.
    pause
    exit /b 1
)

:: Atomic directory lock to block duplicate launches when multiple .swm files are selected
set "LOCKDIR=%TEMP%\WIMContextTools_Combine.lock"
mkdir "%LOCKDIR%" 2>nul
if %errorlevel% neq 0 exit /b

:: Self-elevate if not Administrator
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    set "ELEV_TARGET=%~1"
    powershell -NoProfile -Command "Start-Process -FilePath $env:ELEV_SCRIPT -ArgumentList ('\"' + $env:ELEV_TARGET + '\"') -Verb RunAs"
    timeout /t 1 /nobreak >nul
    rmdir "%LOCKDIR%" 2>nul
    exit /b
)

title Combine SWM to WIM

set "input=%~1"
set "folder=%~dp1"
set "filename=%~n1"

:: Strip trailing numeric suffix unless followed by a letter (e.g., install2 -> install, install2a -> install2a)
set "basename=%filename%"
echo(%filename%| findstr /r "[0-9][A-Za-z]$" >nul
if %errorlevel% neq 0 (
    :stripDigits
    set "lastChar=!basename:~-1!"
    echo(!lastChar!| findstr /r "[0-9]" >nul
    if !errorlevel! equ 0 (
        set "basename=!basename:~0,-1!"
        if defined basename goto stripDigits
    )
)

set "basefile=%folder%%basename%.swm"
set "swmPattern=%folder%%basename%*.swm"
set "outputfile=%folder%%basename%.wim"

if not exist "%basefile%" (
    echo [ERROR] Could not find base SWM: "%basefile%"
    goto cleanup_error
)

echo [INFO] Base SWM   : "%basefile%"
echo [INFO] Matched parts:
set /a partCount=0
for %%F in ("%swmPattern%") do (
    echo    [+] %%~nxF
    set /a partCount+=1
)
echo [INFO] Total parts: !partCount!
echo.

if exist "%outputfile%" (
    set "overwrite="
    set /p "overwrite=[WARN] "%outputfile%" already exists. Overwrite? (Y/N): "
    if /i not "!overwrite!"=="Y" goto cleanup_ok
    del /f /q "%outputfile%" >nul 2>&1
)

:: Export every image index present in the SWM set
set /a exportedCount=0
for /f "tokens=3" %%I in ('dism /English /Get-WimInfo /WimFile:"%basefile%" ^| findstr /b /c:"Index : "') do (
    echo [INFO] Exporting Index %%I to "%outputfile%"...
    dism /Export-Image /SourceImageFile:"%basefile%" /SWMFile:"%swmPattern%" /SourceIndex:%%I /DestinationImageFile:"%outputfile%" /Compress:max /CheckIntegrity
    if !errorlevel! neq 0 (
        echo.
        echo [ERROR] DISM failed on Index %%I with exit code !errorlevel!.
        goto cleanup_error
    )
    set /a exportedCount+=1
    echo.
)

if !exportedCount! equ 0 (
    echo [ERROR] No image indexes were found in "%basefile%".
    goto cleanup_error
)

echo [SUCCESS] Combined !exportedCount! image index(es) into: "%outputfile%"

:cleanup_ok
rmdir "%LOCKDIR%" 2>nul
pause
endlocal
exit /b 0

:cleanup_error
rmdir "%LOCKDIR%" 2>nul
pause
endlocal
exit /b 1