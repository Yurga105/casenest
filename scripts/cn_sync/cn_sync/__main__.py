"""CLI cn_sync.

Примеры:
    python -m cn_sync sync --dry-run
    python -m cn_sync sync --report-json sync-report.json
    python -m cn_sync sync --changed-from origin/main

Коды возврата: 0 — пайплайн дошёл до конца (включая ошибки отдельных
артефактов — см. отчёт); 2 — конфигурация или связь со стендом.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from .casenest_client import CasenestClient, CasenestError
from .collector import collect_drafts
from .config import Config, ConfigError, find_repo_root
from .engine import FAILED, SyncEngine, SyncEntry
from .reporters import print_report, write_json_report


def _build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="cn_sync",
        description="Идемпотентная выгрузка тестовых артефактов в CaseNest",
    )
    sub = parser.add_subparsers(dest="command", required=True)
    sync = sub.add_parser("sync", help="выгрузить артефакты в CaseNest")
    sync.add_argument("--root", default=None,
                      help="каталог артефактов (по умолчанию qa/artifacts репозитория)")
    sync.add_argument("--client", default=None, help="имя клиента (по умолчанию CASENEST_CLIENT)")
    sync.add_argument("--project", default=None, help="имя проекта (по умолчанию CASENEST_PROJECT)")
    sync.add_argument("--changed-from", default=None, metavar="REF",
                      help="синхронизировать только файлы, изменённые относительно git-REF")
    sync.add_argument("--dry-run", action="store_true", help="показать план без записи")
    sync.add_argument("--report-json", default=None, help="путь для JSON-отчёта")
    sync.add_argument("--verbose", "-v", action="store_true", help="печатать и не изменённые")
    return parser


def main(argv: list[str] | None = None) -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")

    args = _build_parser().parse_args(argv)
    overrides = {
        key: value
        for key, value in (("CASENEST_CLIENT", args.client),
                           ("CASENEST_PROJECT", args.project))
        if value
    }

    try:
        config = Config.load(overrides)
        root = Path(args.root) if args.root else find_repo_root() / "qa" / "artifacts"
        drafts, failures = collect_drafts(root, changed_from=args.changed_from)

        client = CasenestClient(config.base_url, config.service_key, timeout=config.timeout)
        client.ping()

        engine = SyncEngine(client, dry_run=args.dry_run)
        report = engine.run(
            drafts,
            client_name=config.client_name,
            project_name=config.project_name,
            admin_email=config.admin_email,
            bot_email=config.bot_email,
        )
        for failure in failures:
            report.entries.append(SyncEntry(
                FAILED, failure.source.name, str(failure.source.parent),
                str(failure.source), failure.error))

        print(f"CaseNest {config.base_url} · клиент «{config.client_name}» · "
              f"проект «{config.project_name}»" + (" · DRY-RUN" if args.dry_run else ""))
        print(f"Черновиков: {len(drafts)} · файлов с ошибками парсинга: {len(failures)}")
        print_report(report, verbose=args.verbose)

        if args.report_json:
            write_json_report(report, Path(args.report_json))
            print(f"JSON-отчёт: {args.report_json}")
        return 0
    except (ConfigError, CasenestError, FileNotFoundError, RuntimeError) as error:
        print(f"ОШИБКА: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
