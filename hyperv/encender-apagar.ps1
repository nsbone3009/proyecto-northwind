#Requires -RunAsAdministrator
# Uso:  .\encender-apagar.ps1 encender     (o)     .\encender-apagar.ps1 apagar
# El orden importa: primero BD y Redis, al final la App.
param([ValidateSet('encender', 'apagar')][string]$accion = 'encender')

$orden = 'VM3-BD', 'VM1-Redis', 'VM2-App'
if ($accion -eq 'encender') {
    foreach ($n in $orden) { Start-VM -Name $n; Write-Host "Encendida $n" }
    Write-Host "Espera ~30 s y abre http://192.168.100.10:8000" -ForegroundColor Green
} else {
    [array]::Reverse($orden)
    foreach ($n in $orden) { Stop-VM -Name $n; Write-Host "Apagada $n" }
}
