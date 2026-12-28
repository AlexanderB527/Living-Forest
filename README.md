# Living Forest — пакет передачи в разработку
Дата фиксации: 28.12.2026. Состояние: спецификация, не исходный код APK.
Android-first, офлайн-приложение концентрации с живым геометрическим Low Poly лесом.
## Как использовать
1. Разместить эту папку в отдельном Git-репозитории, открыть её в OpenCode.
2. Прочитать AGENTS.md, docs/DECISIONS.md, docs/PRODUCT_SPEC.md, docs/VISUAL_DESIGN_SPEC.md и оригиналы в references/.
3. Начать с tasks/001-foundation.md, затем следовать docs/IMPLEMENTATION_PLAN.md.
4. После этапа получить отчёт, дифф, результаты тестов и артефакт APK там, где он предусмотрен.
5. Не считать MVP готовым до выполнения обязательных приёмочных испытаний.
## Структура
- docs/PRODUCT_SPEC.md — требования и сценарии.
- docs/VISUAL_DESIGN_SPEC.md — дизайн и приоритет согласованных решений над картинками.
- docs/ARCHITECTURE.md — границы модулей, данные, таймер, Android.
- docs/ASSET_CATALOG.md — каталог растений, животных, анимаций.
- docs/DECISIONS.md — журнал утверждённых решений и открытых параметров.
- docs/IMPLEMENTATION_PLAN.md — последовательность вертикальных срезов.
- docs/ACCEPTANCE_TESTS.md — проверяемые критерии, не выполненные тесты.
- docs/BACKLOG.md — исключённое из MVP.
- references/ — два исходных визуальных ориентира.
- tasks/001-foundation.md — стартовое задание для агента.
- tools/run-opencode.ps1 — шаблон запуска агента с явной моделью.
- docs/OPENCODE_HANDOFF.md — схема передачи задач, лимиты, команды.
