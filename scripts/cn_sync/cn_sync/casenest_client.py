"""Клиент CaseNest: PostgREST за nginx + сервисный ключ (машинный принципал).

Инкапсулирует транспорт: пагинацию (PGRST_MAX_ROWS=1000 → limit/offset),
retry на сетевых сбоях и 5xx, доменные методы под таблицы. Движок
синхронизации работает только через эти методы — в юнит-тестах клиент
подменяется FakeClient'ом с тем же интерфейсом.
"""
from __future__ import annotations

import time
from typing import Sequence

import requests


class CasenestError(RuntimeError):
    """Ошибка общения с CaseNest (HTTP или сеть)."""


class CasenestClient:
    PAGE_SIZE = 1000

    def __init__(self, base_url: str, service_key: str, timeout: float = 15.0,
                 retries: int = 3, backoff: float = 1.0, session=None):
        self._base = base_url.rstrip("/")
        self._session = session or requests.Session()
        self._timeout = timeout
        self._retries = retries
        self._backoff = backoff
        self._headers = {
            "apikey": service_key,
            "Authorization": f"Bearer {service_key}",
            "Content-Type": "application/json",
        }

    def _request(self, method: str, path: str, *, params=None, json=None, prefer=None):
        headers = dict(self._headers)
        if prefer:
            headers["Prefer"] = prefer
        url = f"{self._base}/rest/v1/{path}"
        last_error: Exception | None = None
        for attempt in range(1, self._retries + 1):
            try:
                response = self._session.request(
                    method, url, params=params, json=json, headers=headers,
                    timeout=self._timeout,
                )
            except requests.RequestException as error:
                last_error = error
            else:
                if response.status_code >= 500 and attempt < self._retries:
                    last_error = CasenestError(f"{method} {url} -> {response.status_code}")
                elif response.ok:
                    return response
                else:
                    raise CasenestError(
                        f"{method} {path} -> {response.status_code}: {response.text[:300]}"
                    )
            time.sleep(self._backoff * attempt)
        raise CasenestError(f"{method} {url}: {last_error}")

    def _rows(self, table: str, params: dict) -> list[dict]:
        """GET с пагинацией: пока страница заполнена — берём следующую."""
        rows: list[dict] = []
        offset = 0
        while True:
            page = dict(params, limit=self.PAGE_SIZE, offset=offset)
            batch = self._request("GET", table, params=page).json()
            rows.extend(batch)
            if len(batch) < self.PAGE_SIZE:
                return rows
            offset += self.PAGE_SIZE

    def ping(self) -> None:
        self._request("GET", "clients", params={"select": "id", "limit": "1"})

    def find_clients(self, name: str) -> list[dict]:
        return self._rows("clients", {"select": "id,name", "name": f"eq.{name}"})

    def create_client(self, name: str) -> dict:
        rows = self._request("POST", "clients", json={"name": name},
                             prefer="return=representation").json()
        return rows[0]

    def profile_by_email(self, email: str) -> dict | None:
        rows = self._rows("profiles", {"select": "id,email", "email": f"eq.{email}"})
        return rows[0] if rows else None

    def add_client_member(self, client_id: str, user_id: str, role: str) -> None:
        self._request("POST", "client_members",
                      json={"client_id": client_id, "user_id": user_id, "role": role},
                      prefer="resolution=merge-duplicates")

    def find_projects(self, client_id: str, name: str) -> list[dict]:
        return self._rows(
            "projects",
            {"select": "id,name", "client_id": f"eq.{client_id}", "name": f"eq.{name}"},
        )

    def create_project(self, client_id: str, name: str) -> dict:
        rows = self._request("POST", "projects",
                             json={"client_id": client_id, "name": name},
                             prefer="return=representation").json()
        return rows[0]

    def list_modules(self, project_id: str) -> list[dict]:
        return self._rows("modules", {"select": "id,parent_module_id,name,position",
                                      "project_id": f"eq.{project_id}",
                                      "order": "position.asc"})

    def create_module(self, project_id: str, parent_id: str | None,
                      name: str, position: int) -> dict:
        payload: dict = {"project_id": project_id, "name": name, "position": position}
        if parent_id:
            payload["parent_module_id"] = parent_id
        rows = self._request("POST", "modules", json=payload,
                             prefer="return=representation").json()
        return rows[0]

    def list_artifacts(self, module_ids: Sequence[str]) -> list[dict]:
        if not module_ids:
            return []
        return self._rows("artifacts", {
            "select": "id,module_id,type,title,description,priority,created_by",
            "module_id": f"in.({','.join(module_ids)})",
            "order": "title.asc",
        })

    def list_steps(self, artifact_ids: Sequence[str]) -> list[dict]:
        if not artifact_ids:
            return []
        return self._rows("steps", {"select": "artifact_id,position,action,expected_result",
                                    "artifact_id": f"in.({','.join(artifact_ids)})",
                                    "order": "artifact_id.asc,position.asc"})

    def list_checklist_items(self, artifact_ids: Sequence[str]) -> list[dict]:
        if not artifact_ids:
            return []
        return self._rows("checklist_items", {"select": "artifact_id,position,content",
                                              "artifact_id": f"in.({','.join(artifact_ids)})",
                                              "order": "artifact_id.asc,position.asc"})

    def create_artifact(self, payload: dict) -> dict:
        rows = self._request("POST", "artifacts", json=payload,
                             prefer="return=representation").json()
        return rows[0]

    def update_artifact(self, artifact_id: str, patch: dict) -> None:
        self._request("PATCH", "artifacts", params={"id": f"eq.{artifact_id}"}, json=patch)

    def create_steps(self, rows: list[dict]) -> None:
        if rows:
            self._request("POST", "steps", json=rows)

    def create_checklist_items(self, rows: list[dict]) -> None:
        if rows:
            self._request("POST", "checklist_items", json=rows)

    def delete_steps(self, artifact_id: str) -> None:
        self._request("DELETE", "steps", params={"artifact_id": f"eq.{artifact_id}"})

    def delete_checklist_items(self, artifact_id: str) -> None:
        self._request("DELETE", "checklist_items",
                      params={"artifact_id": f"eq.{artifact_id}"})

