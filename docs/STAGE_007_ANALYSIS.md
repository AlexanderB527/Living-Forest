# Этап 007 — Stabilization: backup, производительность, приёмка

Статус: аналитическая записка и технический контракт для dev-1 (`src/core`, `src/data`, `src/controllers`), dev-2 (`src/presentation/**`, `src/android/**`, `export_presets.cfg`) и tester (`tests/stage_007/**`). Опирается на `docs/ARCHITECTURE.md` (Данные. Резервные копии, Ресурсы), `docs/DECISIONS.md` (D10, D11, T01–T10), `docs/ACCEPTANCE_TESTS.md` (D01–D04, P01–P02, O01), `docs/ANDROID_EXPORT.md`, контракты этапов 002–006. Продуктовые решения не меняются; новых внешних зависимостей и разрешений не добавлять без отдельного решения.

Цель: ручной экспорт/импорт сохранения через системный выбор файла (без широкой привилегии хранения), валидация и атомарный импорт с подтверждением и отказом при активной сессии; замеры производительности и батареи; офлайн-приёмка O01; финальный APK, лицензии, тест-план, честные ограничения.

## 1. Формат резервной копии (JSON, schemaVersion 1)

Файл — один UTF-8 JSON-документ (pretty или компактный, без BOM; переносы `\n`). Расширение `.json` (имя по умолчанию `living-forest-backup-YYYYMMDD-HHMMSS.json`).

```json
{
  "format": "living-forest-backup",
  "schemaVersion": 1,
  "appVersion": "0.1.0",
  "exportedAtUtcMs": 1798500000000,
  "metadata": {
    "sessionsCount": 12,
    "completedSessions": 10,
    "cancelledSessions": 2,
    "treesCount": 15,
    "categoriesCount": 2,
    "rewardRemainderMs": 900000,
    "rewardPolicyVersion": "R01@1",
    "generatorVersion": 2,
    "wildlifeVersion": "W01@1",
    "hasWildlife": true
  },
  "checksum": {
    "algorithm": "sha256",
    "value": "<64 hex — SHA-256 канонической строки payload>"
  },
  "payload": {
    "schema_version": 1,
    "state": {
      "forest": { "seed": 0, "generator_version": 2, "bounds": {}, "reward_remainder_ms": 0, "trees": [] },
      "sessions": [],
      "categories": [],
      "settings": {},
      "active_session": null,
      "active_rest": null,
      "reward_policy_version": "R01@1",
      "wildlife": null
    }
  }
}
```
- `payload` — точное содержимое `SaveState` (как в `state.json`, но **без** `active_session` и `active_rest`: резервная копия делается только в спокойном состоянии, активный фокус/отдых не экспортируются; `payload.state.active_session = null`, `active_rest = null`). `payload.schema_version` и `format`/`schemaVersion` — 1.
- `checksum.value` — SHA-256 (Godot `HashingContext`, встроен, без зависимостей) от канонической строки `payload` (JSON с рекурсивно отсортированными ключами, без пробелов, целые числа без `.0`, строки — стандартное JSON-экранирование). Канонизация — `src/data/backup_codec.gd`, детерминированная; порядок массивов сохраняется.
- `metadata` — только для предпросмотра/диагностики; при импорте **не является источником истины** (пересчитывается из `payload` и сверяется; расхождение `metadata` → предупреждение/отказ по строгим правилам ниже).
- `exportedAtUtcMs` — UTC мс экспорта; `appVersion` — `ProjectSettings.get_setting("application/config/version")` (или константа `0.1.0`).
- Версии: импорт поддерживает только `format == "living-forest-backup"` и `schemaVersion == 1`; `schemaVersion > 1` или другой `format` → отказ `unsupported_format` (без попыток «угадать»). `schemaVersion < 1` → `unsupported_version`. Поля `reward_policy_version` (`R01@1`), `generator_version` (`2`), `wildlife.version` (`W01@1`) — из списка поддерживаемых; иначе `unsupported_version`. `appVersion` может отличаться (обновление APK) — не блокирует импорт.

## 2. Лимиты и валидация импорта

- **Размер файла**: `MAX_BACKUP_BYTES = 32 * 1024 * 1024` (32 МБ). Проверять до чтения/парсинга (размер файла), затем после чтения строки (длина); превышение → `file_too_large` без загрузки в память целиком (стриминг/проверка размера файла).
- **Лимиты структуры** (защита от DoS/повреждений): `MAX_SESSIONS = 100_000`, `MAX_TREES = 50_000`, `MAX_CATEGORIES = 500`, `MAX_AGENTS_TOTAL = 2_000`, `MAX_STRING_LENGTH = 4_096`, максимальная глубина JSON ≤ 16. Нарушение → `limit_exceeded`.
- **JSON/типы**: строго один JSON-объект; дубли ключей в одном объекте JSON недопустимы (проверять парсером/или после парсинга по сырому тексту для ключевых объектов — как минимум верхний уровень и элементы массивов); числа — конечные (не NaN/Infinity), целые там, где целые; строки — валидный UTF-8; лишние неизвестные поля в `state`/объектах → отказ `unknown_field` (строгий формат; версия 1) либо игнорировать только `metadata`; зафиксировать строго: неизвестные поля в `payload` → отказ.
- **Ссылочная целостность** (`StateCodec`/`SaveState.validate`):
  - `sessions`: уникальные `id`, статус `completed|cancelled`, `planned_ms` целое 1..86_400_000, `species ∈ {pine, oak, birch}`, `start_utc_ms`/`end_utc_ms` в диапазоне `2000-01-01T00:00Z .. 2100-01-01T00:00Z` (или ≤ `exportedAtUtcMs + 24ч`), `end_utc_ms >= start_utc_ms`, `deadline_utc_ms = start_utc_ms + planned_ms` (точно), `completed` → `end_utc_ms == deadline_utc_ms`, `successful_ms` производное = planned_ms; `cancelled` → `reward_count == 0`, `reward_ids == []`, `cancel_reason ∈ {"", "user", "clock_anomaly"}`; `reward_policy_version == "R01@1"`.
  - `categories`: уникальные `id` (формат `cat:`/безопасные символы, длина ≤ 64), `name` 1..40, `color` `#RRGGBB`, `archived` bool; `settings.selected_category_id` — `""` или существующий неархивный id.
  - `forest`: `generator_version == 2`, `seed` int, `bounds == ForestConfig.bounds_for_ring(ForestConfig.required_ring(trees.size()))` (при 0 деревьев — кольцо 1), `reward_remainder_ms` 0..1_499_999, `trees` уникальные `id` формата `tree:<session_id>:<ordinal>`, `reward_session_id` существует в `sessions` и `status == completed`, `ordinal` 0..`reward_count-1`, `species` валиден, `x,z` внутри `bounds`, `planted_utc_ms` в допустимом диапазоне, `variation_seed` int, `growth_floor` 0..`now - planted + запас`; для каждой completed-сессии множество `reward_ids` совпадает с деревьями `reward_session_id`, `reward_count == reward_ids.size()`; обратное соответствие (ни одного «сиротского» дерева/неучтённой награды). (Полная проверка остатка R01 по истории не требуется — остаток мог быть изменён только успешными сессиями; проверять диапазон и соответствие деревьев; при желании — пересчёт остатка от последнего известного состояния невозможен без начала истории, поэтому только инварианты.)
  - `settings`: длительности целые 1..86_400_000, `daily_goal_minutes` 0..1440, `selected_species` валиден, `notifications_enabled` bool, `performance_profile ∈ {saver, balanced, high}`, `selected_category_id` валиден.
  - `wildlife` (если не null): `version == "W01@1"`, `seed` int, `last_sim_utc_ms` в диапазоне, `sim_ms >= 0`, агенты: уникальные id, виды из `WildlifeConfig`, координаты внутри `bounds`, состояния из допустимых для вида, популяции ≤ лимитов профиля, timers/cooldown целые в разумных границах; иначе `wildlife = null` недопустим? — при невалидном wildlife допустимо отклонить импорт целиком (`invalid_wildlife`), а не молча терять; пустой/null wildlife валиден.
  - `checksum`: пересчитать SHA-256 канонического `payload`; несовпадение → `checksum_mismatch`; `metadata` пересчитать и сравнить с заявленной (несовпадение → `metadata_mismatch`).
- **Ошибки** (коды для UI/тестов): `file_too_large`, `invalid_json`, `unsupported_format`, `unsupported_version`, `checksum_mismatch`, `metadata_mismatch`, `invalid_schema`, `unknown_field`, `limit_exceeded`, `invalid_session`, `invalid_tree`, `invalid_category`, `invalid_settings`, `invalid_wildlife`, `active_session`, `io_error`, `persist_failed`. Сообщения пользователю — человекочитаемые, без stacktrace/секретов.

## 3. Экспорт

- Доступен из «Настройки → Резервная копия → Экспортировать». **Условие**: нет активной сессии фокуса (`FocusController.get_state_name() != "focusing"`); при активной — кнопка неактивна/сообщение «Сначала завершите или отмените фокус» (`active_session`). Отдых не блокирует экспорт и в копию не попадает (сбрасывается).
- Снимок делается из `ForestRepository` (копия `SaveState` без `active_session`/`active_rest`), сериализуется `BackupCodec`, считается checksum/metadata; при ошибке сериализации — сообщение, файл не создаётся.
- **Системный выбор файла (SAF/документы)**, без широкой привилегии хранения:
  - Android: `ACTION_CREATE_DOCUMENT` (MIME `application/json`, имя по умолчанию) через Android-мост (`AndroidBridge`/плагин `LivingForestAndroid.pick_export_file(suggested_name, content) -> {ok, error?}`) — пользователь выбирает место (Downloads/Drive и т.п.), приложение пишет через полученный URI; никаких `READ/WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE`. Реализация: content пишется во временный app-private файл/буфер, после выбора URI — копирование; при отмене выбора (`ok=false, error="cancelled"`) — без изменений.
  - Desktop/headless (для тестов/разработки): `FileDialog`/инъекция пути (`BackupController.export_to_text()` и тестовая запись в temp); на Android без плагина/SAF — честное сообщение `unavailable` (не обещать сохранение в общую память).
  - Проверить `Godot 4.4.1` возможности (нативный `FileDialog`/SAF) спайком dev-2; при отсутствии — Android-плагин из этапа 002/007; это не глобальная установка, а project-local Gradle-путь (если он уже нужен для уведомлений — переиспользовать).
- После записи — сводка «Сохранено: N сессий, M деревьев, K категорий; файл: <имя>»; ошибки записи (нет места/отказ) — сообщение, рабочее состояние не меняется.

## 4. Импорт: предпросмотр, подтверждение, атомарная замена

Поток:
1. Кнопка «Импортировать» в настройках. Если активная сессия фокуса (`focusing`) — **отказ сразу** до выбора файла: `active_session` («Импорт недоступен во время фокуса — завершите или отмените сессию»). (Если сессия активна, но обнаружена после выбора файла — тот же отказ без изменений.)
2. Системный выбор файла (`ACTION_OPEN_DOCUMENT`, MIME `application/json`) через мост; отмена — ничего не происходит.
3. Прочитать файл с контролем размера (`MAX_BACKUP_BYTES`) → `BackupCodec.parse_and_validate(text, limits, now_utc_ms)` → при ошибке показать код/сообщение, рабочее состояние не трогать.
4. **Предпросмотр (без записи)**: показать метаданные из проверенного `payload` (дата экспорта, версия, сессии/деревья/категории/остаток, количество отменённых, есть ли wildlife), предупреждение «Текущее сохранение будет заменено» и кнопки «Импортировать» / «Отмена».
5. **Перед заменой — snapshot текущего состояния**: сохранить текущий `state.json` (и/или полный конверт) в `user://living_forest/pre_import_<utc_ms>.json` ( app-private, атомарно через `SaveStore`); хранить последние 2–3 снапшота (ротация), не удалять единственный валидный. Ошибка snapshot → отказ импорта (`persist_failed`), рабочие данные не менять.
6. По подтверждению — **атомарная замена**: сформировать новое состояние из `payload.state` (добавить `active_session=null`, `active_rest=null`; wildlife — из payload или `null`), записать через `SaveStore.save_state` (temp+flush+replace+.bak); при `false` → откат (рабочий `state.json` остаётся прежним/поднимается из `.bak`), сообщение `persist_failed`.
7. После успешной записи: перезагрузить `ForestRepository`/`StatisticsController`/`WildlifeController` (сброс кэшей, `reconcile` с текущим `now_utc_ms`; `active_session=null`), обновить UI; показать «Импорт завершён: …».
8. Отмена на любом шаге (выбор файла, предпросмотр, диалог) — никаких изменений; pending-токен импорта одноразовый, живёт в памяти, очищается при отмене/уходе с экрана/новом импорте; по системному «Назад» — отмена.
- **Идемпотентность/повтор**: повторный импорт того же файла допустим (ручное действие) — результат совпадает (D02 round-trip); импорт не создаёт дублей сессий/деревьев (в payload нет дублей по валидации); при ошибке на шаге 6 — повторная попытка возможна после устранения причины, данные целы.
- **Безопасность**: содержимое файла — только данные (никаких путей/команд/ссылок); не использовать `res://`/абсолютные пути из файла; временные файлы — только в app-private каталоге; не логировать содержимое сохранения/идентификаторы устройства; лимиты размера/глубины/количества; отказ от «чужого» формата без частичного парсинга в состояние.
- **Активная сессия/отдых**: импорт при `focusing` запрещён (до и после выбора файла); при `resting` — допустим, отдых сбрасывается (или требует `stop_rest`; зафиксировать: импорт останавливает отдых без награды и заменяет состояние).

## 5. Контракты dev-1 / dev-2

dev-1 (`src/data`, `src/controllers`):
| Файл | `class_name` | Содержимое |
|---|---|---|
| `src/data/backup_codec.gd` | `BackupCodec` | `const FORMAT := "living-forest-backup"`, `const SCHEMA_VERSION := 1`, `const MAX_BACKUP_BYTES := 33_554_432`, `const LIMITS := {...}`; `static func canonical_json(value) -> String`; `static func payload_checksum(payload: Dictionary) -> String` (SHA-256 hex); `static func build_envelope(state: Dictionary, exported_at_utc_ms: int, app_version: String) -> Dictionary`; `static func serialize(envelope: Dictionary) -> String`; `static func parse_and_validate(text: String, now_utc_ms: int, limits: Dictionary = LIMITS) -> Dictionary` → `{ok, error, envelope, state, summary, warnings}` (полная валидация раздела 2, без записи); `static func validate_payload_state(state: Dictionary, now_utc_ms: int) -> Dictionary` (`{ok, errors}`; используется и для импорта, и для внутренней проверки) |
| `src/controllers/backup_controller.gd` | `BackupController` (extends Node) | `_init(repository: ForestRepository, focus_controller: FocusController, now_provider: Callable = default)`; `can_export() -> Dictionary` `{ok, error?}`; `can_import() -> Dictionary`; `build_export_text(app_version: String = "0.1.0") -> Dictionary` `{ok, text?, summary?, error?}`; `prepare_import(text: String) -> Dictionary` `{ok, token?, summary?, error?}` (валидация + pending, snapshot не делается до подтверждения); `confirm_import(token: String) -> Dictionary` `{ok, summary?, error?}` (повторная проверка активной сессии, snapshot, атомарная замена, reload); `cancel_import(token: String) -> void`; `get_last_import_error() -> String`; **никогда не пишет в `state.json` в обход `SaveStore`** |
| `src/data/save_store.gd` (расширение) | `SaveStore` | `write_import_snapshot(state, tag) -> Dictionary` (атомарно в `user://living_forest/pre_import_<tag>.json`, ротация ≤ 3); `get_state_path() -> String`; существующие `save_state`/`load_state` не меняют контракт |
| `src/data/forest_repository.gd` / `state_codec.gd` | — | `reload_from_disk()` (применить загруженное состояние, сбросить кэши) для импорта; `validate` расширить проверками раздела 2 (для внутреннего состояния и импорта); `SaveState` без новых обязательных полей (`wildlife` уже опционален) |

dev-2 (`src/presentation`, `src/android`):
| Файл | Содержимое |
|---|---|
| `src/presentation/screens/settings_screen.gd` | Секция «Резервная копия»: «Экспортировать», «Импортировать» (неактивны/пояснение при `focusing`), статус/ошибки, сводка последнего экспорта |
| `src/presentation/screens/backup_dialog.gd` | Предпросмотр импорта: метаданные, предупреждение о замене, «Импортировать»/«Отмена», прогресс/ошибка; системный «Назад» = отмена |
| `src/android/android_bridge.gd` (+ plugin `LivingForestAndroid`, если Gradle-путь уже подключён) | `pick_export_file(suggested_name: String, mime: String, content: String) -> Dictionary` (`{ok, error?}`; SAF `ACTION_CREATE_DOCUMENT`, запись через content URI); `pick_import_file(mime: String) -> Dictionary` (`{ok, content?, error?}`; SAF `ACTION_OPEN_DOCUMENT`, чтение с лимитом размера); desktop/headless — заглушка `unavailable` (тесты используют `BackupController` напрямую с текстом); без новых разрешений для хранения; при отмене — `cancelled` |

## 6. Производительность и лимиты (P01–P02)

Бюджеты-цели (стартовые, подтверждаются замерами; не выдавать за SLA без устройства):
| Показатель | Цель | Где мерить |
|---|---|---|
| FPS p50 / p95 frame time, 100/500/1000 деревьев + активные животные (`balanced` 24, `high` 40) | ориентир 30 FPS (R04), p95 frame time ≤ 33 мс на целевом устройстве; на эмуляторе фиксировать факт без обещаний | Godot `Performance.get_monitor(TIME_FPS)`/`TIME_PROCESS`, собственный лог frame time; `adb shell dumpsys gfxinfo` |
| Draw calls 3D | ≤ 35 (этап 004) + ≤ 160 wildlife (этап 005) | `Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME` / Remote Monitor |
| Треугольники | ≤ 180k лес (1000 деревьев) + ≤ 20k wildlife (balanced) | лог сцены/профилировщик |
| Память приложения | ≤ 250 МБ RSS на устройстве (цель, уточнить); утечек при 10 циклах открытия/закрытия леса нет | `adb shell dumpsys meminfo com.livingforest.app`, `Performance.MEMORY_STATIC` |
| Температура/батарея | без троттлинга/перегрева за 25-мин сессию; батарея — сравнение «экран включён, фокус» vs «экран выключен/фон» | `adb shell dumpsys battery`, `dumpsys thermalservice`, замеры |
| Фон/блокировка | рендер и симуляция не тикают в фоне/при выключенном экране; `NOTIFICATION_APPLICATION_PAUSED` → `reconcile` на resume | код + `logcat`/`dumpsys`; P02 |
| Перестройка леса/wildlife | только при изменении состояния/кольца/стадии, не в `_process`; офлайн-`reconcile` ≤ 500 мс и ≤ `max_offline_steps` (этап 005) | unit-замеры/лог |

Методика P01/P02:
- P01: фикстуры леса 100/500/1000 деревьев (детерминированный seed, этап 004) + активные животные (этап 005) в «Мой лес»; прогреть 30 с; писать frame time 5 мин; отчёт: p50/p95/avg FPS, draw calls, tris, RSS, конфиг (`performance_profile`, разрешение, рендерер), устройство/эмулятор (`adb shell getprop ro.product.model`, версия Android, GPU/рендерер); отдельно проверить `saver`/`balanced`/`high`; зафиксировать нагрев/частоту (если доступно).
- P02: 25-мин фокус (ускоренные тестовые часы для функциональной части; реальные 25 мин для батареи): (a) экран включён на экране фокуса, (b) экран выключен/приложение в фоне; замеры CPU/батареи (`dumpsys battery`, `dumpsys cpuinfo`/`top`), убедиться, что при паузе рендер не идёт (в logcat нет кадров/`_process` не крутит рендер), уведомление/восстановление корректны после resume; таймер корректен по монотонному/UTC, не по кадрам.
- Честность: на эмуляторе Vulkan не презентирует кадр (T10), замеры FPS — с `gl_compatibility`/`opengl3` с пометкой; реальное устройство — отдельная строка; без устройства P01/P02 помечаются как «эмулятор/частично», не PASS для устройства.

## 7. O01 — офлайн и отсутствие сети

- APK не содержит `android.permission.INTERNET` и других сетевых разрешений; проверить итоговый APK (`aapt dump permissions`/`apkanalyzer manifest permissions`/`adb shell dumpsys package com.livingforest.app | grep permission`). В `project.godot` нет сетевых модулей/запросов; код не использует HTTP/WebSocket/OS.execute с сетью.
- Все функции MVP работают в авиарежиме/без сети: фокус, уведомления (локальные), лес, статистика, настройки, категории/цель, wildlife, экспорт/импорт через SAF (локальный файл), обновление/перезапуск.
- Нет сервера, аккаунта, облачной синхронизации, рекламы, трекинга, аналитики, сторонних SDK (D11); проверить состав APK/зависимости и `AndroidManifest` (только необходимые разрешения: `POST_NOTIFICATIONS`, при необходимости `SCHEDULE_EXACT_ALARM`; без `INTERNET`, `ACCESS_NETWORK_STATE`, `READ/WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE`).
- O01: установить итоговый APK на чистое устройство/эмулятор, включить авиарежим, выполнить сценарий: первый запуск → фокус (пресет 15 мин с ускорением/или 1 мин) → завершение → дерево → статистика → настройки → экспорт/импорт → перезапуск; всё работает, сетевых запросов нет (logcat не содержит сетевых ошибок/обращений), приложение не падает без сети. Проверить также обновление APK с тем же debug/подписью (D01): данные в `user://` сохраняются, versionCode/версия обновляются, ключ подписи тот же; release-подпись — локально, не в Git (T04/T10).

## 8. Матрица тест-плана D01–D04, P01–P02, O01

| ID | Сценарий / шаги | Критерий PASS | Доказательства |
|---|---|---|---|
| D01 | Установить APK, выполнить сессии/настройки; убить процесс, перезагрузить устройство, обновить APK (тот же signing key, versionCode+1/новая сборка), запустить снова; авиарежим | Все сессии, деревья, категории, настройки, remainder, wildlife сохраняются; после kill/reboot активная сессия восстанавливается по контракту 002 (reconcile); обновление APK не стирает `user://` данные, подпись совпадает (`apksigner verify`), package `com.livingforest.app` тот же; офлайн всё работает | Команды, `adb` вывод, скриншоты до/после, `apksigner verify --verbose`, SHA-256 APK |
| D02 | Экспорт → импорт в чистое состояние (или на эмуляторе после очистки данных): сравнить сессии (id, статусы, длительности, категории, reward_ids), деревья (id, координаты, species, variation_seed, growth_floor), категории, настройки, remainder, wildlife, отчёт по метаданным; повторный round-trip | Побайтно/по полям равенство `sessions`, `trees`, `categories`, `settings`, `reward_remainder_ms`, `wildlife` (с точностью до валидных нормализаций: `active_session=null`, `active_rest=null`, `last_sim_utc_ms` после reconcile); checksum/metadata совпадают; история/статистика/лес визуально идентичны; повторный импорт того же файла даёт то же состояние; экспорт после импорта даёт тот же payload/checksum (кроме `exportedAtUtcMs`/`appVersion`, если версия менялась) | Тексты/хэши, diff JSON, отчёт теста |
| D03 | Повреждённый/чужой формат: обрезанный JSON, не-JSON, пустой файл, неверный `format`/`schemaVersion`, неверный checksum, подменённые metadata, дубли id, NaN/Inf, отсутствующие/лишние поля, слишком большой файл (>32 МБ), out-of-range (duration 0/огромная, remainder вне диапазона, координаты вне bounds, дерево-сирота, reward mismatch), несовместимые версии; импорт при активной сессии (`focusing`) — до и после выбора файла; отмена выбора/подтверждения; ошибка записи (инъекция) | Каждый плохой файл отвергнут с ожидаемым кодом ошибки, рабочее состояние и файл `state.json` не изменены (снимок до/после равен), UI показывает понятное сообщение без краша; импорт при `focusing` отвергнут `active_session`; отмена не меняет данные; при сбое записи — откат/`state.json` цел (`.bak`), snapshot не обязателен; после ошибки приложение работает | Лог кодов ошибок, сравнение `state.json` до/после, скриншоты диалогов |
| D04 | Сбой записи между завершением сессии и деревьями: инъекция ошибки `SaveStore.save_state` в `commit_completed` (до/после rename, сбой temp, сбой замены); повреждение `state.json` (обрыв/мусор) → загрузка из `.bak`/`.corrupt-*`; повторный commit после восстановления; проверить, что нет частичной награды/дерева/сессии | При любом сбое нет частичного коммита: в памяти и на диске либо прежнее состояние (сессия остаётся `focusing`/не в истории, деревьев/награды нет), либо целый новый коммит (сессия+награда+остаток+деревья+история+bounds); после восстановления из `.bak` лес/история целы, повторный reconcile/commit идемпотентен и даёт ровно одну награду; повреждённый файл сохранён как `.corrupt-*`, не перезаписан молча | Тест-лог с инъекцией, содержимое файлов до/после, отчёт |
| P01 | Замеры 100/500/1000 деревьев + активные животные (`balanced`/`high`, при наличии — `saver`), «Мой лес»; прогрев 30 с, запись 5 мин; зафиксировать FPS p50/p95, frame time, draw calls, tris, RSS, нагрев/частоту, конфиг, устройство/эмулятор | Фактические значения записаны с методикой; цель — 30 FPS (p95 ≤ 33 мс) и бюджеты 004/005 на целевом устройстве; превышения/отклонения честно указаны, есть план оптимизации или принятое ограничение; на эмуляторе — с пометкой `gl_compatibility` и без выдачи за устройство | Лог/CSV замеров, `dumpsys gfxinfo`/`batterystats`/`meminfo`, скриншоты |
| P02 | 25-мин фокус: (a) экран включён, (b) экран выключен/фон; замеры CPU/батареи/памяти, проверка отсутствия рендера/симуляции в фоне, корректность таймера и уведомления после resume; повторить с убийством процесса | В фоне/при выключенном экране рендер и симуляция не тикают, батарея/CPU существенно ниже, чем при активном экране; таймер корректен по монотонному/UTC (не по кадрам), уведомление/состояние восстанавливаются; нет зависших процессов/утечек | `dumpsys battery`, `dumpsys cpuinfo`, logcat, скриншоты/логи |
| O01 | Чистая установка итогового APK, авиарежим/сеть выключена, полный сценарий MVP (фокус, лес, статистика, настройки, категории/цель, wildlife, экспорт/импорт локально, перезапуск); проверить манифест/разрешения/сетевые вызовы; проверить отсутствие секретов и лицензии | Все функции работают офлайн; в APK нет `INTERNET`/сетевых разрешений и сторонних SDK/рекламы/трекинга; нет обращений к сети в logcat; манифест содержит только необходимые разрешения; ключи не в репозитории; лицензии/атрибуции собраны (Godot MIT/COPYRIGHT, Android SDK/JDK, оригинальные процедурные ассеты, references не в APK); `apksigner verify` OK; версия/versionCode соответствуют | `aapt`/`apkanalyzer` вывод, logcat, тест-лог сценария, список лицензий, `apksigner verify`, SHA-256 APK |

## 9. Финальная поставка (этап 007)

- Итоговый debug APK (личное использование) `build/living-forest-debug.apk` (путь/имя фиксированы скриптом); release-подпись — локально, не в Git; package `com.livingforest.app`; версия `0.1.0`/versionCode при необходимости +1; architectures `arm64-v8a`, `x86_64`.
- Документы: тест-план с результатами `reports/007-stabilization.md` (или отдельные отчёты D/P/O с ID, средой/версией, предусловием, командами, фактом, PASS/FAIL/BLOCKED, доказательствами), `docs/ANDROID_EXPORT.md` (актуальные требования Gradle/плагина, если подключён), `docs/ASSET_CATALOG.md` (все ассеты, source/author/license/attribution/modifications/polycount/texture), `CHANGELOG.md`, `README.md` (сборка, ограничения, известные дефекты), лицензии в `build/licenses`/репозитории (без бинарных секретов).
- Известные ограничения (честно, не скрывать): Vulkan/mobile на реальном устройстве не проверен, если телефона нет; T10 (эмулятор только `gl_compatibility`); DST/исторические пояса — фиксированное смещение отчёта; R01/R02/R03/R04/R05 — рабочие допущения; backup без активного фокуса; системный файловый picker на Android требует проверки/плагина; `fsync` отсутствует (атомарность temp+replace+.bak); Gradle/NDK-требования, если плагин подключён; лимиты производительности на устройстве — по факту замеров.
- Порядок закрытия: сначала D02/D03/D04 (кодек/контроллер/Store) на headless-тестах, затем UI настроек/диалогов + SAF-мост, затем P01/P02/O01 на эмуляторе/устройстве, затем финальный APK и отчёт. Не выдавать эмулятор/симуляцию за проверку на реальном Android.

## 10. Риски

- Android SAF без плагина: в Godot 4.4.1 нативный file dialog может не покрывать Android — проверить спайком; при необходимости переиспользовать Android plugin v2 из этапа 002; глобальные установки не делать.
- Импорт больших/сложных повреждённых файлов: лимиты/depth/строгий парсер обязательны; тесты D03 должны покрыть все коды ошибок.
- Полная сверка остатка R01 при импорте невозможна без истории с нуля (остаток мог быть изменён только успешными сессиями) — проверяются диапазон и соответствие деревьев/сессий; это осознанное ограничение.
- Реальное устройство может отсутствовать — D01/P01/P02/O01 отмечаются как эмулятор/частично с доказательствами, а не PASS для устройства; финальный APK и SHA-256 фиксируются.
- Обновление APK с другим ключом подписи сотрёт данные/не установится — ключ хранить локально, `apksigner verify` перед выдачей.
