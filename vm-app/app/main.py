"""
Microservicio Northwind (VM2).

Flujo de cada petición (patrón "cache-aside"):
  1. Llega la petición al microservicio.
  2. Se consulta Redis (VM1) con una clave que identifica la consulta.
  3. Si está en caché  -> se responde de inmediato   (origen = "redis").
  4. Si NO está        -> se consulta PostgreSQL (VM3).
  5. El resultado se guarda en Redis por CACHE_TTL segundos.
  6. Se responde al cliente                         (origen = "postgresql").

Si Redis se cae, la API sigue funcionando contra la BD (origen = "postgresql (redis no disponible)").
"""

import json
import os
import time
from contextlib import asynccontextmanager
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path

import redis
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

CACHE_TTL = int(os.getenv("CACHE_TTL", "60"))

cache = redis.Redis(
    host=os.getenv("REDIS_HOST", "192.168.100.11"),
    port=int(os.getenv("REDIS_PORT", "6379")),
    password=os.getenv("REDIS_PASS"),
    socket_connect_timeout=1,
    socket_timeout=1,
    decode_responses=True,
)

pool = ConnectionPool(
    conninfo=(
        f"host={os.getenv('DB_HOST', '192.168.100.12')} "
        f"port={os.getenv('DB_PORT', '5432')} "
        f"dbname={os.getenv('DB_NAME', 'northwind')} "
        f"user={os.getenv('DB_USER', 'app_northwind')} "
        f"password={os.getenv('DB_PASS', '')} "
        "connect_timeout=3"
    ),
    min_size=1,
    max_size=4,
    open=False,
)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    pool.open()
    yield
    pool.close()


app = FastAPI(
    title="API Northwind distribuida",
    description="Proveedores, productos y compras de Northwind con caché en Redis.",
    lifespan=lifespan,
)


def _a_json(valor):
    if isinstance(valor, Decimal):
        return float(valor)
    if isinstance(valor, (date, datetime)):
        return valor.isoformat()
    raise TypeError(f"No se puede convertir {type(valor)} a JSON")


def consultar(clave: str, sql: str, params: tuple = ()) -> dict:
    """Busca primero en Redis; si no está, va a PostgreSQL y actualiza Redis."""
    inicio = time.perf_counter()
    redis_ok = True

    # Paso 2: consultar Redis
    try:
        guardado = cache.get(clave)
    except redis.RedisError:
        guardado, redis_ok = None, False

    if guardado is not None:
        # Paso 3: cache hit
        datos = json.loads(guardado)
        origen = "redis"
    else:
        # Paso 4: cache miss -> PostgreSQL
        try:
            with pool.connection(timeout=3) as conn, conn.cursor(row_factory=dict_row) as cur:
                cur.execute(sql, params)
                texto = json.dumps(cur.fetchall(), default=_a_json)
        except Exception:  # noqa: BLE001 - cualquier fallo de la BD se informa igual
            raise HTTPException(
                503,
                "La Base de Datos (VM3) no responde y este dato no estaba en Redis.",
            ) from None
        datos = json.loads(texto)
        origen = "postgresql"

        # Paso 5: actualizar Redis
        if redis_ok:
            try:
                cache.setex(clave, CACHE_TTL, texto)
            except redis.RedisError:
                redis_ok = False
        if not redis_ok:
            origen += " (redis no disponible)"

    # Paso 6: responder
    return {
        "origen": origen,
        "tiempo_ms": round((time.perf_counter() - inicio) * 1000, 2),
        "clave_cache": clave,
        "total": len(datos),
        "datos": datos,
    }


# ----------------------------------------------------------------- endpoints

@app.get("/", include_in_schema=False)
def inicio():
    return FileResponse(Path(__file__).parent / "static" / "index.html")


@app.get("/proveedores", summary="Lista de proveedores")
def proveedores():
    return consultar(
        "proveedores",
        """
        SELECT supplier_id, company_name, contact_name, city, country, phone
        FROM suppliers
        ORDER BY supplier_id
        """,
    )


@app.get("/proveedores/{supplier_id}/productos", summary="Productos de un proveedor")
def productos_de_proveedor(supplier_id: int):
    return consultar(
        f"proveedor:{supplier_id}:productos",
        """
        SELECT p.product_id, p.product_name, c.category_name,
               p.unit_price, p.units_in_stock, p.discontinued
        FROM products p
        LEFT JOIN categories c ON c.category_id = p.category_id
        WHERE p.supplier_id = %s
        ORDER BY p.product_name
        """,
        (supplier_id,),
    )


@app.get("/productos/{product_id}/compras", summary="Compras (pedidos) de un producto")
def compras_de_producto(product_id: int):
    return consultar(
        f"producto:{product_id}:compras",
        """
        SELECT o.order_id, o.order_date, cu.company_name AS cliente,
               od.quantity, od.unit_price, od.discount,
               ROUND((od.unit_price * od.quantity * (1 - od.discount))::numeric, 2) AS total
        FROM order_details od
        JOIN orders o          ON o.order_id = od.order_id
        LEFT JOIN customers cu ON cu.customer_id = o.customer_id
        WHERE od.product_id = %s
        ORDER BY o.order_date
        """,
        (product_id,),
    )


@app.get("/reportes/compras-por-proveedor", summary="Total comprado por proveedor")
def compras_por_proveedor():
    return consultar(
        "reporte:compras-por-proveedor",
        """
        SELECT s.supplier_id, s.company_name AS proveedor, s.country,
               COUNT(DISTINCT p.product_id)                      AS productos,
               COALESCE(SUM(od.quantity), 0)                     AS unidades,
               ROUND(COALESCE(SUM(od.unit_price * od.quantity * (1 - od.discount)), 0)::numeric, 2) AS monto
        FROM suppliers s
        LEFT JOIN products p       ON p.supplier_id = s.supplier_id
        LEFT JOIN order_details od ON od.product_id = p.product_id
        GROUP BY s.supplier_id, s.company_name, s.country
        ORDER BY monto DESC
        """,
    )


@app.get("/estado", summary="¿Están vivos Redis y PostgreSQL?")
def estado():
    resultado = {"redis": "ok", "postgresql": "ok"}
    try:
        cache.ping()
    except redis.RedisError as e:
        resultado["redis"] = f"error: {e}"
    try:
        with pool.connection(timeout=3) as conn:
            conn.execute("SELECT 1")
    except Exception as e:  # noqa: BLE001 - queremos informar cualquier fallo
        resultado["postgresql"] = f"error: {e}"
    return resultado


@app.delete("/cache", summary="Vaciar la caché (para la demo)")
def vaciar_cache():
    try:
        cache.flushdb()
    except redis.RedisError:
        raise HTTPException(503, "Redis (VM1) no responde.") from None
    return {"mensaje": "Caché vaciada. La próxima consulta irá a PostgreSQL."}
