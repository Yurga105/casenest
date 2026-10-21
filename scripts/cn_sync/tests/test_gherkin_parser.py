"""Парсер Gherkin: RU/EN ключевые слова, теги, фон, ожидаемые результаты, outline."""
from __future__ import annotations

import unittest
from pathlib import Path

from cn_sync.models import DraftError
from cn_sync.parsers.gherkin import GherkinParser

PARSER = GherkinParser()
FEATURE_RU = """# language: ru
@module:Дизайн-система/Токены
@critical
Функциональность: Дизайн-токены
  Как QA, я хочу проверять токены темы

  Предыстория:
    Допустим открыто приложение

  Сценарий: fromMap парсит JSON
    Когда загружаю палитру из JSON
    Тогда получаю объект палитры
    Ожидаемый результат: поля совпадают с JSON

  @high
  Сценарий: тёмная тема
    Когда переключаю тему
    Тогда цвета берутся из dark-ветки
"""

FEATURE_EN = """Feature: Export
  Scenario: CSV export
    Given a project with cases
    When I press Export
    Then a CSV file downloads
"""

OUTLINE = """Функциональность: Приоритеты
  Структура сценария: фильтр <приоритет>
    Когда открываю фильтр «<приоритет>»
    Примеры:
      | приоритет | цвет    |
      | critical  | красный |
      | high      | оранжевый |
"""


class GherkinParserTest(unittest.TestCase):
    def parse(self, text, rel_dir=()):
        return PARSER.parse(Path("test.feature"), text, rel_dir)

    def test_ru_feature_tags_and_background(self):
        drafts = self.parse(FEATURE_RU)

        self.assertEqual(len(drafts), 2)
        first, second = drafts
        self.assertEqual(first.title, "Дизайн-токены — fromMap парсит JSON")
        self.assertEqual(first.module_path, ("Дизайн-система", "Токены"))
        self.assertEqual(first.priority, "critical")  # тег фичи
        self.assertEqual(first.description, "Как QA, я хочу проверять токены темы")
        # фон приклеен первым шагом, действие хранит исходное ключевое слово
        self.assertEqual(
            [s.action for s in first.steps],
            ["Допустим открыто приложение", "Когда загружаю палитру из JSON",
             "Тогда получаю объект палитры"],
        )
        self.assertEqual(first.steps[2].expected_result, "поля совпадают с JSON")

    def test_scenario_tag_overrides_feature_tag(self):
        drafts = self.parse(FEATURE_RU)
        self.assertEqual(drafts[1].priority, "high")
        self.assertEqual(drafts[1].title, "Дизайн-токены — тёмная тема")

    def test_en_keywords_and_folder_module(self):
        drafts = self.parse(FEATURE_EN, rel_dir=("Импорт-экспорт",))

        self.assertEqual(len(drafts), 1)
        self.assertEqual(drafts[0].title, "Export — CSV export")
        self.assertEqual(drafts[0].module_path, ("Импорт-экспорт",))
        self.assertEqual(len(drafts[0].steps), 3)
        self.assertEqual(drafts[0].steps[0].action, "Given a project with cases")

    def test_outline_expansion(self):
        drafts = self.parse(OUTLINE, rel_dir=("Фильтры",))

        self.assertEqual(len(drafts), 2)
        self.assertEqual(drafts[0].title, "Приоритеты — фильтр critical [critical]")
        self.assertEqual(drafts[1].title, "Приоритеты — фильтр high [high]")
        self.assertEqual(drafts[1].steps[0].action, "Когда открываю фильтр «high»")

    def test_feature_without_scenarios_is_error(self):
        with self.assertRaises(DraftError):
            self.parse("Функциональность: Пустая\n  Текст без сценариев\n")

    def test_scenario_without_steps_is_error(self):
        with self.assertRaises(DraftError):
            self.parse("Функциональность: X\n  Сценарий: Пустой\n")

    def test_regressia_alias_maps_to_medium(self):
        text = "@regression\nФункциональность: X\n  Сценарий: Y\n    Когда шаг\n"
        drafts = self.parse(text, rel_dir=("Регресс",))
        self.assertEqual(drafts[0].priority, "medium")


if __name__ == "__main__":
    unittest.main()
