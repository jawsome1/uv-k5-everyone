@echo off
title UV-K5 / UV-K6 installer
if not exist "%~dp0files\install.ps1" (
  echo.
  echo  Please unzip the folder first: right-click the zip file, choose "Extract All",
  echo  then open the new folder and double-click INSTALL again.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\install.ps1"
echo.
pause
