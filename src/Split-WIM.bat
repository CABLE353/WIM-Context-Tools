@echo off
setlocal enabledelayedexpansion

if "%~1"=="" (
    echo [ERROR] No WIM file specified.
    pause
    exit /b 1
)

:: Self-elevate using env vars to avoid quote-escaping issues on paths with spaces
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    set "ELEV_TARGET=%~1"
    powershell -NoProfile -Command "Start-Process -FilePath $env:ELEV_SCRIPT -ArgumentList ('\"' + $env:ELEV_TARGET + '\"') -Verb RunAs"
    exit /b
)

title Split WIM Image

set "input=%~1"
set "folder=%~dp1"
set "basename=%~n1"

if not exist "%input%" (
    echo [ERROR] File not found: "%input%"
    pause
    exit /b 1
)

echo [INFO] Target WIM : "%input%"
echo.
set "chunkSize="
set /p "chunkSize=Enter max split chunk size in MB [Press Enter for 3800 MB FAT32 default]: "
if not defined chunkSize set "chunkSize=3800"

:: Validate numeric input
echo(%chunkSize%| findstr /r "^[1-9][0-9]*$" >nul
if %errorlevel% neq 0 (
    echo [ERROR] Invalid size "%chunkSize%". Enter a positive number in MB.
    pause
    exit /b 1
)

set "destSwm=%folder%%basename%.swm"

echo.
echo [INFO] Splitting into %chunkSize% MB chunks...
echo [INFO] Destination: "%destSwm%"
echo.

dism /Split-Image /ImageFile:"%input%" /SWMFile:"%destSwm%" /FileSize:%chunkSize% /CheckIntegrity
if %errorlevel% neq 0 (
    echo.
    echo [ERROR] DISM failed with exit code %errorlevel%.
    pause
    exit /b %errorlevel%
)

echo.
echo [SUCCESS] Split complete! Created files:
for %%F in ("%folder%%basename%*.swm") do echo    [+] %%~nxF
echo.
pause
endlocal
exit /b 0