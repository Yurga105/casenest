"""Конфигурация cn_sync: env-переменные + чтение deploy/.env без зависимостей.

Приоритет источника значения: CLI-оверрайды > переменные окружения >
deploy/.env (только секреты) > значение по умолчанию.
"""
from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


class ConfigError(Exception):
    """Ошибка конфигурации: диагностика для человека, не для стектрейса."""


def parse_env_file(path: Path) -> dict[str, str]:
    """Парсит .env (KEY=VALUE, '#' — комментарий). Без внешних зависимостей."""
    values: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        value = value.strip()
        # инлайновый комментарий вида "VALUE   # пояснение"
        if " #" in value:
            value = value.split(" #", 1)[0].rstrip()
        if key.strip() and value:
            values[key.strip()] = value
    return values


def find_repo_root(start: Path | None = None) -> Path:
    """Поднимается от start (по умолчанию — от этого файла) до корня репозитория."""
    current = (start or Path(__file__)).resolve()
    for candidate in current.parents:
        if (candidate / "deploy" / "docker-compose.yml").exists() and (candidate / "supabase").is_dir():
            return candidate
    raise ConfigError("не удалось определить корень репозитория CaseNest")


@dataclass(frozen=True)
class Config:
    base_url: str
    service_key: str
    client_name: str
    project_name: str
    admin_email: str
    bot_email: str
    timeout: float

    @classmethod
    def load(
        cls,
        overrides: dict[str, str] | None = None,
        repo_root: Path | None = None,
    ) -> "Config":
        repo = repo_root or find_repo_root()
        secrets: dict[str, str] = {}
        env_file = repo / "deploy" / ".env"
        if env_file.exists():
            secrets = parse_env_file(env_file)

        def get(name: str, default: str | None = None) -> str | None:
            value = (overrides or {}).get(name) or os.environ.get(name)
            return value or default

        base_url = (get("CASENEST_URL") or "http://127.0.0.1:8088").rstrip("/")
        service_key = get("CASENEST_SERVICE_KEY") or secrets.get("SUPABASE_SERVICE_KEY")
        if not service_key:
            raise ConfigError(
                "не задан CASENEST_SERVICE_KEY (env), и в deploy/.env нет SUPABASE_SERVICE_KEY"
            )
        return cls(
            base_url=base_url,
            service_key=service_key,
            client_name=get("CASENEST_CLIENT") or "CaseNest",
            project_name=get("CASENEST_PROJECT") or "TMS",
            admin_email=get("CASENEST_CLIENT_ADMIN_EMAIL") or "admin@casenest.local",
            bot_email=get("CASENEST_BOT_EMAIL") or "sync-bot@casenest.local",
            timeout=float(get("CASENEST_TIMEOUT") or "15"),
        )
