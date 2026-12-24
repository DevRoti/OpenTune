@echo off
rem Double-click to start OpenTune (asks for admin).
start "" powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0OpenTune.ps1"
