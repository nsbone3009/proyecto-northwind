#!/usr/bin/env bash
# VM3 - Base de Datos: instala PostgreSQL, carga Northwind y permite conexiones desde la VM de la App.
# Uso (dentro de la VM):  sudo bash ~/proyecto-northwind/vm-bd/instalar.sh
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
source <(sed 's/\r$//' "$DIR/../config.env")

echo ">> Instalando PostgreSQL..."
apt-get update -q
apt-get install -y -q postgresql wget
systemctl enable --now postgresql

echo ">> Creando usuario y base de datos..."
sudo -u postgres psql -v ON_ERROR_STOP=1 -q <<SQL
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$DB_USER') THEN
    CREATE ROLE $DB_USER LOGIN PASSWORD '$DB_PASS';
  ELSE
    ALTER ROLE $DB_USER PASSWORD '$DB_PASS';
  END IF;
END \$\$;
SQL

if ! sudo -u postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'" | grep -q 1; then
  sudo -u postgres createdb "$DB_NAME"
fi

echo ">> Descargando y cargando Northwind..."
wget -q -O /tmp/northwind.sql https://raw.githubusercontent.com/pthom/northwind_psql/master/northwind.sql
chmod 644 /tmp/northwind.sql
sudo -u postgres psql -q -d "$DB_NAME" -f /tmp/northwind.sql > /dev/null

# El usuario de la app solo puede LEER (es un proyecto de SELECT)
sudo -u postgres psql -q -d "$DB_NAME" <<SQL
GRANT CONNECT ON DATABASE $DB_NAME TO $DB_USER;
GRANT USAGE ON SCHEMA public TO $DB_USER;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO $DB_USER;
SQL

echo ">> Configuración liviana y acceso por red..."
sudo -u postgres psql -q <<SQL
ALTER SYSTEM SET listen_addresses = '*';
ALTER SYSTEM SET shared_buffers = '64MB';
ALTER SYSTEM SET max_connections = 30;
SQL

HBA="$(sudo -u postgres psql -tAc 'SHOW hba_file')"
if ! grep -q "# proyecto-northwind" "$HBA"; then
  cat >> "$HBA" <<EOF
# proyecto-northwind: VM2 (app) y el PC anfitrión (para pgAdmin / desarrollo)
host  $DB_NAME  $DB_USER  $IP_APP/32   scram-sha-256
host  $DB_NAME  $DB_USER  $IP_HOST/32  scram-sha-256
EOF
fi

systemctl restart postgresql

echo
echo ">> Verificación:"
sudo -u postgres psql -d "$DB_NAME" -c \
  "SELECT (SELECT count(*) FROM suppliers) AS proveedores,
          (SELECT count(*) FROM products)  AS productos,
          (SELECT count(*) FROM orders)    AS pedidos;"
echo "VM3 lista. PostgreSQL escuchando en $IP_BD:5432"
