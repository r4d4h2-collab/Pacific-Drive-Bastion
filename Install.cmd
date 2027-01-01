@echo off
setlocal
set "BASTION_PACKAGE=%~dp0"
set "BASTION_ROOT=%~1"
if not defined BASTION_ROOT if exist "%~dp0..\PenDriverPro\Content\Paks" set "BASTION_ROOT=%~dp0.."
if not defined BASTION_ROOT set /p "BASTION_ROOT=Pacific Drive game folder (paste its path here): "
if not defined BASTION_ROOT exit /b 1
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$ErrorActionPreference='Stop'; try { Add-Type -Path (Join-Path $env:BASTION_PACKAGE 'Setup.cs'); [BastionSetup]::Run($env:BASTION_PACKAGE,$env:BASTION_ROOT.Trim().Trim([char]34),'install') } catch { Write-Host $_.Exception.GetBaseException().Message -ForegroundColor Red; exit 1 }"
set "BASTION_CODE=%errorlevel%"
if not defined BASTION_BATCH pause
exit /b %BASTION_CODE%
