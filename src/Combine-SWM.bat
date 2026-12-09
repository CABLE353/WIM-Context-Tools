@echo off
setlocal enabledelayedexpansion

if "%~1"=="" (
    echo [ERROR] No SWM file specified.
    pause
    exit /b 1
)

:: Self-elevate BEFORE acquiring the lock so the launcher never blocks its own elevated child
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    set "ELEV_TARGET=%~1"
    powershell -NoProfile -Command "$q=[char]34; Start-Process cmd.exe -Verb RunAs -ArgumentList ('/c ' + $q + $q + $env:ELEV_SCRIPT + $q + ' ' + $q + $env:ELEV_TARGET + $q + $q)"
    exit /b
)

:: Atomic directory lock inside the elevated session
set "LOCKDIR=%TEMP%\WIMContextTools_Combine.lock"
mkdir "%LOCKDIR%" 2>nul
if %errorlevel% neq 0 exit /b

title Combine SWM to WIM

set "input=%~1"
set "folder=%~dp1"
set "filename=%~n1"
set "basename=%filename%"

:: Keep suffix if it ends with digit+letter (e.g., install2a), otherwise strip trailing digits
echo(%filename%| findstr /r "[0-9][A-Za-z]$" >nul
if %errorlevel% equ 0 goto doneStrip

:stripDigits
if not defined basename goto doneStrip
set "lastChar=!basename:~-1!"
echo(!lastChar!| findstr /r "[0-9]" >nul
if !errorlevel! neq 0 goto doneStrip
set "basename=!basename:~0,-1!"
goto stripDigits

:doneStrip
if not defined basename set "basename=%filename%"

set "basefile=%folder%%basename%.swm"
set "outputfile=%folder%%basename%.wim"

if not exist "%basefile%" (
    echo [ERROR] Could not find base SWM: "%basefile%"
    goto cleanup_error
)

:: Read exact usTotalParts (UInt16 at offset 42) from the base SWM binary header
set "expectedParts=0"
for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "$fs=[IO.File]::OpenRead($env:basefile); $b=New-Object byte[] 44; [void]$fs.Read($b,0,44); $fs.Close(); [BitConverter]::ToUInt16($b,42)"`) do set "expectedParts=%%P"

echo [INFO] Base SWM       : "%basefile%"
if %expectedParts% gtr 0 echo [INFO] Header Parts   : %expectedParts% expected
echo [INFO] Verified parts :
echo    [+] %basename%.swm

:: Walk exact sequential part numbers (2..expectedParts) so ghost/stray SWMs are ignored
set /a missingParts=0
set /a maxCheck=%expectedParts%
if %maxCheck% leq 1 set /a maxCheck=1

for /l %%N in (2,1,%maxCheck%) do (
    if exist "%folder%%basename%%%N.swm" (
        echo    [+] %basename%%%N.swm
    ) else (
        echo    [!] MISSING: %basename%%%N.swm
        set /a missingParts+=1
    )
)

:: Warn if leftover higher-numbered ghost SWM files exist in the folder
set /a nextGhost=%maxCheck%+1
if exist "%folder%%basename%!nextGhost!.swm" (
    echo.
    echo [WARN] Extra leftover part^(s^) detected starting at %basename%!nextGhost!.swm ^(ignored^).
)

if %missingParts% gtr 0 (
    echo.
    echo [ERROR] %missingParts% required SWM part^(s^) are missing. Cannot combine.
    goto cleanup_error
)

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
    dism /Export-Image /SourceImageFile:"%basefile%" /SWMFile:"%folder%%basename%*.swm" /SourceIndex:%%I /DestinationImageFile:"%outputfile%" /Compress:max /CheckIntegrity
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

:: Remove verified SWM parts once the rebuilt WIM is confirmed on disk
if exist "%outputfile%" (
    echo [INFO] Cleaning up combined SWM parts...
    del /f /q "%basefile%" >nul 2>&1
    for /l %%N in (2,1,%maxCheck%) do (
        if exist "%folder%%basename%%%N.swm" del /f /q "%folder%%basename%%%N.swm" >nul 2>&1
    )
)

echo [SUCCESS] Combined !exportedCount! image index^(es^) into: "%outputfile%"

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