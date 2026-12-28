@echo off
setlocal EnableExtensions DisableDelayedExpansion
cd /d "%~dp0.." || exit /b 1
if not exist ".git" goto failed
git status --porcelain >nul || goto failed
for /f "delims=" %%s in ('git status --porcelain') do goto failed
for /f "delims=" %%s in ('git branch --show-current') do set "BRANCH_NAME=%%s"
if not "%BRANCH_NAME%"=="main" goto failed
git fetch origin main || goto failed
git merge --ff-only FETCH_HEAD || goto failed
for /f %%s in ('git rev-parse HEAD') do set "HEAD_SHA=%%s"
for /f %%s in ('git rev-parse FETCH_HEAD') do set "REMOTE_SHA=%%s"
if not "%HEAD_SHA%"=="%REMOTE_SHA%" goto failed
call Windows\install.cmd
exit /b %errorlevel%
:failed
echo Update stopped. Use a clean main branch with GitHub access. No uncommitted changes were discarded.
pause
exit /b 1
