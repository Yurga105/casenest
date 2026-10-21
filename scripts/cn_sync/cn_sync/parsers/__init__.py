"""Реестр парсеров форматов файлов-источников.

Новый формат = класс с атрибутом extensions (кортеж суффиксов) и методом
parse(path, text, rel_dir) -> list[ArtifactDraft]; добавьте его в PARSERS —
коллектор и движок подхватят автоматически (см. README.md).
"""
from __future__ import annotations

from .gherkin import GherkinParser
from .md_checklist import MarkdownChecklistParser

PARSERS = (GherkinParser(), MarkdownChecklistParser())


def parser_for(suffix: str):
    for parser in PARSERS:
        if suffix.lower() in parser.extensions:
            return parser
    return None
