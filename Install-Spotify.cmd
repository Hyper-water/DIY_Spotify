@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "%~dp0Install-Spotify.ps1" %*
set "result=%errorlevel%"
if not "%result%"=="0" echo Installation did not finish. See the message above.
pause
exit /b %result%
