"""Сценарии движка на FakeClient: создание, идемпотентность, конфликты."""
from __future__ import annotations

import unittest
from pathlib import Path

from cn_sync.engine import SyncEngine
from cn_sync.models import ArtifactDraft, ChecklistItem, Step

from .fake_client import FakeClient

RUN = dict(client_name="CaseNest", project_name="TMS",
           admin_email="admin@casenest.local", bot_email="sync-bot@casenest.local")


def draft_case(**overrides) -> ArtifactDraft:
    fields = dict(
        source=Path("qa/artifacts/модуль/кейс.feature"),
        artifact_type="test_case",
        title="Кейс",
        module_path=("Модуль",),
        priority="medium",
        steps=[Step("Когда открыл приложение", "Видна форма")],
    )
    fields.update(overrides)
    return ArtifactDraft(**fields)


def draft_list(**overrides) -> ArtifactDraft:
    fields = dict(
        source=Path("qa/artifacts/модуль/чек.md"),
        artifact_type="checklist",
        title="Чек-лист",
        module_path=("Модуль",),
        priority="low",
        items=[ChecklistItem("Пункт один"), ChecklistItem("Пункт два")],
    )
    fields.update(overrides)
    return ArtifactDraft(**fields)


class EngineScenarios(unittest.TestCase):
    def test_new_client_project_modules_and_admin(self):
        fake = FakeClient()
        report = SyncEngine(fake).run(
            [draft_case(module_path=("Дизайн-система", "Токены")), draft_list()], **RUN)

        self.assertEqual(report.counts, {"created": 2})
        self.assertEqual([c["name"] for c in fake.clients], ["CaseNest"])
        self.assertEqual([p["name"] for p in fake.projects], ["TMS"])
        # новое дерево: Дизайн-система → Токены + плоский «Модуль»
        names = {(m["name"], m["parent_module_id"]) for m in fake.modules}
        self.assertEqual(
            names,
            {("Дизайн-система", None), ("Токены", "module-1"), ("Модуль", None)},
        )
        # создателю-боту админ не положен — выдаём человеку
        self.assertIn({"client_id": "client-1", "user_id": "admin-1", "role": "admin"},
                      fake.members)
        self.assertEqual(fake.artifacts[0]["created_by"], "bot-1")
        self.assertEqual([s["action"] for s in fake.steps], ["Когда открыл приложение"])
        self.assertEqual(len(fake.items), 2)

    def test_rerun_is_read_only(self):
        fake = FakeClient()
        drafts = [draft_case(), draft_list()]
        SyncEngine(fake).run(drafts, **RUN)
        baseline = len(fake.calls)

        report = SyncEngine(fake).run(drafts, **RUN)
        self.assertEqual(report.counts, {"skipped": 2})
        self.assertEqual(len(fake.calls), baseline)  # ни одной мутации

    def test_change_updates_in_place(self):
        fake = FakeClient()
        SyncEngine(fake).run([draft_case()], **RUN)

        changed = draft_case(priority="critical",
                             steps=[Step("Когда нажал кнопку", None)])
        report = SyncEngine(fake).run([changed], **RUN)

        self.assertEqual(report.counts, {"updated": 1})
        self.assertEqual(fake.artifacts[0]["priority"], "critical")
        self.assertEqual([s["action"] for s in fake.steps], ["Когда нажал кнопку"])

    def test_duplicate_titles_conflict(self):
        fake = FakeClient()
        report = SyncEngine(fake).run(
            [draft_case(), draft_case(source=Path("qa/artifacts/другой.feature"))], **RUN)

        self.assertEqual(report.counts, {"created": 1, "conflict": 1})
        self.assertEqual(len(fake.artifacts), 1)
        self.assertTrue(report.has_failures)

    def test_dry_run_mutates_nothing(self):
        fake = FakeClient()
        report = SyncEngine(fake, dry_run=True).run([draft_case()], **RUN)

        self.assertEqual(report.counts, {"would_create": 1})
        self.assertEqual(fake.calls, [])
        self.assertEqual(fake.clients, [])
        self.assertFalse(report.has_failures)

    def test_existing_client_not_touched_by_admin_grant(self):
        fake = FakeClient(
            clients=[{"id": "c1", "name": "CaseNest"}],
            projects=[{"id": "p1", "client_id": "c1", "name": "TMS"}],
        )
        report = SyncEngine(fake).run([draft_case()], **RUN)

        self.assertEqual(report.counts, {"created": 1})
        self.assertEqual(fake.members, [])  # доступы раздаёт админ через UI

    def test_artifact_error_does_not_stop_pipeline(self):
        fake = FakeClient()
        engine = SyncEngine(fake)

        original = fake.create_artifact

        def flaky(payload):
            if payload["title"] == "Кейс":
                raise RuntimeError("постгрест подавился")
            return original(payload)

        fake.create_artifact = flaky
        report = engine.run([draft_case(), draft_list()], **RUN)

        self.assertEqual(report.counts, {"failed": 1, "created": 1})
        self.assertTrue(any(e.detail == "постгрест подавился" for e in report.entries))


if __name__ == "__main__":
    unittest.main()
