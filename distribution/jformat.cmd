@echo off
setlocal DisableDelayedExpansion
set "ERRORLEVEL="
"%~dp0pascal-format.exe" -clarify -inplace -y "-config=%~dp0pascal-format.cfg" %*
exit /b %errorlevel%
