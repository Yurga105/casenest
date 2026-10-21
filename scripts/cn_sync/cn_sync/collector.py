"""Сбор файлов-источников и превращение их в черновики артефактов.

Обходит каталог артефактов (по умолчанию qa/artifacts), читает .feature/.md
(файлы и папки, начинающиеся с «.»/«_», игнорируются) и прогоняет через
зарегистрированные парсеры. Ошибки парсинга не роняют сбор — попадают в
ParseFailure и уезжают в отчёт.
"""
from __future__ import annotations

import subprocess
from dataclasses import dataclass
from pathlib import Path

from .models import ArtifactDraft, DraftError
from .parsers import parser_for

SUPPORTED_SUFFIXES = (".feature", ".md")


@dataclass
class ParseFailure:
    source: Path
    error: str


def _iter_sources(root: Path) -> list[tuple[Path, tuple[str, ...]]]:
    """[(файл, цепочка папок от root)] — отсортировано, детерминированно."""
    if not root.is_dir():
        raise FileNotFoundError(f"каталог артефактов не найден: {root}")
    found: list[tuple[Path, tuple[str, ...]]] = []
    for path in sorted(root.rglob("*")):
        if not path.is_file() or path.suffix.lower() not in SUPPORTED_SUFFIXES:
            continue
        rel = path.relative_to(root)
        if any(part.startswith((".", "_")) for part in rel.parts):
            continue
        found.append((path, tuple(rel.parts[:-1])))
    return found


def _git_root(start: Path) -> Path:
    result = subprocess.run(
        ["git", "-C", str(start.resolve()), "rev-parse", "--show-toplevel"],
        capture_output=True, text=True, encoding="utf-8", errors="replace", check=True,
    )
    return Path(result.stdout.strip())


def _changed_files(repo_root: Path, ref: str) -> set[str]:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "diff", "--name-only", ref],
        capture_output=True, text=True, encoding="utf-8", errors="replace", check=False,
    )
    if result.returncode != 0:
        raise RuntimeError(f"git diff --name-only {ref}: {result.stderr.strip()}")
    return {line.strip().replace("\\", "/") for line in result.stdout.splitlines() if line.strip()}


def collect_drafts(
    root: Path,
    changed_from: str | None = None,
    repo_root: Path | None = None,
) -> tuple[list[ArtifactDraft], list[ParseFailure]]:
    """Черновики из всех файлов root или только изменённых относительно git-ref.

    ``changed_from`` — ref для «git diff --name-only <ref>» (например,
    origin/main): в CI позволяет выгружать только артефакты затронутых фич.
    """
    sources = _iter_sources(root)
    if changed_from:
        repo = _git_root(repo_root or root)
        changed = _changed_files(repo, changed_from)
        sources = [
            (path, rel_dir)
            for path, rel_dir in sources
            if path.resolve().relative_to(repo).as_posix() in changed
        ]

    drafts: list[ArtifactDraft] = []
    failures: list[ParseFailure] = []
    for path, rel_dir in sources:
        parser = parser_for(path.suffix)
        if parser is None:  # на случай новых суффиксов без парсера
            failures.append(ParseFailure(path, f"нет парсера для {path.suffix}"))
            continue
        try:
            text = path.read_text(encoding="utf-8-sig")
            drafts.extend(parser.parse(path, text, rel_dir))
        except DraftError as error:
            failures.append(ParseFailure(source=path, error=str(error)))
        except OSError as error:
            failures.append(ParseFailure(source=path, error=f"не удалось прочитать: {error}"))
    return drafts, failures
