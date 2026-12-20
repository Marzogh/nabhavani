@echo off
cd /d "%~dp0"
call run-nabhavani.cmd %*
exit /b %ERRORLEVEL%
