"""Отпечатки: черновик и серверная запись с одинаковым содержимым дают один sha256."""
from __future__ import annotations

import unittest
from pathlib import Path

from cn_sync.fingerprint import db_digest, digest, draft_digest
from cn_sync.models import ArtifactDraft, ChecklistItem, Step


def draft(**overrides) -> ArtifactDraft:
    fields = dict(
        source=Path("f.feature"),
        artifact_type="test_case",
        title="  Кейс  ",
        module_path=("Модуль",),
        priority="high",
        description="Описание",
        steps=[Step("Действие", " Результат ")],
    )
    fields.update(overrides)
    return ArtifactDraft(**fields)


class FingerprintTest(unittest.TestCase):
    def test_draft_matches_db(self):
        row = {"type": "test_case", "title": "Кейс",
               "description": "Описание", "priority": "high"}
        steps = [{"action": "Действие", "expected_result": "Результат", "position": 0}]

        self.assertEqual(draft_digest(draft()), db_digest(row, steps, []))

    def test_positions_and_ids_do_not_matter(self):
        row = {"id": "x", "type": "test_case", "title": "Кейс",
               "description": "Описание", "priority": "high", "created_by": "bot"}
        steps = [{"action": "Действие", "expected_result": "Результат", "position": 99}]

        self.assertEqual(draft_digest(draft()), db_digest(row, steps, []))

    def test_any_content_change_breaks_digest(self):
        row = {"type": "test_case", "title": "Кейс",
               "description": "Описание", "priority": "high"}
        steps = [{"action": "Другое действие", "expected_result": "Результат"}]

        self.assertNotEqual(draft_digest(draft()), db_digest(row, steps, []))
        self.assertNotEqual(draft_digest(draft()), draft_digest(draft(priority="low")))

    def test_checklist_items_fingerprint(self):
        row = {"type": "checklist", "title": "Лист", "description": None, "priority": "low"}
        items = [{"content": "Пункт", "position": 3}]
        draft_list = draft(artifact_type="checklist", title="Лист", priority="low",
                           description=None, steps=[], items=[ChecklistItem(" Пункт ")])

        self.assertEqual(draft_digest(draft_list), db_digest(row, [], items))

    def test_digest_is_stable_and_hex(self):
        payload = {"b": 2, "a": [{"x": "й"}]}
        self.assertEqual(digest(payload), digest({"a": [{"x": "й"}], "b": 2}))
        self.assertRegex(digest(payload), r"^[0-9a-f]{64}$")


if __name__ == "__main__":
    unittest.main()
