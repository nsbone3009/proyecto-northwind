#!/usr/bin/env bash
# VM1 - Redis: instala Redis como caché (64 MB, borra lo menos usado) con contraseña.
# Uso (dentro de la VM):  sudo bash ~/proyecto-northwind/vm-redis/instalar.sh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
source <(sed 's/\r$//' "$DIR/../config.env")

echo ">> Instalando Redis..."
apt-get update -q
if apt-get install -y -q redis-server; then
  CONF=/etc/redis/redis.conf; SERVICIO=redis-server; CLI=redis-cli
else
  # Plan B: Valkey es el reemplazo 100% compatible con Redis que trae Debian
  apt-get install -y -q valkey-server
  CONF=/etc/valkey/valkey.conf; SERVICIO=valkey-server; CLI=valkey-cli
fi

if ! grep -q "# proyecto-northwind" "$CONF"; then
  # En redis.conf la última línea de cada opción es la que vale,
  # así que basta con agregar nuestra configuración al final.
  cat >> "$CONF" <<EOF

# proyecto-northwind
bind 127.0.0.1 $IP_REDIS
protected-mode yes
requirepass $REDIS_PASS
maxmemory 64mb
maxmemory-policy allkeys-lru
EOF
fi

systemctl enable "$SERVICIO"
systemctl restart "$SERVICIO"

echo
echo ">> Verificación (debe decir PONG):"
"$CLI" -h "$IP_REDIS" -a "$REDIS_PASS" --no-auth-warning ping
echo "VM1 lista. Redis escuchando en $IP_REDIS:6379"
