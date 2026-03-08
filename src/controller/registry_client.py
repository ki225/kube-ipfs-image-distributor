#!/usr/bin/env python3
from typing import Any, Dict, Optional

import requests


class RegistryClient:
    def __init__(self, registry_api: str) -> None:
        self.registry_api = registry_api.rstrip("/")

    def ping(self) -> Dict[str, Any]:
        resp = requests.get(f"{self.registry_api}/images", timeout=10)
        resp.raise_for_status()
        return resp.json()

    def resolve_image(self, image_name: str) -> Optional[str]:
        resp = requests.get(
            f"{self.registry_api}/images/resolve",
            params={"image": image_name},
            timeout=10,
        )
        if resp.status_code == 404:
            return None
        resp.raise_for_status()
        payload = resp.json()
        return payload.get("manifest_cid")
