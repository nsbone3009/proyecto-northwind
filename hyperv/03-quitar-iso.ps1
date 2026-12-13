#Requires -RunAsAdministrator
# Paso 3 (después de instalar Debian en las 3 VMs): saca la ISO y deja el disco
# como primer dispositivo de arranque, para que no vuelva a abrir el instalador.

foreach ($n in 'VM1-Redis', 'VM2-App', 'VM3-BD') {
    $vm = Get-VM -Name $n -ErrorAction SilentlyContinue
    if (-not $vm) { continue }
    Get-VMDvdDrive -VMName $n | Set-VMDvdDrive -Path $null
    Set-VMFirmware -VMName $n -FirstBootDevice (Get-VMHardDiskDrive -VMName $n)
    Write-Host "$n -> arranca desde el disco" -ForegroundColor Green
}
