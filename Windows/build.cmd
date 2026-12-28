@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
set "CSC=%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
  echo Microsoft .NET Framework 4.8 compiler not found.
  exit /b 1
)
if not exist "bin" mkdir "bin" || exit /b 1
"%CSC%" /nologo /noconfig /langversion:5 /codepage:65001 /target:winexe /platform:anycpu /optimize+ /reference:System.dll,System.Core.dll,System.Drawing.dll,System.Windows.Forms.dll,System.IO.Compression.dll /win32icon:FrameSnap.ico /win32manifest:FrameSnap.manifest /out:bin\FrameSnap.exe src\*.cs
if errorlevel 1 exit /b 1
set "TEST=%TEMP%\FrameSnapTest-%RANDOM%-%RANDOM%"
mkdir "%TEST%" || exit /b 1
start "" /wait "%CD%\bin\FrameSnap.exe" --self-test "%TEST%"
if not exist "%TEST%\passed.txt" (
  if exist "%TEST%\failure.txt" type "%TEST%\failure.txt"
  echo Tests failed.
  exit /b 1
)
type "%TEST%\passed.txt"
echo.
del "%TEST%\passed.txt"
rmdir "%TEST%"
exit /b 0
