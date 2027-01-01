@echo off
cd /d "%~dp0"
echo Zone Engines 0.4 - Launch Pacific Drive within 6 minutes. Close this window to stop audio.
powershell.exe -NoProfile -Command "Add-Type -Path '.\ZoneSound.cs'; [ZoneSound]::Run((Get-Location).Path, $false)"
if errorlevel 1 pause
