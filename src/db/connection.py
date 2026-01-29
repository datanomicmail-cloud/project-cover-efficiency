import psycopg2
from psycopg2.extensions import connection as PGConnection
from src.config.settings import settings


def get_db_connection() -> PGConnection:
    """
    Crea y devuelve una conexión a Postgres.

    Centralizamos aquí la conexión para:
    - no repetir código
    - facilitar cambios futuros (SSL, pools, retries…)
    - mantener loaders simples y limpios

    Devuelve:
        psycopg2 connection
    """

    return psycopg2.connect(
        host=settings.db_host,
        port=settings.db_port,
        dbname=settings.db_name,
        user=settings.db_user,
        password=settings.db_password,
    )
