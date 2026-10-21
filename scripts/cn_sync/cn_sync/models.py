"""Доменные модели синхронизации: черновик артефакта и его части."""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

PRIORITIES = ("critical", "high", "medium", "low")
ARTIFACT_TYPES = ("test_case", "checklist")


class DraftError(ValueError):
    """Некорректный черновик: файл-источник не годится, ошибка уйдёт в отчёт."""


@dataclass
class Step:
    action: str
    expected_result: str | None = None


@dataclass
class ChecklistItem:
    content: str


@dataclass
class ArtifactDraft:
    """Один артефакт, выведенный из файла-источника (сценарий или чек-лист).

    module_path — цепочка имён модулей от корня проекта («Дизайн-система»,
    «Токены»); движок досоздаст недостающие узлы дерева.
    """

    source: Path
    artifact_type: str  # test_case | checklist
    title: str
    module_path: tuple[str, ...]
    priority: str = "medium"
    description: str | None = None
    steps: list[Step] = field(default_factory=list)
    items: list[ChecklistItem] = field(default_factory=list)

    def validate(self) -> None:
        where = str(self.source)
        if self.artifact_type not in ARTIFACT_TYPES:
            raise DraftError(f"{where}: неизвестный тип артефакта {self.artifact_type!r}")
        title = self.title.strip()
        if not 1 <= len(title) <= 500:
            raise DraftError(f"{where}: длина заголовка должна быть 1..500 (получено {len(title)})")
        if self.priority not in PRIORITIES:
            raise DraftError(f"{where}: недопустимый приоритет {self.priority!r}")
        if not self.module_path:
            raise DraftError(f"{where}: не задан модуль (путь папок или @module:)")
        for name in self.module_path:
            if not 1 <= len(name.strip()) <= 200:
                raise DraftError(f"{where}: недопустимое имя модуля {name!r}")
        if self.artifact_type == "test_case":
            for step in self.steps:
                if not 1 <= len(step.action.strip()) <= 5000:
                    raise DraftError(f"{where}: длина действия шага должна быть 1..5000")
                if step.expected_result and len(step.expected_result) > 5000:
                    raise DraftError(f"{where}: ожидаемый результат длиннее 5000 символов")
        else:
            if not self.items:
                raise DraftError(f"{where}: чек-лист без пунктов")
            for item in self.items:
                if not 1 <= len(item.content.strip()) <= 2000:
                    raise DraftError(f"{where}: недопустимая длина пункта чек-листа")
