"""Парсер Gherkin (.feature): каждый Scenario / Scenario Outline → тест-кейс CaseNest.

Английские и русские ключевые слова понимаются одновременно («# language: ru»
не обязателен). Метаданные — тегами:

    @module:Дизайн-система/Токены   путь модуля; иначе — путь папок файла
    @critical/@high/@medium/@low    приоритет (@regression → medium);
                                    тег сценария перекрывает тег фичи

Строка шага сохраняется как действие целиком, вместе с ключевым словом —
читаемо в UI. Строка «Ожидаемый результат: …» (или «Expected result: …»)
после шага становится его ожидаемым результатом; таблицы и докстринги
приписываются к последнему шагу. Scenario Outline разворачивается по
Examples: каждый ряд — отдельный кейс с суффиксом «[первая непустая колонка]».
"""
from __future__ import annotations

import re
from pathlib import Path
from typing import Sequence

from ..models import ArtifactDraft, DraftError, Step

_KEYWORDS: dict[str, tuple[str, ...]] = {
    "feature": ("функциональность", "функция", "свойство", "возможность", "feature"),
    "background": ("предыстория", "background"),
    "scenario": ("сценарий", "пример", "scenario"),
    "outline": ("структура сценария", "scenario outline"),
    "examples": ("примеры", "examples"),
    "step": (
        "допустим", "пусть", "если", "когда", "тогда", "и", "также", "но",
        "given", "when", "then", "and", "but",
    ),
}

PRIORITY_ALIASES = {
    "critical": "critical", "high": "high", "medium": "medium",
    "low": "low", "regression": "medium",
}

_EXPECTED_PREFIXES = ("ожидаемый результат:", "ожидаемый:", "expected result:", "expected:")
_DOCSTRING = '"""'


def _match_keyword(line_lower: str) -> tuple[str, int] | None:
    """(тип строки, длина префикса). Берём самое длинное совпадение
    («структура сценария» побеждает «сценарий»); имя/остаток caller срезает
    от исходной строки по длине префикса — регистр сохраняется."""
    best: tuple[int, str] | None = None
    for kind, words in _KEYWORDS.items():
        for word in words:
            for sep in (":", " "):
                prefix = word + sep
                if line_lower.startswith(prefix) and (best is None or len(prefix) > best[0]):
                    best = (len(prefix), kind)
    return (best[1], best[0]) if best else None


def _tags(line: str) -> list[str]:
    return re.findall(r"@[^\s@]+", line)


def _priority_from_tags(tags: Sequence[str]) -> str:
    for tag in reversed(tags):  # последний выигрывает: тег сценария перекрывает тег фичи
        name = tag[1:].lower()
        if name in PRIORITY_ALIASES:
            return PRIORITY_ALIASES[name]
    return "medium"


def _module_from_tags(tags: Sequence[str]) -> tuple[str, ...] | None:
    for tag in reversed(tags):
        if tag.lower().startswith("@module:"):
            parts = [p.strip() for p in tag[len("@module:"):].split("/") if p.strip()]
            if parts:
                return tuple(parts)
    return None


def _expected(line: str) -> str | None:
    lower = line.lower()
    for prefix in _EXPECTED_PREFIXES:
        if lower.startswith(prefix):
            return line[len(prefix):].strip() or None
    return None


def _substitute(text: str, mapping: dict[str, str]) -> str:
    return re.sub(r"<([^<>]+)>", lambda m: mapping.get(m.group(1).strip(), m.group(0)), text)


class GherkinParser:
    extensions = (".feature",)

    def parse(self, path: Path, text: str, rel_dir: tuple[str, ...]) -> list[ArtifactDraft]:
        lines = text.lstrip("\ufeff").splitlines()
        feature_name: str | None = None
        feature_tags: list[str] = []
        feature_desc: list[str] = []
        background: list[list[str]] = []  # [действие, ожидаемый результат]
        scenarios: list[dict] = []
        pending_tags: list[str] = []
        current: dict | None = None
        mode = "none"
        docstring: list[str] | None = None

        for raw in lines:
            stripped = raw.strip()
            if docstring is not None:
                if stripped == _DOCSTRING:
                    chunk = "\n".join(docstring).strip()
                    self._append_to_last_step(current, background, mode, chunk)
                    docstring = None
                else:
                    docstring.append(raw.rstrip())
                continue
            if not stripped or stripped.startswith("#"):
                continue
            if stripped.startswith("@"):
                pending_tags.extend(_tags(stripped))
                continue
            if stripped == _DOCSTRING:
                docstring = []
                continue

            matched = _match_keyword(stripped.lower())
            kind, prefix_len = matched if matched else (None, 0)
            rest = stripped[prefix_len:].strip() if matched else ""

            if kind == "feature":
                feature_name, feature_tags, mode = rest, list(pending_tags), "feature"
                pending_tags = []
            elif kind == "background":
                current, mode = None, "background"
            elif kind in ("scenario", "outline"):
                current = {"name": rest, "tags": list(pending_tags), "steps": [],
                           "notes": [], "outline": kind == "outline", "examples": []}
                scenarios.append(current)
                mode = "scenario"
                pending_tags = []
            elif kind == "examples":
                mode = "examples"
            elif stripped.startswith("|"):
                if mode == "examples" and current is not None:
                    cells = [c.strip() for c in stripped.strip("|").split("|")]
                    if any(cells):
                        current["examples"].append(cells)
                else:
                    self._append_to_last_step(current, background, mode, stripped)
            elif kind == "step":
                if current is not None:
                    current["steps"].append([stripped, ""])
                elif mode == "background":
                    background.append([stripped, ""])
            else:
                expected = _expected(stripped)
                if expected is not None:
                    self._set_expected(current, background, mode, expected)
                elif mode == "scenario" and current is not None:
                    current["notes"].append(stripped)
                elif mode in ("feature", "background"):
                    feature_desc.append(stripped)

        return self._finalize(path, rel_dir, feature_name, feature_tags,
                              feature_desc, background, scenarios)

    @staticmethod
    def _append_to_last_step(current, background, mode, chunk: str) -> None:
        holder = current["steps"] if current is not None and current["steps"] else (
            background if mode == "background" and background else None
        )
        if holder and chunk:
            holder[-1][0] = f"{holder[-1][0]}\n{chunk}"

    @staticmethod
    def _set_expected(current, background, mode, value: str) -> None:
        holder = current["steps"] if current is not None and current["steps"] else (
            background if mode == "background" and background else None
        )
        if holder:
            holder[-1][1] = value

    def _finalize(self, path, rel_dir, feature_name, feature_tags, feature_desc,
                  background, scenarios) -> list[ArtifactDraft]:
        if feature_name is None:
            raise DraftError(f"{path}: нет строки «Функциональность:» / «Feature:»")
        if not scenarios:
            raise DraftError(f"{path}: в фиче нет сценариев")
        description = "\n".join(feature_desc).strip() or None

        drafts: list[ArtifactDraft] = []
        for sc in scenarios:
            base_title = f"{feature_name} — {sc['name']}" if sc["name"] else feature_name
            tags = feature_tags + sc["tags"]
            module = _module_from_tags(tags) or tuple(rel_dir)
            notes = "\n".join(sc["notes"]).strip()
            full_desc = "\n\n".join(p for p in (description, notes) if p) or None
            all_steps = background + sc["steps"]
            if not all_steps:
                raise DraftError(f"{path}: сценарий «{sc['name']}» без шагов")

            def make(title: str, mapping: dict[str, str]) -> ArtifactDraft:
                draft = ArtifactDraft(
                    source=path,
                    artifact_type="test_case",
                    title=title,
                    module_path=module,
                    priority=_priority_from_tags(tags),
                    description=full_desc,
                    steps=[
                        Step(
                            action=_substitute(action, mapping),
                            expected_result=_substitute(expected, mapping) or None,
                        )
                        for action, expected in all_steps
                    ],
                )
                draft.validate()
                return draft

            if sc["outline"]:
                rows = sc["examples"]
                if len(rows) < 2:
                    raise DraftError(
                        f"{path}: Scenario Outline «{sc['name']}» без заполненных Examples"
                    )
                header = rows[0]
                for index, row in enumerate(rows[1:], 1):
                    mapping = dict(zip(header, row))
                    suffix = next((c for c in row if c.strip()), str(index))
                    drafts.append(make(_substitute(f"{base_title} [{suffix}]", mapping), mapping))
            else:
                drafts.append(make(base_title, {}))
        return drafts


