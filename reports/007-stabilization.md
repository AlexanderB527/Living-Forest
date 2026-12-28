# Отчёт по этапу 007 — Stabilization / итоговая поставка

Дата: 2026-12-28
Статус: **исходники и финальный debug APK собраны, headless-приёмка и сборка проходят; устройство-зависимые проверки (реальный Android/Vulkan, SAF picker, upgrade/reboot/airplane, P01/P02, фактическая доставка уведомления через 15+ мин/Doze) остаются PARTIAL/BLOCKED** — устройство не подключено, эмулятор ограничен T10.

## Обновление v0.2.0 — автообновление APK (2026-12-29)

- `versionName=0.2.0`, `versionCode=2`; package и debug-ключ подписи не менялись, поэтому установка поверх v0.1.0 сохраняет данные (без удаления).
- `src/controllers/update_controller.gd`: автопроверка `https://api.github.com/repos/AlexanderB527/Living-Forest/releases/latest` при запуске (SemVer), выбор APK-ассета, скачивание в `user://updates/`, проверка размера и SHA-256 из `digest` релиза, установка через системный установщик; состояния/ошибки для UI.
- Android plugin v2: `canRequestPackageInstalls`, `openInstallPermissionSettings`, `installUpdate` (Godot `FileProvider`, `ACTION_VIEW`, `REQUEST_INSTALL_PACKAGES`/`INTERNET`), `AndroidBridge` обёртки; UI: секция «Обновления» в настройках + баннер «Обновить · vX.Y.Z» на главной.
- Проверки: unit **164 897 PASS** (включая `tests/unit/test_update_controller.gd`), smoke PASS, UI 104 PASS, diorama 84 PASS, stats/settings 165 PASS, acceptance **45 PASS / 0 FAIL / 3 BLOCKED** (O01 обновлён: сеть/установка только для автообновления).
- Итоговый APK v0.2.0: `living-forest-debug.apk`, **168 803 357 Б**, SHA-256 `062DA0BC3F1582AD7FDC4B93DDF8A3A2118E48307654F67D28D9EBC1C58536B9`, debug v2, сертификат `7ec1c73f…`, permissions `POST_NOTIFICATIONS` + `SCHEDULE_EXACT_ALARM` + `INTERNET` + `REQUEST_INSTALL_PACKAGES`.
- Не проверено на устройстве: полный цикл скачивания/установки через системный установщик, сохранение данных при обновлении v0.1.0→v0.2.0 (проверяется на реальном телефоне; для перехода с v0.1.0 один раз нужна ручная установка v0.2.0). Репозиторий/Release v0.2.0 — public.

## Что реализовано (этапы 001–007)

- **001 Foundation**: Godot 4.4.1 проект (портрет 720×1280, mobile/Vulkan), структура модулей, Android preset, smoke test, локальный тулчейн в `.tools` (D:): Godot 4.4.1 + templates, Temurin JDK 17, Android SDK (platform-tools 37.0.3, build-tools 34.0.0, platform android-34, cmdline-tools 24.0, NDK 23.2.8568313, CMake 3.10.2.4988404), эмулятор 37.3.10 + system image android-34 + AVD `living_forest_api34`, Gradle-кэш; глобальные настройки не изменялись.
- **002 Focus Engine**: доменное ядро (FSM `idle/focusing/completed/cancelled/resting/rest_finished`, RewardPolicy R01@1, TimePolicy UTC+mono/reanchor/clock_anomaly), атомарный JSON SaveStore с checksum, `.bak` после первой записи и quarantine, ForestRepository с идемпотентными коммитами, UI фокуса/отмены/отдыха/главного, Android plugin v2 + Gradle (`POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, канал `focus_timer`, receiver `FocusAlarmReceiver`), lifecycle/reconcile.
- **003 Visual baseline**: процедурная low-poly диорама 8×8 со срезом почвы/дёрна, сосна/дуб/берёза (3 варианта каждой) + саженцы, камни/трава, тёплый постоянный свет + ambient + мягкие тени, ортографическая iso-камера с auto-fit, showcase/earned разделение, «Мой лес» без оверлея; V02 PASS, V01 с принятым ограничением по высоте проекции плиты.
- **004 Forest & Vegetation**: ForestConfig/Hash/Field/Growth/Undergrowth, кольца/чанки 4×4, клетка 0.5, min distance 1.1, вода/скалы/уклон, миграция generator_version 1→2 без перегенерации старых деревьев; визуал ForestView/ChunkMesher/TreeMeshLibrary/UndergrowthMesher/ForestBatches (MultiMesh ≤18 батчей деревьев, земля LOD0/1, вода, скалы, подлесок); 1000 деревьев: 14 draw calls/≈69.9k tris (бюджет 35/180k).
- **005 Wildlife**: 13 видов WildlifeConfig (пороги R03 + среда), Habitat/State/Pathfinder (A* 0.5 м, лимит узлов)/Fsm/Simulator/Controller, chase/flee без гибели и cooldown, ограниченный офлайн-пересчёт 40/60/80 шагов, лимиты saver/balanced/high 10/24/40; визуал WildlifeView/AnimalShapes (13 видов: rabbit 120, fox 158, deer 192/144, каталог ≤300 tris)/AnimalAnimator/AnimalVisual; 24 агента: 72 draw calls/3760 tris (бюджет 160/20k).
- **006 UI/Statistics**: StatisticsController на истории (без независимых счётчиков), CalendarMath (день/неделя/месяц по UTC+offset, фиксированный offset — DST-ограничение задокументировано), категории create/rename/archive (старые сессии не ломаются), дневная цель 0..1440 без штрафов, экран статистики (периоды, суммарные минуты, сессии/деревья/отмены, график активности, фильтры категорий/статуса, история), настройки (пресеты интервалов 15/5–90/20, вид по умолчанию, категории/цель, уведомления, профиль saver/balanced/high, backup).
- **007 Stabilization**: BackupCodec (формат `living-forest-backup`, schema v1, SHA-256 канонического payload, лимиты 32 МБ/100k сессий/50k деревьев/500 категорий/2k агентов/глубина 16, строгий JSON-сканер, проверка ссылок/диапазонов/дублей/версий/чексум/метаданных), BackupController (экспорт только вне focusing, предпросмотр импорта, pre_import snapshot ≤3, атомарная замена/reload, отказ при активной сессии, SAF через AndroidBridge), Kotlin plugin v2 SAF (`ACTION_CREATE_DOCUMENT`/`ACTION_OPEN_DOCUMENT`, 32 МБ guard, без storage-разрешений), UI backup/категорий/цели/профилей, синхронизация wildlife/statistics/diorama после импорта; PerformanceProfile; `ASSET_CATALOG.md` с процедурными ассетами и лицензиями.
- **Финальная доработка v0.1.0 (2026-12-29)**: 2D-спрайты `SaplingGrowth` в UI заменены реальным 3D-превью `src/presentation/tree_preview_3d.gd` (`SubViewport` + ортокамера + меши `SpeciesShapes`) в карточках пород на главной, на экране фокуса (рост/увядание) и на экране завершения; в showcase-диораму добавлен статичный 3D-пруд (`DioramaBuilder.add_pond`, палитра воды `LFPalette.WATER_*`, без анимации/водопадов). `src/presentation/sapling_growth.gd` больше не используется в UI и оставлен только для dev-probe (`tests/dev_ui/probe_draw.gd`)/истории. Разрешения/подпись/`versionCode` не менялись.

## Финальные артефакты и проверки

| Проверка | Команда | Результат |
|---|---|---|
| Unit-тесты (core/data/controllers + visual suite) | Godot `--headless --path . --script res://tests/unit/run_core_tests.gd` | **UNIT PASS: 164886 checks** (этапы 002/004/005/006/007; ~53 c) |
| Полная headless-приёмка | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1` | **45 PASS, 0 FAIL, 3 BLOCKED** (BLOCKED: F07-android, F10-android в headless + D01-device), exit 2; стадии 002:17/2, 004:9, 005:6, 006:5, 007:8 PASS |
| UI flow | Godot `--headless --path . --script res://tests/dev_ui/test_ui_flow.gd` | **104 PASS** |
| Diorama | Godot `--headless --path . --script res://tests/dev_ui/test_diorama.gd` | **84 PASS** |
| Stats/settings/backup UI | Godot `--headless --path . --script res://tests/dev_ui/test_stats_settings.gd` | **165 PASS** |
| Smoke test | Godot `--headless --path . --script res://tests/smoke_test.gd` | **SMOKE PASS** |
| CheckOnly | `build-android.ps1 -CheckOnly` | **OK** (локальные Godot/JDK/SDK/templates, эмулятор опционален) |
| Gradle-сборка debug APK | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` | **PASS**, exit 0 (~84 c); smoke + Gradle export |
| Android F07/F10 на эмуляторе | `tools/test-android-notifications.ps1 -Action Full -TryRoot` | **22 PASS, 0 FAIL, 0 BLOCKED** (alarm RTC_WAKEUP FOCUS_END, канал `focus_timer`, receiver, permission grant/revoke, denied-сессия в state.json; delivery/Doze не ждались — PARTIAL) |
| O01-apk | `tests/stage_007` через acceptance | **PASS**: только `POST_NOTIFICATIONS` + `SCHEDULE_EXACT_ALARM`, нет INTERNET/storage, package `com.livingforest.app` 0.1.0 (1), targetSdk 34, minSdk 24, debug-подпись |
| Итоговый APK | `build/living-forest-debug.apk` | **168 737 591 байт**, SHA-256 `A9D955D5B041E74ABAF602AAE6C1F0AB7CF8723E0E5825B26C5909438262B031`, apksigner v2 OK (1 signer, debug), package `com.livingforest.app` 0.1.0 (1), только `POST_NOTIFICATIONS` + `SCHEDULE_EXACT_ALARM`, без INTERNET/storage. Этапная сборка 007 (167 684 704 Б, `0A9D4CC1…21A9928`) — историческая; в Release `v0.1.0` приложен `living-forest-debug-0.1.0.apk` (см. `docs/RELEASES.md`) |

Скриншоты: `build/screenshots/local_ref/` — этапы 003/006 (720×1280, финальные: main/forest/focus/complete/earned, statistics, statistics_week, settings_top/mid/bottom, category_editor); `build/screenshots/stage006_emulator_statistics.png` (эмулятор, 1080×2340); эмуляторные main/forest переснимались с OpenGL override (T10).

## Чистый checkout и сборка

1. Восстановить `android/build/libs/` из `.tools/appdata/Godot/export_templates/4.4.1.stable/android_source.zip` (сниппет в `src/android/plugin/README.md`; тяжёлые каталоги `android/build/{libs,build,assets,.gradle}` и `src/android/plugin/{build,.gradle}` в Git не входят; лёгкий шаблон и AAR плагина в `addons/LivingForestAndroid/**` — в репозитории).
2. Создать `.tools/gradle` (build-android.ps1 прокидывает `GRADLE_USER_HOME`) и один раз выполнить `--headless --import` при отсутствии `.godot` (регистрация class_name).
3. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` — при отсутствии кэша Gradle 8.2/AGP 8.2.0/Kotlin 1.9.20/Godot Maven скачает в `.tools/gradle`.

## Решения и ограничения

- R01/R02/R03/R05 остаются рабочими допущениями (1 дерево/25 мин; рост 7 дней; пороги животных; пресеты интервалов), вынесены в политики/конфиги.
- DST: используется фиксированный offset для дня/недели/месяца (Godot 4.4 Time не даёт историческую TZ-базу); задокументировано, тесты S03 используют offset.
- `mobile`/Vulkan — целевой рендерер; на эмуляторе Vulkan-презентация не работает (`QueuePresentKHR failed with error: 5`, T10), все эмуляторные проверки UI — с runtime-флагами `gl_compatibility`/`opengl3`; проект и APK не менялись. Реальное устройство с Vulkan не проверялось.
- Уведомления: exact alarm special access зависит от пользователя; fallback inexact может задержаться в Doze; Force Stop теряет alarm, состояние доначисляется reconcile при следующем запуске (не обещается доставка после Force Stop). Фактическая доставка через 15+ мин/Doze не ожидалась — PARTIAL по F07.
- SAF: синхронный вызов из Godot с ожиданием ActivityResult (CountDownLatch, таймаут 10 мин, одна операция за раз, busy→unavailable); на реальном устройстве/эмуляторе picker не проверялся (headless SAF fake/unavailable PASS), D01-device/O01-offline device — BLOCKED/PARTIAL.
- Производительность P01/P02 на реальном устройстве не измерялась (головные бюджеты/расчёты: 1000 деревьев 14 draw/69.9k tris, 24 агента 72 draw/3760 tris); замеры FPS/памяти/батареи — BLOCKED.
- Визуальное качество 003/006 принято по скриншотам; V01 п.6 (высота проекции плиты 39.7% при истинной изометрии, эффективная область 55.6%) принят как геометрическое ограничение без кропа; животные 005 визуально не снимались отдельными скриншотами (A02 PARTIAL).
- На момент этапа 007 коммиты не создавались; публикация v0.1.0 выполнена позже: репозиторий `AlexanderB527/Living-Forest` (private, ветка `main`, baseline `b578764` в истории), тег и GitHub Release `v0.1.0` с APK-ассетом (правила — `docs/RELEASES.md`). Глобальные установки/настройки не менялись; секреты/ключи не коммитились (debug keystore в `.tools`).

## Что не проверено и почему

- Реальное Android-устройство: mobile/Vulkan-запуск, установка/обновление APK с тем же ключом, reboot, авиарежим O01, SAF picker CREATE/OPEN_DOCUMENT, POST_NOTIFICATIONS/Doze/блокировка, P01/P02 замеры — устройство не подключено.
- Доставка уведомления по истечении 15/25 минут и Force Stop — не ожидались.
- Визуальная проверка животных/анимаций и полного леса 1000 деревьев на устройстве — headless/бюджетные проверки есть, скриншотов животных нет.
- Коммиты/публикация не выполнялись на этапе 007; опубликованы в релизе v0.1.0 (см. `docs/RELEASES.md`).

## Готовность итоговой поставки

Исходники и воспроизводимая локальная сборка готовы; финальный debug APK собран и проверен статически/эмуляторно; headless-приёмка 45 PASS/0 FAIL/3 BLOCKED. Открытые пункты — только требующие реального Android-устройства/длительного ожидания (Vulkan, уведомления delivery/Doze, SAF picker, upgrade/reboot/airplane, P01/P02, визуал животных), зафиксированы в `reports/tests-acceptance-matrix.md`.
