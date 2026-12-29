# Living Forest
Android-first, офлайн-приложение концентрации с живым геометрическим Low Poly лесом (Godot 4.4.1, GDScript, Kotlin-плагин Android).
Репозиторий: `https://github.com/AlexanderB527/Living-Forest` (public). Реализованы этапы 001–007 и доработки v0.2–v0.4: автообновление APK; единый реальный лес из `ForestState` на главной и в «Мой лес» (без showcase/«Демо-участок», пустой старт — природный участок с детерминированным прудом ring1); тестовая длительность 1 мин (чип «1 мин · тест» на главной и кнопка в настройках; тестовая сессия высаживает 1 взрослое дерево выбранного вида, обычные сессии R01/R02 без изменений); все 9 пород деревьев (`pine, spruce, oak, birch, maple, willow, larch, rowan, cherry`) с 3D-моделями. Исходники и воспроизводимая локальная сборка в репозитории, готовый debug APK публикуется в GitHub Releases (текущий релиз — `v0.4.0`, см. `docs/RELEASES.md` и `CHANGELOG.md`).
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
- docs/ANDROID_EXPORT.md — параметры Android-сборки, требования и команды сборки/smoke test.
- reports/001-foundation.md, reports/002-focus.md, reports/003-visual.md, reports/007-stabilization.md — отчёты этапов (реализация 001–007, финальный APK и матрица приёмки в `reports/tests-acceptance-matrix.md`; устройство-зависимые проверки требуют реального Android).
- CHANGELOG.md — журнал изменений проекта.
- docs/RELEASES.md — правила версионирования APK, теги/Release и проверка сборки.
- docs/STAGE_008_TEST_SPECIES.md — контракт тестовой длительности 1 мин и 9 пород деревьев; reports/tests-stage008.md — приёмочные тесты этапа 008.
- docs/STAGE_009_FOREST_SYNC.md — контракт ForestSync (единый реальный лес, тестовое взрослое дерево, пруд ring1); reports/tests-stage009.md — приёмочные тесты этапа 009.
