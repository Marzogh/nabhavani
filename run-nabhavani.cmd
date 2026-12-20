@echo off
cd /d "%~dp0"
python tools\test_mpv.py %*
set "RESULT=%ERRORLEVEL%"
echo.
pause
exit /b %RESULT%
