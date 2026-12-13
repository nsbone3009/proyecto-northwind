#Requires -RunAsAdministrator
# Paso 1: habilita Hyper-V en Windows 11 Pro. Ejecutar en PowerShell como Administrador.

$estado = (Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All).State
if ($estado -eq 'Enabled') {
    Write-Host "Hyper-V ya está habilitado. Puedes pasar al script 02." -ForegroundColor Green
    return
}

Write-Host "Habilitando Hyper-V (tarda 1-3 minutos)..." -ForegroundColor Cyan
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All -NoRestart | Out-Null

Write-Host ""
Write-Host "Listo. REINICIA el computador para terminar la instalación." -ForegroundColor Yellow
Write-Host "Después del reinicio ejecuta: .\02-crear-entorno.ps1"
