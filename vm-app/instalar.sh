#!/usr/bin/env bash
# VM2 - Microservicios: instala la API en Python (FastAPI) como servicio del sistema.
# Ejecutar DESPUÉS de tener listas la VM1 (Redis) y la VM3 (BD).
# Uso (dentro de la VM):  sudo bash ~/proyecto-northwind/vm-app/instalar.sh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
source <(sed 's/\r$//' "$DIR/../config.env")
DEST=/opt/northwind-api

echo ">> Instalando Python..."
apt-get update -q
apt-get install -y -q python3-venv curl

id api &>/dev/null || useradd --system --home-dir "$DEST" --shell /usr/sbin/nologin api

echo ">> Copiando la aplicación a $DEST..."
mkdir -p "$DEST"
cp -r "$DIR/app/." "$DEST/"
python3 -m venv "$DEST/venv"
"$DEST/venv/bin/pip" install -q --upgrade pip
"$DEST/venv/bin/pip" install -q -r "$DEST/requirements.txt"
chown -R api:api "$DEST"

cat > /etc/northwind-api.env <<EOF
DB_HOST=$IP_BD
DB_NAME=$DB_NAME
DB_USER=$DB_USER
DB_PASS=$DB_PASS
REDIS_HOST=$IP_REDIS
REDIS_PASS=$REDIS_PASS
CACHE_TTL=$CACHE_TTL
EOF
chown root:api /etc/northwind-api.env
chmod 640 /etc/northwind-api.env

sed 's/\r$//' "$DIR/northwind-api.service" > /etc/systemd/system/northwind-api.service
systemctl daemon-reload
systemctl enable northwind-api
systemctl restart northwind-api

echo
echo ">> Verificación:"
sleep 3
curl -s http://127.0.0.1:8000/estado; echo
echo "VM2 lista. Abre en tu navegador de Windows: http://$IP_APP:8000"
