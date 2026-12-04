@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-all.ps1" %*
