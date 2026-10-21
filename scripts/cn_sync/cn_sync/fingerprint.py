"""Отпечаток артефакта: sha256 каноничного JSON — основа идемпотентности.

Черновик из парсера и запись с сервера сводятся к одной каноничной структуре
(без позиций и служебных полей), сериализуются детерминированно и сравниваются
по хэшу: совпал — артефакт не трогаем, отличается — обновляем.
"""
from __future__ import annotations

import hashlib
import json
from typing import Mapping, Sequence

from .models import ArtifactDraft


def canonical_payload(
    *,
    artifact_type: str,
    title: str,
    description: str | None,
    priority: str,
    steps: Sequence[Mapping[str, str | None]],
    items: Sequence[Mapping[str, str]],
) -> dict:
    return {
        "type": artifact_type,
        "title": title.strip(),
        "description": (description or "").strip(),
        "priority": priority,
        "steps": [
            {
                "action": str(step.get("action") or "").strip(),
                "expected_result": str(step.get("expected_result") or "").strip(),
            }
            for step in steps
        ],
        "items": [{"content": str(item.get("content") or "").strip()} for item in items],
    }


def draft_payload(draft: ArtifactDraft) -> dict:
    return canonical_payload(
        artifact_type=draft.artifact_type,
        title=draft.title,
        description=draft.description,
        priority=draft.priority,
        steps=[{"action": s.action, "expected_result": s.expected_result} for s in draft.steps],
        items=[{"content": i.content} for i in draft.items],
    )


def db_payload(row: Mapping, steps: Sequence[Mapping], items: Sequence[Mapping]) -> dict:
    return canonical_payload(
        artifact_type=row["type"],
        title=row["title"],
        description=row.get("description"),
        priority=row["priority"],
        steps=[
            {"action": s["action"], "expected_result": s.get("expected_result")} for s in steps
        ],
        items=[{"content": i["content"]} for i in items],
    )


def digest(payload: Mapping) -> str:
    blob = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(blob.encode("utf-8")).hexdigest()


def draft_digest(draft: ArtifactDraft) -> str:
    return digest(draft_payload(draft))


def db_digest(row: Mapping, steps: Sequence[Mapping], items: Sequence[Mapping]) -> str:
    return digest(db_payload(row, steps, items))
