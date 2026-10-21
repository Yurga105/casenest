"""Консольный и JSON-отчёты синхронизации."""
from __future__ import annotations

import json
from dataclasses import asdict
from pathlib import Path

from .engine import SyncReport

_STATUS_ICONS = {
    "created": "[+]",
    "updated": "[~]",
    "skipped": "[=]",
    "failed": "[!]",
    "conflict": "[?]",
    "would_create": "(+)",
    "would_update": "(~)",
}
_ORDER = ("would_create", "would_update", "created", "updated",
          "skipped", "conflict", "failed")


def print_report(report: SyncReport, verbose: bool = False) -> None:
    counts = report.counts
    parts = [f"{name}: {counts[name]}" for name in _ORDER if name in counts]
    print("Итог:  " + ("  ".join(parts) if parts else "нечего синхронизировать"))
    for warning in report.warnings:
        print(f"  (!) {warning}")
    for entry in report.entries:
        if entry.status == "skipped" and not verbose:
            continue
        icon = _STATUS_ICONS.get(entry.status, "[?]")
        line = f"  {icon} {entry.module} :: {entry.title}"
        if entry.detail:
            line += f"  — {entry.detail}"
        print(line)


def write_json_report(report: SyncReport, path: Path) -> None:
    payload = {
        "counts": report.counts,
        "warnings": report.warnings,
        "entries": [asdict(entry) for entry in report.entries],
    }
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
