"""Движок идемпотентной синхронизации черновиков в CaseNest.

Модель: CaseNest — источник истины, локальных state-файлов нет. Перед записью
движок выкачивает текущее состояние проекта (модули, артефакты, шаги/пункты),
считает отпечатки (fingerprint) и применяет минимальный набор операций:
создать отсутствующее, обновить изменившееся, не трогать совпадающее.
Повторный запуск на тех же файлах не делает ни одной записи.

Идентичность артефакта: (модуль, тип, нормализованный заголовок).
"""
from __future__ import annotations

from dataclasses import dataclass, field

from .fingerprint import db_digest, draft_digest
from .models import ArtifactDraft

CREATED = "created"
UPDATED = "updated"
SKIPPED = "skipped"
FAILED = "failed"
CONFLICT = "conflict"
WOULD_CREATE = "would_create"
WOULD_UPDATE = "would_update"


def _norm(text: str) -> str:
    return " ".join(text.split()).casefold()


@dataclass
class SyncEntry:
    status: str
    title: str
    module: str  # путь модулей через «/»
    source: str = ""
    detail: str = ""


@dataclass
class SyncReport:
    entries: list[SyncEntry] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)

    @property
    def counts(self) -> dict[str, int]:
        counts: dict[str, int] = {}
        for entry in self.entries:
            counts[entry.status] = counts.get(entry.status, 0) + 1
        return counts

    @property
    def has_failures(self) -> bool:
        counts = self.counts
        return bool(counts.get(FAILED) or counts.get(CONFLICT))


class SyncEngine:
    def __init__(self, client, dry_run: bool = False):
        self.client = client
        self.dry_run = dry_run
        self._project_id: str | None = None

    def run(self, drafts: list[ArtifactDraft], *, client_name: str, project_name: str,
            admin_email: str, bot_email: str) -> SyncReport:
        report = SyncReport()
        self._project_id = None

        bot = self.client.profile_by_email(bot_email)
        bot_id = bot["id"] if bot else None
        if bot_id is None:
            report.warnings.append(
                f"бот {bot_email} не найден в profiles — артефакты будут без автора "
                f"(запусти scripts/provision_sync_bot.sql на стенде)"
            )

        # Клиент: находим или создаём. Боту-создателю триггер админа не выдаст
        # (нет auth.uid()) — доступ даём человеку из CASENEST_CLIENT_ADMIN_EMAIL.
        matches = self.client.find_clients(client_name)
        if len(matches) > 1:
            report.warnings.append(
                f"в CaseNest несколько клиентов «{client_name}» — работает первый; "
                f"переименуй дубликаты"
            )
        if matches:
            client_id = matches[0]["id"]
        elif self.dry_run:
            report.warnings.append(
                f"dry-run: клиент «{client_name}» не найден — при реальном запуске будет "
                f"создан (админ: {admin_email}), все артефакты будут созданы"
            )
            for draft in drafts:
                report.entries.append(SyncEntry(
                    WOULD_CREATE, draft.title, "/".join(draft.module_path), str(draft.source)))
            return report
        else:
            client_id = self.client.create_client(client_name)["id"]
            self._grant_admin(report, client_id, admin_email)
            report.warnings.append(f"создан клиент «{client_name}»")

        projects = self.client.find_projects(client_id, project_name)
        if projects:
            self._project_id = projects[0]["id"]
        elif self.dry_run:
            report.warnings.append(f"dry-run: проект «{project_name}» будет создан")
        else:
            self._project_id = self.client.create_project(client_id, project_name)["id"]
            report.warnings.append(f"создан проект «{project_name}»")

        # Дерево модулей: существующее + досоздание недостающих уровней
        children: dict[str | None, list[dict]] = {}
        for row in (self.client.list_modules(self._project_id) if self._project_id else []):
            children.setdefault(row["parent_module_id"], []).append(row)
        module_cache: dict[tuple[str, ...], str | None] = {}
        for draft in drafts:
            self._ensure_module(report, children, module_cache, draft.module_path)

        module_ids = sorted({mid for mid in module_cache.values() if mid})
        artifacts = self.client.list_artifacts(module_ids) if module_ids else []
        artifact_ids = [row["id"] for row in artifacts]
        steps_by: dict[str, list[dict]] = {}
        for row in self.client.list_steps(artifact_ids):
            steps_by.setdefault(row["artifact_id"], []).append(row)
        items_by: dict[str, list[dict]] = {}
        for row in self.client.list_checklist_items(artifact_ids):
            items_by.setdefault(row["artifact_id"], []).append(row)

        existing: dict[tuple, dict] = {}
        for row in artifacts:
            key = (row["module_id"], row["type"], _norm(row["title"]))
            if key in existing:
                report.warnings.append(
                    f"дубликат артефакта «{row['title']}» в модуле — обновлён будет первый"
                )
                continue
            existing[key] = row

        seen: set[tuple] = set()
        for draft in drafts:
            module_id = module_cache.get(draft.module_path)
            key = (module_id, draft.artifact_type, _norm(draft.title))
            label = "/".join(draft.module_path)
            source = str(draft.source)
            if module_id is None:
                if self.dry_run:
                    report.entries.append(SyncEntry(WOULD_CREATE, draft.title, label, source))
                else:
                    report.entries.append(SyncEntry(FAILED, draft.title, label, source,
                                                    "модуль не разрешён"))
                continue
            if key in seen:
                report.entries.append(SyncEntry(CONFLICT, draft.title, label, source,
                                                "дубль заголовка в одном модуле"))
                continue
            seen.add(key)
            row = existing.get(key)
            try:
                if row is None:
                    self._create(report, draft, module_id, bot_id)
                else:
                    self._update_or_skip(report, draft, row,
                                         steps_by.get(row["id"], []),
                                         items_by.get(row["id"], []))
            except Exception as error:  # ошибка одного артефакта не роняет пайплайн
                report.entries.append(SyncEntry(FAILED, draft.title, label, source, str(error)))
        return report

    def _ensure_module(self, report: SyncReport, children: dict, cache: dict,
                       path: tuple[str, ...]) -> None:
        """Гарантирует цепочку модулей; cache: путь → id (None в dry-run)."""
        parent_id: str | None = None
        for index, name in enumerate(path):
            key = path[: index + 1]
            if key in cache:
                parent_id = cache[key]
            else:
                found = next(
                    (row for row in children.get(parent_id, [])
                     if _norm(row["name"]) == _norm(name)),
                    None,
                )
                if found is not None:
                    module_id: str | None = found["id"]
                elif self.dry_run:
                    report.warnings.append(f"dry-run: будет создан модуль «{'/'.join(key)}»")
                    module_id = None
                else:
                    siblings = children.get(parent_id, [])
                    position = max((row["position"] for row in siblings), default=-10) + 10
                    created = self.client.create_module(
                        self._project_id, parent_id, name, position)
                    module_id = created["id"]
                    children.setdefault(parent_id, []).append(created)
                    report.warnings.append(f"создан модуль «{'/'.join(key)}»")
                cache[key] = module_id
                parent_id = module_id
            if parent_id is None:  # dry-run оборвал цепочку — глубже не идём
                break

    def _grant_admin(self, report: SyncReport, client_id: str, admin_email: str) -> None:
        profile = self.client.profile_by_email(admin_email)
        if profile is None:
            report.warnings.append(
                f"админ {admin_email} не найден в profiles — выдай доступ вручную в UI"
            )
            return
        self.client.add_client_member(client_id, profile["id"], "admin")
        report.warnings.append(f"{admin_email} назначен админом нового клиента")

    def _child_rows(self, draft: ArtifactDraft, artifact_id: str) -> tuple[list[dict], list[dict]]:
        steps = [
            {
                "artifact_id": artifact_id,
                "position": index,
                "action": step.action.strip(),
                # PostgREST требует одинаковый набор ключей во всех строках батча,
                # поэтому expected_result присутствует всегда (null, если не задан).
                "expected_result": step.expected_result.strip() if step.expected_result else None,
            }
            for index, step in enumerate(draft.steps)
        ]
        items = [
            {"artifact_id": artifact_id, "position": index, "content": item.content.strip()}
            for index, item in enumerate(draft.items)
        ]
        return steps, items

    def _create(self, report: SyncReport, draft: ArtifactDraft,
                module_id: str, bot_id: str | None) -> None:
        if self.dry_run:
            report.entries.append(SyncEntry(
                WOULD_CREATE, draft.title, "/".join(draft.module_path), str(draft.source)))
            return
        payload: dict = {
            "module_id": module_id,
            "type": draft.artifact_type,
            "title": draft.title.strip(),
            "priority": draft.priority,
        }
        if draft.description:
            payload["description"] = draft.description
        if bot_id:
            payload["created_by"] = bot_id
        row = self.client.create_artifact(payload)
        steps, items = self._child_rows(draft, row["id"])
        self.client.create_steps(steps)
        self.client.create_checklist_items(items)
        report.entries.append(SyncEntry(
            CREATED, draft.title, "/".join(draft.module_path), str(draft.source)))

    def _update_or_skip(self, report: SyncReport, draft: ArtifactDraft, row: dict,
                        steps: list[dict], items: list[dict]) -> None:
        label = "/".join(draft.module_path)
        source = str(draft.source)
        if draft_digest(draft) == db_digest(row, steps, items):
            report.entries.append(SyncEntry(SKIPPED, draft.title, label, source))
            return
        if self.dry_run:
            report.entries.append(SyncEntry(WOULD_UPDATE, draft.title, label, source))
            return
        self.client.update_artifact(row["id"], {
            "title": draft.title.strip(),
            "description": draft.description,
            "priority": draft.priority,
        })
        new_steps, new_items = self._child_rows(draft, row["id"])
        if draft.artifact_type == "test_case":
            self.client.delete_steps(row["id"])
            self.client.create_steps(new_steps)
        else:
            self.client.delete_checklist_items(row["id"])
            self.client.create_checklist_items(new_items)
        report.entries.append(SyncEntry(UPDATED, draft.title, label, source))


