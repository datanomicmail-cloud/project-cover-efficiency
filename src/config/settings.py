import os
from dataclasses import dataclass
from dotenv import load_dotenv

# Carga variables del fichero .env a os.environ
load_dotenv()

@dataclass(frozen=True)
class Settings:
    """
    Settings = configuración central del proyecto.

    Usamos @dataclass para:
    - agrupar config en un objeto
    - evitar tener os.getenv por todo el código
    - tipar y documentar mejor

    frozen=True -> lo hace inmutable (no se puede modificar en runtime),
    que es una buena práctica para config.
    """

    # DB
    db_host: str = os.getenv("DB_HOST", "localhost")
    db_port: str = os.getenv("DB_PORT", "5432")
    db_name: str = os.getenv("DB_NAME", "project_cover")
    db_user: str = os.getenv("DB_USER", "postgres")
    db_password: str = os.getenv("DB_PASSWORD", "")

    # Mapal / GoToGIR
    mapal_base_url: str = os.getenv("MAPAL_BASE_URL", "")
    mapal_api_version: str = os.getenv("MAPAL_API_VERSION", "1.2")

    # Authorization formats
    mapal_auth_token: str = os.getenv("MAPAL_AUTH_TOKEN", "")
    mapal_bearer_token: str = os.getenv("MAPAL_BEARER_TOKEN", "")

    # MAPAL OAuth
    mapal_token_url: str = os.getenv("MAPAL_TOKEN_URL", "")
    mapal_client_id: str = os.getenv("MAPAL_CLIENT_ID", "")
    mapal_client_secret: str = os.getenv("MAPAL_CLIENT_SECRET", "")
    mapal_username: str = os.getenv("MAPAL_USERNAME", "")
    mapal_password: str = os.getenv("MAPAL_PASSWORD", "")

    # Cover
    cover_base_url: str = os.getenv("COVER_BASE_URL", "")
    cover_api_key: str = os.getenv("COVER_API_KEY", "")

settings = Settings()
