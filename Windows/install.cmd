@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
if exist "src\App.cs" (
    call build.cmd
    if errorlevel 1 goto failed
    set "SOURCE=%CD%\bin\FrameSnap.exe"
) else (
    set "SOURCE=%CD%\FrameSnap.exe"
)
if not exist "%SOURCE%" goto failed
set "TARGET=%LOCALAPPDATA%\Programs\FrameSnap"
if not exist "%TARGET%" mkdir "%TARGET%"
if not exist "%TARGET%" goto failed
if /i "%SOURCE%"=="%TARGET%\FrameSnap.exe" goto failed
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $dest=Join-Path $env:TARGET 'FrameSnap.exe'; $old=$null; if(Test-Path -LiteralPath $dest){ $old=[Diagnostics.FileVersionInfo]::GetVersionInfo($dest); if($old.ProductName -ne 'FrameSnap' -or [version]$old.FileVersion -gt [version]([Diagnostics.FileVersionInfo]::GetVersionInfo($env:SOURCE).FileVersion)){throw 'Unexpected target or newer version. No files replaced.'} }; if(Get-Process FrameSnap -ErrorAction SilentlyContinue){throw 'Exit FrameSnap from the tray and retry.'}; $stage=Join-Path $env:TARGET ([guid]::NewGuid().ToString()+'.tmp'); try { [IO.File]::Copy($env:SOURCE,$stage); if($old){[IO.File]::Replace($stage,$dest,($dest+'.'+[guid]::NewGuid().ToString()+'.bak'))} else {[IO.File]::Move($stage,$dest)} } finally {if(Test-Path -LiteralPath $stage){[IO.File]::Delete($stage)}}; if($env:FRAMESNAP_TEST_INSTALL -ne '1'){ $menu=[Environment]::GetFolderPath('Programs'); $link=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $menu 'FrameSnap.lnk')); $link.TargetPath=$dest; $link.WorkingDirectory=$env:TARGET; $link.Save() }; Write-Host 'Installed:' $dest"
if errorlevel 1 goto failed
if not "%FRAMESNAP_TEST_INSTALL%"=="1" start "" "%TARGET%\FrameSnap.exe"
exit /b 0
:failed
echo FrameSnap setup failed. Close any running copy and check the messages above.
if not "%FRAMESNAP_TEST_INSTALL%"=="1" pause
exit /b 1
