"""cn_sync — идемпотентная выгрузка тестовых артефактов репозитория в CaseNest.

Парсит Gherkin (.feature) и Markdown-чеклисты (.md), приводит их к черновикам
артефактов и синхронизирует с CaseNest через PostgREST (service_role-бот).

Запуск: python -m cn_sync sync --dry-run   (см. README.md)
"""

__version__ = "1.0.0"
