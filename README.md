# Proyecto Northwind distribuido en Hyper-V (Python + Redis + PostgreSQL)

Consultas (SELECT) a **proveedores, productos y compras** de Northwind, servidas por un
microservicio en Python que consulta primero **Redis** y, si no encuentra el dato, va a **PostgreSQL**.
Todo corre en máquinas virtuales Hyper-V dentro de un solo PC, sin nada en la nube.

**Tecnologías:** Hyper-V · Debian 13 · PostgreSQL · Redis · Python (FastAPI, psycopg, redis-py) · PowerShell · Bash · systemd

### Documentación

| Documento | Contenido |
|---|---|
| [Explicación del proyecto (PDF)](docs/Explicacion-Proyecto-Northwind.pdf) | Arquitectura, red, contenido de cada VM, código y pruebas |
| [Paso a paso con diagramas (PDF)](docs/Paso-a-paso-con-diagramas.pdf) | Cada paso de la instalación con su diagrama |
| [Guía de defensa (PDF)](docs/Guia-de-defensa.pdf) | Comunicación, fallos, solución de problemas y preguntas frecuentes |
| [Comandos y pruebas de fallos](docs/Comandos-Pruebas.md) | Encender/apagar, comprobar y provocar fallos |

### Resultados

| Consulta de proveedores | Origen | Tiempo |
|---|---|---|
| 1ª vez (caché vacía) | PostgreSQL | 7,43 ms |
| 2ª vez | Redis | 0,98 ms |

## 1. Arquitectura

```
                     PC anfitrión (Windows 11 Pro)  = VM4 "Desarrollo" (VS Code, navegador)
                     IP en la red virtual: 192.168.100.1
                                   │  1. Petición  http://192.168.100.10:8000
 ┌─────────────────────────────────┼──────────── Switch interno "LabNorthwind" (192.168.100.0/24) ┐
 │                                 ▼                                                               │
 │  ┌───────────────────┐  2. ¿está?   ┌────────────────────────┐  4. si no está  ┌──────────────┐ │
 │  │ VM1-Redis         │◄─────────────│ VM2-App                │────────────────►│ VM3-BD       │ │
 │  │ 192.168.100.11    │─────────────►│ 192.168.100.10         │◄────────────────│ 192.168.100.12│ │
 │  │ Redis :6379       │ 3. sí, toma  │ Python FastAPI :8000   │  6. respuesta   │ PostgreSQL   │ │
 │  └───────────────────┘              └────────────────────────┘                 │ Northwind    │ │
 │            ▲            5. la App guarda el resultado en Redis (60 s)            └──────────────┘ │
 └─────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**¿Por qué así y no 4 VMs?** La "VM4 - Desarrollo" del diagrama es tu propio Windows: ahí editas el
código y pruebas desde el navegador. Una 4ª VM solo gastaría RAM.

**¿Por qué Debian sin escritorio?** Es lo más liviano que sigue siendo fácil de usar: cada VM
ocupa ~150-300 MB de RAM y ~2-3 GB de disco. Con memoria dinámica, las 3 VMs juntas usan
**unos 1-2 GB de RAM**. Se probó en un portátil con Ryzen 5 7520U y 16 GB de RAM.

| VM        | IP              | CPU | RAM (dinámica) | Software                    |
|-----------|-----------------|-----|----------------|-----------------------------|
| VM1-Redis | 192.168.100.11  | 1   | 256 MB – 1 GB  | Redis (caché 64 MB)         |
| VM2-App   | 192.168.100.10  | 1   | 256 MB – 1 GB  | Python 3 + FastAPI          |
| VM3-BD    | 192.168.100.12  | 2   | 256 MB – 1,5 GB| PostgreSQL + Northwind      |

## 2. Contenido de la carpeta

```
proyecto-northwind/
├── config.env.example          Plantilla de IPs y contraseñas (cópiala como config.env)
├── docs/                       Documentación en PDF y hoja de comandos
├── hyperv/                     Se ejecutan en WINDOWS (PowerShell como Administrador)
│   ├── 01-habilitar-hyperv.ps1
│   ├── 02-crear-entorno.ps1    red interna + NAT + las 3 VMs
│   ├── 03-quitar-iso.ps1
│   └── encender-apagar.ps1
├── vm-redis/instalar.sh        Se ejecuta DENTRO de VM1
├── vm-bd/instalar.sh           Se ejecuta DENTRO de VM3
└── vm-app/                     Se ejecuta DENTRO de VM2
    ├── instalar.sh
    ├── northwind-api.service
    └── app/  main.py, requirements.txt, static/index.html
```

## 3. Paso a paso

Tiempo total aproximado: **1 a 1,5 horas** (la mayor parte es esperar instalaciones).

### Paso 1 · Habilitar Hyper-V (Windows) — 5 min + reinicio

1. Descarga o clona este repositorio en `C:\proyecto-northwind`.
   Crea tu archivo de configuración y **cambia las contraseñas** que trae:
   `Copy-Item C:\proyecto-northwind\config.env.example C:\proyecto-northwind\config.env`
   `notepad C:\proyecto-northwind\config.env`
2. Clic derecho en Inicio → **Terminal (Administrador)**.
3. Ejecuta:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
```

```powershell
C:\proyecto-northwind\hyperv\01-habilitar-hyperv.ps1
```

4. **Reinicia** el PC.

> La virtualización debe estar activada en la BIOS/UEFI del equipo (en la mayoría ya viene activa).
> Si tienes VirtualBox instalado, sigue funcionando junto a Hyper-V (solo un poco más lento).

### Paso 2 · Descargar Debian — 5 min

1. Entra a <https://www.debian.org/download> y descarga la imagen **netinst amd64**
   (archivo `debian-13.x.x-amd64-netinst.iso`, unos 700 MB).
2. Crea la carpeta `C:\HyperV\ISO` y guarda el archivo ahí con el nombre **`debian-netinst.iso`**.

### Paso 3 · Crear la red y las 3 VMs (Windows) — 1 min

En la Terminal (Administrador):

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
```

```powershell
C:\proyecto-northwind\hyperv\02-crear-entorno.ps1
```

Esto crea:
- Un **switch interno** `LabNorthwind`: una red privada entre tu PC y las VMs.
- Un **NAT**: las VMs pueden salir a internet (para descargar paquetes), pero nadie de afuera
  puede entrar. Todo queda local.
- Las VMs `VM1-Redis`, `VM2-App` y `VM3-BD`, con la ISO de Debian puesta.

### Paso 4 · Instalar Debian en cada VM — ~15 min por VM

Abre **Administrador de Hyper-V** (búscalo en Inicio). Doble clic en `VM1-Redis` → **Iniciar**.
Puedes instalar las 3 a la vez para ahorrar tiempo.

En el menú del instalador elige **Install** (el de texto, no "Graphical install") y responde:

| Pantalla                       | Qué responder                                                      |
|--------------------------------|--------------------------------------------------------------------|
| Idioma / país / teclado        | Español / Chile (o tu país) / Latinoamericano                     |
| "Falló la autoconfiguración de la red" | Es normal (la red no tiene DHCP). Elige **Configurar la red manualmente** |
| Dirección IP                   | VM1: `192.168.100.11` · VM2: `192.168.100.10` · VM3: `192.168.100.12` |
| Máscara de red                 | `255.255.255.0`                                                    |
| Pasarela (gateway)             | `192.168.100.1`                                                    |
| Servidores de nombres (DNS)    | `1.1.1.1 8.8.8.8`                                                  |
| Nombre de la máquina           | `vm1-redis` · `vm2-app` · `vm3-bd`                                 |
| Dominio                        | (vacío)                                                            |
| Contraseña de root             | **Déjala vacía** y presiona Continuar → así tu usuario podrá usar `sudo` |
| Usuario                        | `alumno` (y una contraseña que recuerdes)                          |
| Particionado                   | Guiado – utilizar todo el disco → Todos los ficheros en una partición → Sí |
| Réplica de Debian              | Tu país → `deb.debian.org`, proxy vacío                            |
| Encuesta de paquetes           | No                                                                 |
| **Selección de programas**     | **Desmarca** "Entorno de escritorio" y "GNOME". **Marca** "Servidor SSH" y "Utilidades estándar" |

Al ver **"Instalación completada"**, presiona Continuar. Si vuelve a aparecer el menú del instalador,
apaga la VM (no pasa nada). Cuando termines las 3, en la Terminal (Administrador):

```powershell
C:\proyecto-northwind\hyperv\03-quitar-iso.ps1
```

Inicia de nuevo las 3 VMs. Ya arrancan desde su disco.

### Paso 5 · Comprobar la red (Windows) — 1 min

En una terminal normal de Windows:

```powershell
ping 192.168.100.10; ping 192.168.100.11; ping 192.168.100.12
```

Las tres deben responder. Desde ahora **no necesitas la ventana de Hyper-V**: trabajas por SSH
desde Windows (como en un servidor real).

### Paso 6 · Copiar el proyecto a cada VM (Windows) — 2 min

```powershell
scp -r C:\proyecto-northwind alumno@192.168.100.12:~
```

```powershell
scp -r C:\proyecto-northwind alumno@192.168.100.11:~
```

```powershell
scp -r C:\proyecto-northwind alumno@192.168.100.10:~
```

(La 1ª vez pregunta "Are you sure you want to continue connecting?" → escribe `yes`, y luego tu contraseña).

### Paso 7 · Instalar cada servicio — en este orden

**VM3 - Base de datos** (≈3 min):

```powershell
ssh alumno@192.168.100.12
```

Dentro de la VM:

```bash
sudo bash ~/proyecto-northwind/vm-bd/instalar.sh
exit
```

Al final debe mostrar **29 proveedores, 77 productos, 830 pedidos**.

**VM1 - Redis** (≈1 min):

```powershell
ssh alumno@192.168.100.11
```

```bash
sudo bash ~/proyecto-northwind/vm-redis/instalar.sh
exit
```

Debe responder **PONG**.

**VM2 - Microservicio** (≈3 min):

```powershell
ssh alumno@192.168.100.10
```

```bash
sudo bash ~/proyecto-northwind/vm-app/instalar.sh
exit
```

Debe mostrar `{"redis":"ok","postgresql":"ok"}`.

> Si algún script falla con `$'\r': command not found`, el archivo se guardó con saltos de línea de
> Windows. Arréglalo dentro de la VM con: `sed -i 's/\r$//' ~/proyecto-northwind/*/*.sh` y repite.

### Paso 8 · ¡Probar! (Windows)

Abre en el navegador: **<http://192.168.100.10:8000>**

1. Clic en **Proveedores** → la etiqueta verde dice `postgresql` (fue a la BD, paso 4).
2. Clic otra vez → la etiqueta roja dice `redis` y el tiempo baja mucho (cache hit, paso 3).
3. Espera 60 s o pulsa **Vaciar caché** → vuelve a ir a PostgreSQL.

También tienes la documentación interactiva (Swagger) en <http://192.168.100.10:8000/docs>.

Prueba por terminal:

```powershell
1..2 | ForEach-Object { Invoke-RestMethod http://192.168.100.10:8000/proveedores | Select-Object origen, tiempo_ms, total }
```

## 4. Endpoints (los SELECT del proyecto)

| Endpoint                                   | Consulta                                                        |
|--------------------------------------------|-----------------------------------------------------------------|
| `GET /proveedores`                         | `suppliers`                                                     |
| `GET /proveedores/{id}/productos`          | `products` + `categories` de un proveedor                       |
| `GET /productos/{id}/compras`              | `order_details` + `orders` + `customers` de un producto         |
| `GET /reportes/compras-por-proveedor`      | `suppliers` + `products` + `order_details`: unidades y monto por proveedor |
| `GET /estado`                              | ¿Responden Redis y PostgreSQL?                                  |
| `DELETE /cache`                            | Vacía Redis (para la demo)                                      |

Cada respuesta incluye `origen` (`redis` o `postgresql`), `tiempo_ms`, `total` y `datos`.

## 5. Uso diario

Encender / apagar todo (Terminal como Administrador):

```powershell
C:\proyecto-northwind\hyperv\encender-apagar.ps1 encender
```

```powershell
C:\proyecto-northwind\hyperv\encender-apagar.ps1 apagar
```

Las VMs **no** arrancan solas con Windows, así no consumen recursos cuando no las usas.

## 6. Demostraciones para la presentación

- **Caída de Redis:** en VM1 ejecuta `sudo systemctl stop redis-server`. La web sigue funcionando,
  pero siempre dice `postgresql (redis no disponible)`. Vuelve con `sudo systemctl start redis-server`.
- **Ver la caché por dentro:** en VM1, `redis-cli -a TU_CLAVE_REDIS --no-auth-warning keys '*'`
  y `... ttl proveedores` (segundos que le quedan).
- **Logs del microservicio:** en VM2, `sudo journalctl -u northwind-api -f`.
- **Conectarte a la BD desde Windows** (pgAdmin / DBeaver): host `192.168.100.12`, puerto 5432,
  BD `northwind`, usuario `app_northwind`, clave = `DB_PASS` de tu `config.env` (solo lectura).

## 7. Desarrollar (VM4 = tu PC)

Edita `vm-app/app/main.py` en VS Code. Para subir los cambios:

```powershell
scp -r C:\proyecto-northwind\vm-app alumno@192.168.100.10:~/proyecto-northwind/
```

```powershell
ssh alumno@192.168.100.10 "sudo bash ~/proyecto-northwind/vm-app/instalar.sh"
```

## 8. Problemas comunes

| Síntoma | Solución |
|---|---|
| La VM no arranca: "The image's hash and certificate are not allowed" | El script ya pone la plantilla de arranque seguro para Linux. Si igual pasa: VM → Configuración → Seguridad → plantilla "Microsoft UEFI Certificate Authority". |
| El instalador no puede descargar paquetes | El NAT no se creó. En PowerShell admin: `Get-NetNat`. Si no aparece `LabNorthwindNAT`, vuelve a ejecutar `02-crear-entorno.ps1` y lee el aviso. |
| `ping` a las VMs no responde | Revisa la IP que pusiste en el instalador. Dentro de la VM: `ip a`. Se corrige editando `/etc/network/interfaces`. |
| `/estado` dice error en postgresql | ¿Está encendida VM3? ¿Coinciden las claves en `config.env`? |
| Quiero borrar todo | Administrador de Hyper-V → apagar y eliminar las 3 VMs; borrar `C:\HyperV`; `Remove-NetNat LabNorthwindNAT`; `Remove-VMSwitch LabNorthwind`. |

## 9. Seguridad (es una prueba local)

Las contraseñas de `config.env` son de ejemplo; cámbialas antes de instalar si quieres. Los servicios
solo son accesibles desde la red interna `192.168.100.0/24`, que no está expuesta fuera de tu PC.
El usuario de la app en PostgreSQL solo tiene permiso de **SELECT**.

Datos: Northwind para PostgreSQL de <https://github.com/pthom/northwind_psql> (se descarga en el Paso 7).
