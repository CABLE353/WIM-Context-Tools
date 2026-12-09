@echo off
setlocal enabledelayedexpansion

if "%~1"=="" (
    echo [ERROR] No WIM file specified.
    pause
    exit /b 1
)

:: Self-elevate with double outer quotes so cmd.exe /c preserves spaces in Program Files and target path
net session >nul 2>&1
if %errorlevel% neq 0 (
    set "ELEV_SCRIPT=%~f0"
    set "ELEV_TARGET=%~1"
    powershell -NoProfile -Command "$q=[char]34; Start-Process cmd.exe -Verb RunAs -ArgumentList ('/c ' + $q + $q + $env:ELEV_SCRIPT + $q + ' ' + $q + $env:ELEV_TARGET + $q + $q)"
    exit /b
)

title Split WIM Image

set "input=%~1"
set "srcFolder=%~dp1"
set "basename=%~n1"
set "tempWim="

if not exist "%input%" (
    echo [ERROR] File not found: "%input%"
    pause
    exit /b 1
)

:: Inspect actual file size on disk (in MB) and binary WIM header (dwVersion & dwFlags)
set "fileSizeMB=0"
set "wimType=STANDARD"
set "headerHex="
for /f "tokens=1,2,3" %%A in ('powershell -NoProfile -Command "$fi=Get-Item -LiteralPath $env:input; $mb=[math]::Floor($fi.Length/1MB); $fs=[IO.File]::OpenRead($fi.FullName); $b=New-Object byte[] 20; [void]$fs.Read($b,0,20); $fs.Close(); $ver=[BitConverter]::ToUInt32($b,12); $flg=[BitConverter]::ToUInt32($b,16); $t='STANDARD'; if($flg -band 0x00000008){$t='SPANNED'} elseif(($flg -band 0x00080000) -or ($ver -eq 0x00000E00)){$t='LZMS'}; Write-Output ($mb.ToString()+' '+$t+' '+('0x{0:X8}/0x{1:X8}' -f $ver,$flg))"') do (
    set "fileSizeMB=%%A"
    set "wimType=%%B"
    set "headerHex=%%C"
)

echo [INFO] Target WIM   : "%input%"
echo [INFO] Size on Disk : %fileSizeMB% MB
echo [INFO] WIM Format   : %wimType% ^(%headerHex%^)

if /i "%wimType%"=="SPANNED" (
    echo [ERROR] "%input%" is already a split/spanned SWM image.
    pause
    exit /b 1
)

:: Check if source folder is writable or inside OneDrive
set "outFolder=%srcFolder%"
set "srcWritable=1"
set "needCustomOut=0"
set "probe=%srcFolder%.wim_write_test_%RANDOM%.tmp"
type nul > "%probe%" 2>nul
if exist "%probe%" (
    del /f /q "%probe%" >nul 2>&1
) else (
    echo [WARN] Source folder is read-only ^(e.g., mounted ISO^).
    set "srcWritable=0"
    set "needCustomOut=1"
)

echo(%srcFolder%| findstr /i "OneDrive" >nul
if %errorlevel% equ 0 (
    echo [WARN] Target is inside a OneDrive folder ^(cloud reparse attributes can cause DISM Error 87^).
    set "needCustomOut=1"
)

if "%needCustomOut%"=="1" (
    set "outFolder=C:\WIM_Split\%basename%\"
    echo [INFO] Defaulting output folder to: "!outFolder!"
    set "customOut="
    set /p "customOut=Press Enter to accept or paste a custom destination folder: "
    if defined customOut (
        set "outFolder=!customOut!"
        if not "!outFolder:~-1!"=="\" set "outFolder=!outFolder!\"
    )
    if not exist "!outFolder!" mkdir "!outFolder!"
)

:promptSize
echo.
if %fileSizeMB% gtr 0 if %fileSizeMB% leq 3800 goto promptUnderLimit

set "chunkSize="
set /p "chunkSize=Enter max split chunk size in MB [Press Enter for 3800 MB FAT32 default]: "
if not defined chunkSize set "chunkSize=3800"
goto validateSize

:promptUnderLimit
echo [INFO] File is %fileSizeMB% MB ^(already fits under the 3800 MB FAT32 limit^).
set "chunkSize="
set /p "chunkSize=Enter a smaller split size in MB, or press Enter to skip splitting: "
if not defined chunkSize (
    echo.
    echo [OK] No split required—file is already under 3800 MB.
    pause
    endlocal
    exit /b 0
)

:validateSize
echo(%chunkSize%| findstr /r "^[1-9][0-9]*$" >nul
if %errorlevel% neq 0 (
    echo [ERROR] Invalid size "%chunkSize%". Enter a positive number in MB.
    goto promptSize
)

if %fileSizeMB% gtr 0 if %chunkSize% geq %fileSizeMB% (
    echo [WARN] %chunkSize% MB is larger than or equal to the %fileSizeMB% MB file size. Choose a smaller size.
    goto promptSize
)

set "destSwm=%outFolder%%basename%.swm"

:: Check for any existing .swm parts without using parenthesized blocks
set "hasExisting="
for %%F in ("%outFolder%%basename%*.swm") do set "hasExisting=1"
if not defined hasExisting goto checkLzms

echo.
set "overwrite="
set /p "overwrite=[WARN] Existing %basename%*.swm parts found in "%outFolder%". Overwrite? [Y/N]: "
if /i not "%overwrite%"=="Y" (
    endlocal
    exit /b 0
)
del /f /q "%outFolder%%basename%*.swm" >nul 2>&1

:checkLzms
set "splitTarget=%input%"
if /i not "%wimType%"=="LZMS" goto runSplit

echo.
echo [WARN] Image uses solid LZMS ^(ESD^) compression, which DISM cannot split directly.
echo [INFO] Re-exporting all indexes to a temporary LZX WIM first...
echo.
set "tempWim=%TEMP%\WIMContextTools_lzx_%RANDOM%.wim"
if exist "%tempWim%" del /f /q "%tempWim%" >nul 2>&1

set /a exportedCount=0
for /f "tokens=3" %%I in ('dism /English /Get-WimInfo /WimFile:"%input%" ^| findstr /b /c:"Index : "') do (
    echo [INFO] Converting Index %%I to LZX...
    dism /Export-Image /SourceImageFile:"%input%" /SourceIndex:%%I /DestinationImageFile:"!tempWim!" /Compress:max /CheckIntegrity
    if !errorlevel! neq 0 (
        echo.
        echo [ERROR] DISM failed while re-exporting Index %%I ^(Exit code: !errorlevel!^).
        goto cleanup_error
    )
    set /a exportedCount+=1
    echo.
)

if %exportedCount% equ 0 (
    echo [ERROR] No image indexes found in "%input%".
    goto cleanup_error
)

set "splitTarget=%tempWim%"

:runSplit
echo.
echo [INFO] Splitting into %chunkSize% MB chunks...
echo [INFO] Destination: "%destSwm%"
echo.

:: Run DISM /Split-Image with a live DISM-style progress bar ([double] avoids Int32 overflow >2GB)
set "MON_SRC=%splitTarget%"
set "MON_DST=%destSwm%"
set "MON_DIR=%outFolder%"
set "MON_PAT=%basename%*.swm"
set "MON_MB=%chunkSize%"

powershell -NoProfile -Command "$src=$env:MON_SRC; $dst=$env:MON_DST; $dir=$env:MON_DIR; $pat=$env:MON_PAT; $mb=$env:MON_MB; $tot=[double](Get-Item -LiteralPath $src).Length; $q=[char]34; $pctChar=[char]37; $p=Start-Process dism.exe -ArgumentList ('/Split-Image /ImageFile:'+$q+$src+$q+' /SWMFile:'+$q+$dst+$q+' /FileSize:'+$mb) -NoNewWindow -RedirectStandardOutput 'NUL' -PassThru; Write-Host 'Splitting image'; function Show-Bar($pct){ $w=52; $f=[math]::Floor($w*$pct/100); $lbl=(('{0:F1}'+$pctChar) -f $pct); $c=[math]::Floor(($w-$lbl.Length)/2); $arr=('='*$f + ' '*($w-$f)).ToCharArray(); for($i=0;$i -lt $lbl.Length;$i++){$arr[$c+$i]=$lbl[$i]}; Write-Host ([char]13+'['+(-join $arr)+']') -NoNewline }; while(-not $p.HasExited){ $cur=0.0; Get-ChildItem -LiteralPath $dir -Filter $pat -ErrorAction SilentlyContinue | ForEach-Object {$cur+=[double]$_.Length}; $pct=[math]::Min(99.9, ($cur/[math]::Max(1.0,$tot))*100); Show-Bar $pct; Start-Sleep -Milliseconds 250 }; if($p.ExitCode -eq 0){ Show-Bar 100.0; Write-Host '' } else { Write-Host ''; exit $p.ExitCode }"

if %errorlevel% neq 0 (
    echo.
    echo [ERROR] DISM failed with exit code %errorlevel%.
    goto cleanup_error
)

if defined tempWim if exist "%tempWim%" del /f /q "%tempWim%" >nul 2>&1

:: Remove original WIM after verifying the split output exists on writable storage
if exist "%destSwm%" (
    if "%srcWritable%"=="1" (
        del /f /q "%input%" >nul 2>&1
        if not exist "%input%" (
            echo [INFO] Removed original WIM: "%input%"
        ) else (
            echo [WARN] Could not remove "%input%" ^(file may be in use^).
        )
    ) else (
        echo [INFO] Source media is read-only; kept original WIM: "%input%"
    )
)

echo.
echo [SUCCESS] Split complete! Created files in "%outFolder%":
for %%F in ("%outFolder%%basename%*.swm") do echo    [+] %%~nxF
echo.
pause
endlocal
exit /b 0

:cleanup_error
if defined tempWim if exist "%tempWim%" del /f /q "%tempWim%" >nul 2>&1
pause
endlocal
exit /b 1