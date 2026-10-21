"""Парсер Markdown-чеклистов (.md): один файл → один чек-лист CaseNest.

Формат::

    ---
    module: Дизайн-система/Токены     # путь модуля; иначе — путь папок файла
    priority: high                    # critical | high | medium | low
    description: краткое пояснение
    ---
    # Заголовок чек-листа @critical   # тег в заголовке тоже задаёт приоритет

    - [ ] Первый пункт
    - [x] Отмеченный пункт (галочка не выгружается, важен текст)

front-matter необязателен; без «module:» модуль берётся из пути папок файла.
"""
from __future__ import annotations

import re
from pathlib import Path

from ..models import ArtifactDraft, ChecklistItem, DraftError

_ITEM_RE = re.compile(r"^\s*[-*]\s+\[[ xX]\]\s+(.+?)\s*$")
_TITLE_RE = re.compile(r"^#\s+(.+?)\s*$")
_TAG_RE = re.compile(r"@(critical|high|medium|low|regression)\b", re.IGNORECASE)

_PRIORITY_ALIASES = {
    "critical": "critical",
    "high": "high",
    "medium": "medium",
    "low": "low",
    "regression": "medium",
}


def _split_front_matter(lines: list[str]) -> tuple[dict[str, str], list[str]]:
    if not lines or lines[0].strip() != "---":
        return {}, lines
    for end in range(1, len(lines)):
        if lines[end].strip() == "---":
            meta: dict[str, str] = {}
            for line in lines[1:end]:
                if ":" in line:
                    key, _, value = line.partition(":")
                    if key.strip() and value.strip():
                        meta[key.strip().lower()] = value.strip()
            return meta, lines[end + 1:]
    return {}, lines  # незакрытый front-matter считаем обычным текстом


class MarkdownChecklistParser:
    extensions = (".md",)

    def parse(self, path: Path, text: str, rel_dir: tuple[str, ...]) -> list[ArtifactDraft]:
        meta, body = _split_front_matter(text.lstrip("\\ufeff").splitlines())
        title: str | None = None
        items: list[ChecklistItem] = []
        for line in body:
            title_match = _TITLE_RE.match(line)
            if title_match and title is None:
                title = title_match.group(1)
                continue
            item_match = _ITEM_RE.match(line)
            if item_match:
                items.append(ChecklistItem(content=item_match.group(1)))
        if title is None:
            raise DraftError(f"{path}: нет заголовка «# …»")

        tag = _TAG_RE.search(title)
        clean_title = _TAG_RE.sub("", title).strip()
        if not clean_title:
            raise DraftError(f"{path}: заголовок состоит только из тега приоритета")

        priority = meta.get("priority") or (
            _PRIORITY_ALIASES[tag.group(1).lower()] if tag else None
        )
        module_meta = meta.get("module")
        module = (
            tuple(p.strip() for p in module_meta.split("/") if p.strip())
            if module_meta
            else tuple(rel_dir)
        )
        draft = ArtifactDraft(
            source=path,
            artifact_type="checklist",
            title=clean_title,
            module_path=module,
            priority=priority or "medium",
            description=meta.get("description"),
            items=items,
        )
        draft.validate()
        return [draft]
