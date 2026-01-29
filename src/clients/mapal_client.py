import time
import requests
from typing import Any, Dict, Optional

from src.config.settings import settings


class MapalAuthError(RuntimeError):
    """Error al autenticar contra MAPAL."""


class MapalHTTPError(RuntimeError):
    """Error HTTP genérico contra MAPAL."""

    def __init__(self, status: int, text: str):
        super().__init__(f"MAPAL HTTP {status}: {text}")
        self.status = status
        self.text = text


class MapalClient:
    """
    Cliente MAPAL / GoToGIR.

    Responsabilidades:
    - Login OAuth (password grant)
    - Gestión y renovación de access_token
    - Construcción de headers correctos
    - Llamadas GET con retry en 401
    """

    _REQ_TIMEOUT = 30
    _TOKEN_SAFETY_MARGIN = 60  # segundos

    def __init__(self) -> None:
        self.base_url = settings.mapal_base_url.rstrip("/")
        self.api_version = settings.mapal_api_version
        self.token_url = settings.mapal_token_url

        self.client_id = settings.mapal_client_id
        self.client_secret = settings.mapal_client_secret
        self.username = settings.mapal_username
        self.password = settings.mapal_password

        self.session = requests.Session()
        self._access_token: Optional[str] = None
        self._token_exp_at: Optional[float] = None

    # ======================================================
    # AUTH
    # ======================================================

    def _token_is_valid(self) -> bool:
        return (
            self._access_token is not None
            and self._token_exp_at is not None
            and time.time() < self._token_exp_at
        )

    def _login(self) -> None:
        """
        Login OAuth (password grant) contra MAPAL.
        """
        data = {
            "grant_type": "password",
            "client_id": self.client_id,
            "client_secret": self.client_secret,
            "username": self.username,
            "password": self.password,
        }

        headers = {
            "Content-Type": "application/x-www-form-urlencoded"
        }

        response = self.session.post(
            self.token_url,
            data=data,
            headers=headers,
            timeout=self._REQ_TIMEOUT,
        )

        if response.status_code != 200:
            raise MapalAuthError(
                f"Token error {response.status_code}: {response.text}"
            )

        payload = response.json()

        token = payload.get("access_token")
        expires_in = payload.get("expires_in", 3600)

        if not token:
            raise MapalAuthError(
                f"Respuesta de token inválida: {payload}"
            )

        # Guardamos token y expiración con margen de seguridad
        self._access_token = token
        self._token_exp_at = (
            time.time() + float(expires_in) - self._TOKEN_SAFETY_MARGIN
        )

        print("🔐 Token MAPAL obtenido/renovado correctamente")

    def _ensure_token(self) -> None:
        if not self._token_is_valid():
            self._login()

    # ======================================================
    # HTTP HELPERS
    # ======================================================

    def _headers(self) -> Dict[str, str]:
        return {
            "Authorization": f"Bearer {self._access_token}",
            "Api-version": self.api_version,
            "Accept": "application/json",
            "Content-Type": "application/json",
        }

    def _get(self, path: str, params: Dict[str, Any]) -> Any:
        """
        GET con:
        - token válido
        - retry automático en 401
        """
        self._ensure_token()

        url = f"{self.base_url}{path}"

        response = self.session.get(
            url,
            headers=self._headers(),
            params=params,
            timeout=self._REQ_TIMEOUT,
        )

        # Si token expiró en servidor → re-login 1 vez
        if response.status_code == 401:
            self._login()
            response = self.session.get(
                url,
                headers=self._headers(),
                params=params,
                timeout=self._REQ_TIMEOUT,
            )

        if response.status_code >= 400:
            raise MapalHTTPError(
                response.status_code,
                response.text
            )

        return response.json()

    # ======================================================
    # ENDPOINTS
    # ======================================================

    def get_employee_details(self, employee_code: str) -> Dict:
        """
        GET EmployeeDetails.

        Probamos varias variantes de path porque MAPAL
        a veces es case-sensitive.
        """
        paths = [
            "/wap/labor/Employee/EmployeeDetails",
            "/wap/labor/employee/EmployeeDetails",
            "/wap/labor/employee/employeedetails",
        ]

        last_error: Optional[Exception] = None

        for path in paths:
            try:
                return self._get(
                    path,
                    params={"employee_code": employee_code}
                )
            except MapalHTTPError as e:
                last_error = e
                if e.status in (400, 401, 403, 404):
                    continue
                raise

        if last_error:
            raise last_error

        return {}
    
    def get_shifts_planned(
        self,
        start_date: str,
        end_date: str,
    ) -> list[dict]:
        """
        GET Shifts Planned (turnos proyectados).

        Endpoint:
        /wap/labor/Schedules/getShiftsByEmployee
        """

        return self._get(
            "/wap/labor/Schedules/getShiftsByEmployee",
            params={
                "start_date": start_date,
                "end_date": end_date,
            },
        ) or []
    
    def get_clockings(
        self,
        start_date: str,
        end_date: str,
        business_unit_ids: str | None = None,
    ) -> list[dict]:
        """
        GET Clockings reales por business unit.

        Endpoint:
        /wap/labor/Clockings/GetClockingsByBusinessUnit

        Nota:
        - MAPAL requiere el parámetro business_unit_ids
        - Pasar None equivale a "todos"
        """

        params = {
            "start_date": start_date,
            "end_date": end_date,
            "business_unit_ids": business_unit_ids,
        }

        return self._get(
            "/wap/labor/Clockings/GetClockingsByBusinessUnit",
            params=params,
        ) or []
    




