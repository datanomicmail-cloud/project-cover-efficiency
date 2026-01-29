from typing import Dict
from src.clients.mapal_client import MapalClient


def extract_employee_details(employee_code: str) -> Dict:
    """
    Extractor RAW de EmployeeDetails.

    NO gestiona auth.
    NO sabe de OAuth.
    SOLO llama al cliente.
    """

    client = MapalClient()
    return client.get_employee_details(employee_code)


