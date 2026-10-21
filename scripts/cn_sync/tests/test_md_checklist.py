"""Парсер Markdown-чеклистов: front-matter, тег в заголовке, ошибки."""
from __future__ import annotations

import unittest
from pathlib import Path

from cn_sync.models import DraftError
from cn_sync.parsers.md_checklist import MarkdownChecklistParser

PARSER = MarkdownChecklistParser()

FULL = """---
module: Дизайн-система/Токены
priority: high
description: Ежевейерный смоук токенов
---
# Смоук токенов

- [ ] Палитра загружается
- [x] Тёмная тема переключается
"""


class MarkdownChecklistTest(unittest.TestCase):
    def parse(self, text, rel_dir=()):
        return PARSER.parse(Path("test.md"), text, rel_dir)

    def test_front_matter_items_and_priority(self):
        drafts = self.parse(FULL)

        self.assertEqual(len(drafts), 1)
        draft = drafts[0]
        self.assertEqual(draft.artifact_type, "checklist")
        self.assertEqual(draft.title, "Смоук токенов")
        self.assertEqual(draft.module_path, ("Дизайн-система", "Токены"))
        self.assertEqual(draft.priority, "high")
        self.assertEqual(draft.description, "Ежевейерный смоук токенов")
        # галочка [x] не попадает в текст пункта
        self.assertEqual([i.content for i in draft.items],
                         ["Палитра загружается", "Тёмная тема переключается"])

    def test_tag_in_heading(self):
        drafts = self.parse("# Смоук стенда @critical\n\n- [ ] стенд поднят\n",
                            rel_dir=("E2E-стенд",))
        self.assertEqual(drafts[0].title, "Смоук стенда")
        self.assertEqual(drafts[0].priority, "critical")

    def test_module_from_folders_and_default_priority(self):
        drafts = self.parse("# Проверки\n\n- [ ] пункт\n", rel_dir=("Инфраструктура",))
        self.assertEqual(drafts[0].module_path, ("Инфраструктура",))
        self.assertEqual(drafts[0].priority, "medium")

    def test_no_items_is_error(self):
        with self.assertRaises(DraftError):
            self.parse("# Пустой список\n\nОбычный текст\n")

    def test_no_heading_is_error(self):
        with self.assertRaises(DraftError):
            self.parse("- [ ] пункт без заголовка\n")

    def test_regression_tag_alias(self):
        drafts = self.parse("# X @regression\n\n- [ ] пункт\n", rel_dir=("Регресс",))
        self.assertEqual(drafts[0].priority, "medium")


if __name__ == "__main__":
    unittest.main()
