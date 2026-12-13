# Comandos del proyecto Northwind distribuido

> **Dónde se ejecuta cada cosa**
> - 🛡️ **Terminal (Administrador)**: clic derecho en Inicio → *Terminal (Administrador)*. Necesaria para todo lo que dice `VM` (Hyper-V).
> - 💻 **Terminal normal**: para `ssh`, `scp` y las pruebas de la API.
> - En cada sesión nueva de la Terminal (Administrador), ejecuta primero:
>
> ```powershell
> Set-ExecutionPolicy -Scope Process Bypass -Force
> ```

| VM | IP | Servicio que corre | Nombre del servicio |
|---|---|---|---|
| VM1-Redis | 192.168.100.11 | Redis (caché) | `redis-server` |
| VM2-App | 192.168.100.10 | Microservicio Python | `northwind-api` |
| VM3-BD | 192.168.100.12 | PostgreSQL | `postgresql` |

Página web: **http://192.168.100.10:8000** · Estado: **http://192.168.100.10:8000/estado** · Swagger: **http://192.168.100.10:8000/docs**

---

## 1. Encender y apagar 🛡️

Encender las 3 VMs, en orden BD → Redis → App:

```powershell
C:\proyecto-northwind\hyperv\encender-apagar.ps1 encender
```

Apagar las 3 VMs:

```powershell
C:\proyecto-northwind\hyperv\encender-apagar.ps1 apagar
```

Ver en qué estado están:

```powershell
Get-VM VM1-Redis, VM2-App, VM3-BD | Format-Table Name, State, Uptime, @{n='RAM MB';e={$_.MemoryAssigned/1MB}}
```

Encender **una sola** VM:

```powershell
Start-VM -Name VM1-Redis
```

```powershell
Start-VM -Name VM2-App
```

```powershell
Start-VM -Name VM3-BD
```

Apagar **una sola** VM de forma ordenada, como apagar el PC desde el menú:

```powershell
Stop-VM -Name VM1-Redis -Force
```

```powershell
Stop-VM -Name VM2-App -Force
```

```powershell
Stop-VM -Name VM3-BD -Force
```

> Después de encender una VM, espera **20-30 segundos**. Los servicios arrancan solos.

---

## 2. Comprobar que todo funciona 💻

Estado de Redis y PostgreSQL vistos desde el microservicio:

```powershell
Invoke-RestMethod http://192.168.100.10:8000/estado
```

Resultado esperado: `redis: ok` y `postgresql: ok`.

¿Responde cada máquina? Comprueba la red, el SSH y el puerto de cada servicio:

```powershell
foreach ($v in @(@{n='VM2-App';ip='192.168.100.10';p=8000},@{n='VM1-Redis';ip='192.168.100.11';p=6379},@{n='VM3-BD';ip='192.168.100.12';p=5432})) { "{0,-10} ping={1,-5} ssh={2,-5} servicio={3}" -f $v.n, (Test-Connection $v.ip -Count 1 -Quiet), (Test-NetConnection $v.ip -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue), (Test-NetConnection $v.ip -Port $v.p -InformationLevel Quiet -WarningAction SilentlyContinue) }
```

---

## 3. Probar la caché 💻

Vaciar la caché:

```powershell
Invoke-RestMethod -Method Delete http://192.168.100.10:8000/cache
```

Pedir proveedores 2 veces. La 1ª sale de `postgresql` y la 2ª de `redis`:

```powershell
1..2 | ForEach-Object { Invoke-RestMethod http://192.168.100.10:8000/proveedores | Select-Object origen, tiempo_ms, total }
```

Probar una consulta mostrando el error si algo está caído. Cambia la URL según lo que quieras probar:

```powershell
try { Invoke-RestMethod http://192.168.100.10:8000/proveedores | Select-Object origen, tiempo_ms, total } catch { "ERROR: " + $_.ErrorDetails.Message }
```

Otras consultas:

```powershell
Invoke-RestMethod http://192.168.100.10:8000/proveedores/1/productos | Select-Object origen, tiempo_ms, total
```

```powershell
Invoke-RestMethod http://192.168.100.10:8000/productos/1/compras | Select-Object origen, tiempo_ms, total
```

```powershell
Invoke-RestMethod http://192.168.100.10:8000/reportes/compras-por-proveedor | Select-Object origen, tiempo_ms, total
```

---

## 4. Pruebas de fallos

Hay **dos formas** de provocar un fallo:

- **Forma A: apagar la VM completa** 🛡️. Es lo más visual: la máquina "desaparece" de la red.
- **Forma B: detener solo el servicio** 💻. La VM sigue encendida, pero el programa se cae. Cada comando pide la contraseña 2 veces: una para entrar por SSH y otra para `sudo`.

### 4.1 Se cae Redis (VM1)

| Forma | Hacer caer | Volver a levantar |
|---|---|---|
| A 🛡️ | `Stop-VM -Name VM1-Redis -TurnOff -Force` | `Start-VM -Name VM1-Redis` |
| B 💻 | `ssh -t alumno@192.168.100.11 "sudo systemctl stop redis-server"` | `ssh -t alumno@192.168.100.11 "sudo systemctl start redis-server"` |

**Qué debe pasar:** la página **sigue funcionando**, pero siempre responde `postgresql (redis no disponible)`. El sistema sigue en pie sin la caché.

### 4.2 Se cae la Base de Datos (VM3)

Antes de tirarla, pide los proveedores 2 veces para que queden guardados en Redis (sección 3).

| Forma | Hacer caer | Volver a levantar |
|---|---|---|
| A 🛡️ | `Stop-VM -Name VM3-BD -TurnOff -Force` | `Start-VM -Name VM3-BD` |
| B 💻 | `ssh -t alumno@192.168.100.12 "sudo systemctl stop postgresql"` | `ssh -t alumno@192.168.100.12 "sudo systemctl start postgresql"` |

**Qué debe pasar:**
- Proveedores, que ya estaba en caché, **sigue respondiendo desde `redis`** durante 60 segundos.
- Una consulta nueva, por ejemplo `/proveedores/5/productos`, falla con: *"La Base de Datos (VM3) no responde y este dato no estaba en Redis."*
- Cuando la BD vuelve, todo se recupera solo.

### 4.3 Se cae el microservicio (VM2)

| Forma | Hacer caer | Volver a levantar |
|---|---|---|
| A 🛡️ | `Stop-VM -Name VM2-App -TurnOff -Force` | `Start-VM -Name VM2-App` |
| B 💻 | `ssh -t alumno@192.168.100.10 "sudo systemctl stop northwind-api"` | `ssh -t alumno@192.168.100.10 "sudo systemctl start northwind-api"` |

**Qué debe pasar:** la página **no carga**, porque la VM2 es la puerta de entrada. Pero Redis y PostgreSQL **siguen vivos**. Compruébalo con:

```powershell
Test-NetConnection 192.168.100.11 -Port 6379 -InformationLevel Quiet; Test-NetConnection 192.168.100.12 -Port 5432 -InformationLevel Quiet
```

Los dos deben responder `True`.

> `-TurnOff` equivale a **desenchufar** la máquina, como un corte de luz. Sin `-TurnOff`, la VM se apaga de forma ordenada.

### 4.4 Resumen de resultados esperados

| Lo que se cae | ¿Funciona la página? | Origen de los datos |
|---|---|---|
| Nada | ✅ Sí | `postgresql` la 1ª vez, `redis` las siguientes |
| VM1 Redis | ✅ Sí (más lento) | Siempre `postgresql (redis no disponible)` |
| VM3 BD | ⚠️ Solo lo que ya estaba en caché (60 s) | `redis`, o error en datos nuevos |
| VM2 App | ❌ No | Redis y BD siguen vivos |

---

## 5. Ver qué pasa por dentro 💻

Estado de un servicio, por ejemplo el de la App:

```powershell
ssh -t alumno@192.168.100.10 "sudo systemctl status northwind-api --no-pager"
```

Logs del microservicio en vivo (Ctrl + C para salir). Se ve cada petición que llega:

```powershell
ssh -t alumno@192.168.100.10 "sudo journalctl -u northwind-api -f"
```

Claves guardadas en Redis (reemplaza `TU_CLAVE_REDIS` por el valor de `REDIS_PASS` en tu `config.env`):

```powershell
ssh alumno@192.168.100.11 "redis-cli -a TU_CLAVE_REDIS --no-auth-warning keys '*'"
```

Segundos que le quedan a la clave `proveedores` antes de vencer:

```powershell
ssh alumno@192.168.100.11 "redis-cli -a TU_CLAVE_REDIS --no-auth-warning ttl proveedores"
```

Contar filas directamente en PostgreSQL:

```powershell
ssh -t alumno@192.168.100.12 "sudo -u postgres psql -d northwind -c 'SELECT count(*) FROM suppliers;'"
```

---

## 6. Entrar a una VM 💻

```powershell
ssh alumno@192.168.100.10
```

```powershell
ssh alumno@192.168.100.11
```

```powershell
ssh alumno@192.168.100.12
```

Para salir de la VM y volver a Windows: `exit`

---

## 7. Subir cambios del código a la VM2 💻

```powershell
scp -r C:\proyecto-northwind\vm-app alumno@192.168.100.10:~/proyecto-northwind/
```

```powershell
ssh -t alumno@192.168.100.10 "sudo bash ~/proyecto-northwind/vm-app/instalar.sh"
```
