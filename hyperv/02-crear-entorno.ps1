#Requires -RunAsAdministrator
# Paso 2: crea la red interna con salida a internet (NAT) y las 3 máquinas virtuales.
# Ejecutar en PowerShell como Administrador DESPUÉS de reiniciar.

$ErrorActionPreference = 'Stop'

$Base    = 'C:\HyperV'
$Iso     = "$Base\ISO\debian-netinst.iso"
$Switch  = 'LabNorthwind'
$Nat     = 'LabNorthwindNAT'
$IpHost  = '192.168.100.1'
$RedCidr = '192.168.100.0/24'

# Configuración liviana pensada para un equipo de 16 GB RAM / 4 núcleos.
# Memoria dinámica: la VM arranca con 1 GB (lo necesita el instalador) y luego
# Hyper-V le quita lo que no usa, hasta el mínimo.
$vms = @(
    @{ Nombre = 'VM1-Redis'; Cpu = 1; Max = 1GB   }
    @{ Nombre = 'VM2-App';   Cpu = 1; Max = 1GB   }
    @{ Nombre = 'VM3-BD';    Cpu = 2; Max = 1.5GB }
)

if (-not (Test-Path $Iso)) {
    throw "No encuentro $Iso. Descarga la ISO 'netinst' de Debian (amd64), créala en esa carpeta y renómbrala a debian-netinst.iso."
}
New-Item -ItemType Directory -Force "$Base\VMs", "$Base\Discos" | Out-Null

# --- 1. Switch interno + IP del host + NAT ---------------------------------
if (-not (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue)) {
    Write-Host "Creando switch interno $Switch..." -ForegroundColor Cyan
    New-VMSwitch -Name $Switch -SwitchType Internal | Out-Null
}

$adaptador = Get-NetAdapter | Where-Object { $_.Name -eq "vEthernet ($Switch)" }
if (-not (Get-NetIPAddress -InterfaceIndex $adaptador.ifIndex -IPAddress $IpHost -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceIndex $adaptador.ifIndex -IPAddress $IpHost -PrefixLength 24 | Out-Null
}

if (-not (Get-NetNat -Name $Nat -ErrorAction SilentlyContinue)) {
    try {
        New-NetNat -Name $Nat -InternalIPInterfaceAddressPrefix $RedCidr | Out-Null
    } catch {
        Write-Warning "No se pudo crear el NAT (a veces Docker u otro programa ya tiene uno). Las VMs no tendrán internet."
        Write-Warning "Revisa con: Get-NetNat   (y si sobra alguno: Remove-NetNat -Name <nombre>)"
        throw
    }
}

# --- 2. Máquinas virtuales --------------------------------------------------
foreach ($v in $vms) {
    $n = $v.Nombre
    if (Get-VM -Name $n -ErrorAction SilentlyContinue) {
        Write-Host "$n ya existe, la salto." -ForegroundColor DarkYellow
        continue
    }
    Write-Host "Creando $n..." -ForegroundColor Cyan

    New-VM -Name $n -Generation 2 -MemoryStartupBytes 1GB -Path "$Base\VMs" `
           -NewVHDPath "$Base\Discos\$n.vhdx" -NewVHDSizeBytes 12GB -SwitchName $Switch | Out-Null

    Set-VMMemory    -VMName $n -DynamicMemoryEnabled $true -MinimumBytes 256MB -StartupBytes 1GB -MaximumBytes $v.Max
    Set-VMProcessor -VMName $n -Count $v.Cpu
    Set-VM          -Name $n -AutomaticCheckpointsEnabled $false -AutomaticStartAction Nothing -AutomaticStopAction ShutDown

    Add-VMDvdDrive  -VMName $n -Path $Iso
    # Plantilla de arranque seguro que acepta Linux (con la de Windows, Debian no arranca)
    Set-VMFirmware  -VMName $n -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority `
                    -FirstBootDevice (Get-VMDvdDrive -VMName $n)
}

Write-Host ""
Write-Host "Entorno creado:" -ForegroundColor Green
Get-VM | Where-Object Name -like 'VM?-*' | Format-Table Name, State, ProcessorCount, @{n='RAM max';e={"{0:N1} GB" -f ($_.MemoryMaximum/1GB)}}
Write-Host "Ahora abre el 'Administrador de Hyper-V', conéctate a cada VM e instala Debian (ver README)."
