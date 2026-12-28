# Этап 002 — контракты Focus Engine

Статус: рабочий контракт для dev-1, dev-2 и tester. Не продуктовое решение; R01/R02/R05 остаются рабочими допущениями из `docs/DECISIONS.md` (подтвердить перед релизом). Источник истины — `PRODUCT_SPEC.md` и `ARCHITECTURE.md`; при расхождении приоритет у них.

Стек: Godot 4.4.1-stable, GDScript, без внешних зависимостей и без SQLite (в Godot нет встроенного SQLite, GDExtension-зависимость запрещена). Рендер и частота кадров не являются источником времени.

## 1. Доменная модель

Все объекты — чистые GDScript-классы (RefCounted) с `to_dict()` / `from_dict(d)`; в JSON хранятся только примитивы и массивы/словари. Время — целые миллисекунды UTC epoch (`*_utc_ms`), длительности — целые миллисекунды (`*_ms`). Деньги/дроби не используются: только целочисленная арифметика.

### FocusSession (`src/core/focus_session.gd`, `class_name FocusSession`)
| Поле | Тип | Описание |
|---|---|---|
| `id` | String | Уникальный `session_id` (UUID-подобный; в тестах инъекция) |
| `planned_ms` | int | Плановая длительность, > 0, ≤ 86_400_000 |
| `start_utc_ms` | int | UTC-время старта (фиксируется один раз) |
| `deadline_utc_ms` | int | `start_utc_ms + planned_ms` (не пересчитывается при смене часов) |
| `end_utc_ms` | int | -1 пока активна; при успехе `= deadline_utc_ms`; при отмене — фактический UTC отмены (может быть < deadline) |
| `zone_id` | String | Часовой пояс на момент старта (например `Europe/Moscow`) для отчётов |
| `species` | String | `"pine" \| "oak" \| "birch"` (все доступны сразу) |
| `category_id` | String | `""` = без категории |
| `status` | String | `"focusing" \| "completed" \| "cancelled"` (терминальные — `completed`, `cancelled`) |
| `reward_ids` | Array[String] | ID выданных деревьев (пусто при отмене/нулевой награде) |
| `reward_count` | int | 0..N; при отмене 0 |
| `reward_policy_version` | String | `"R01@1"` |
| `monotonic_anchor_ms` | int | Значение монотонного источника на старте/последнем re-anchor |
| `boot_id` | String | Идентификатор загрузки на момент anchor (`"unknown"` при недоступности) |
| `cancel_reason` | String | `""`, `"user"`, `"clock_anomaly"` |
| `successful_ms` | int (derived) | `planned_ms` если `completed`, иначе `0`. Не хранить отдельным счётчиком |

Терминальная сессия переносится из `active_session` в `sessions` (история) в том же коммите. `sessions` — единственный журнал фактов и одновременно ledger идемпотентности: искать по `id`, а не вести отдельный счётчик.

### ForestState (`src/core/forest_state.gd`, `class_name ForestState`)
`seed: int`, `generator_version: int` (старт `1`), `bounds: {min_x, max_x, min_z, max_z}`, `trees: Array[ForestTree]`, `reward_remainder_ms: int` (0..1_499_999). `earned_count` — производное `trees.size()`, не хранить и не инкрементировать отдельно. Страховка/лишние счётчики запрещены.

### ForestTree (`src/core/forest_tree.gd`, `class_name ForestTree`; не `Tree` — конфликт с built-in Control)
`id: String` (детерминированный `tree:<session_id>:<ordinal>`), `reward_session_id: String`, `ordinal: int`, `species: String`, `x: float`, `z: float` (стабильные координаты, не меняются), `variation_seed: int` (детерминированный от `session_id`+ordinal), `planted_utc_ms: int`, `growth_floor: int` (на этапе 002 = 0; возраст для отображения считается от `planted_utc_ms` и не уменьшается).

### FocusCategory (`src/core/focus_category.gd`, `class_name FocusCategory`)
`id: String`, `name: String`, `color: String` (`#RRGGBB`), `archived: bool`. Удаление категории = `archived = true` (или отсутствие id): сессии хранят `category_id` строкой и не ломаются; отображение — заглушка «Без категории» / имя из архива.

### AppSettings (`src/core/app_settings.gd`, `class_name AppSettings`)
`focus_duration_ms: int` (дефолт 1_500_000 = 25 мин), `rest_duration_ms: int` (дефолт 300_000 = 5 мин), `selected_species: String` (`"pine"`), `selected_category_id: String` (`""`), `notifications_enabled: bool` (true), `daily_goal_minutes: int` (0 = цель выключена), `performance_profile: String` (`"balanced"`), `last_preset_id: String` (опционально, для быстрого старта). Пресеты R05: 15/5, 25/5, 50/10, 90/20 — значения по умолчанию, не жёсткие пределы. Валидация длительностей: целое число, `0 < ms <= 86_400_000`; для UI-минут — целое 1..1440. Всё остальное (0, отрицательные, нецелые, NaN, мусор) отвергается с `invalid_duration`; состояние не меняется.

### RestTimer (`src/core/rest_timer.gd`, `class_name RestTimer`)
`planned_ms`, `start_utc_ms`, `deadline_utc_ms`, `end_utc_ms` (-1), `monotonic_anchor_ms`, `boot_id`, `status: "resting" | "rest_finished"`. Отдых не создаёт FocusSession, не пишется в историю, не влияет на награду/остаток/лес. Таймер отдыха использует тот же TimePolicy.

### Корневой документ состояния (SaveState, schema v1)
`src/core/save_state.gd`, `class_name SaveState`; сериализация — `src/data/state_codec.gd`.
```
{
  "schema_version": 1,
  "checksum": "<md5 канонического JSON поля state>",
  "state": {
    "forest": { seed, generator_version, bounds, reward_remainder_ms, trees: [...] },
    "sessions": [ FocusSession... ],
    "categories": [ FocusCategory... ],
    "settings": { ...AppSettings... },
    "active_session": FocusSession | null,
    "active_rest": RestTimer | null,
    "reward_policy_version": "R01@1"
  }
}
```
Инварианты: в `active_session` только `status == "focusing"`; `id` сессий уникальны; `trees[*].id` уникальны; `trees[*].reward_session_id` ссылается на completed-сессию; `sessions` не содержит дублей `id`. История — источник статистики; независимых счётчиков минут/сессий нет.

## 2. FSM таймера

Состояния: `idle`, `focusing`, `completed`, `cancelled`, `resting`, `rest_finished`.

| Из | Событие | Условие | В | Действия |
|---|---|---|---|---|
| idle | start_focus | валидные параметры | focusing | persist active_session + tree/seed? нет; schedule end notification |
| completed / cancelled / rest_finished | start_focus | валидные параметры | focusing | новая сессия (новый id), persist |
| resting | start_focus | валидные параметры | focusing | отдых прекращается без награды, persist |
| focusing | start_focus | — | focusing | **отказ** `already_focusing`, без изменений |
| focusing | reconcile/tick, `elapsed < planned_ms` | — | focusing | только пересчёт remaining; запись не требуется |
| focusing | reconcile/tick, `elapsed >= planned_ms` | — | completed | атомарный коммит: session completed + RewardPolicy + остаток + деревья + история; cancel notification |
| focusing | cancel_focus | `elapsed < planned_ms` | cancelled | атомарный коммит: session cancelled, `cancel_reason="user"`, 0 награды, остаток/лес неизменны; cancel notification |
| focusing | cancel_focus | `elapsed >= planned_ms` | completed | **приоритет дедлайна**: выполняется ветка завершения, один результат |
| focusing | восстановление, clock anomaly | после reboot `wall_now < start_utc_ms` | cancelled | коммит cancelled, `cancel_reason="clock_anomaly"`, 0 награды, остаток/лес неизменны |
| completed | start_rest | валидная длительность | resting | persist RestTimer; schedule rest notification (опционально) |
| completed | dismiss | — | idle | без изменений данных |
| completed | start_focus | валидные параметры | focusing | новая сессия |
| cancelled | dismiss / start_focus | — | idle / focusing | без награды |
| resting | reconcile, rest elapsed >= planned | — | rest_finished | persist; без награды/истории |
| resting | stop_rest | — | rest_finished | persist; без награды |
| rest_finished | dismiss / start_focus | — | idle / focusing | — |
| idle | cancel_focus | — | idle | отказ `not_focusing` |

Правила:
- **Дедлайн всегда проверяется до отмены**: `reconcile()` вызывается перед обработкой `cancel_focus`; на границе `elapsed == planned_ms` побеждает завершение. Отмена валидна только при `elapsed < planned_ms`.
- После коммита терминального статуса повторный `complete`/`cancel`/`reconcile` для того же `session_id` — идемпотентный no-op (возвращается сохранённый результат).
- Автоматического перехода в отдых нет: `completed` остаётся до явного `start_rest`/`start_focus`/`dismiss`. Отдых никогда не даёт деревьев.
- Завершение и отмена требуют успешной записи на диск; при ошибке записи состояние в памяти не меняется (rollback), операция возвращает `{ok: false, error: "persist_failed"}`, сессия остаётся `focusing` и будет повторно обработана при следующем reconcile.
- Один активный таймер: `active_session` и таймер фокуса взаимоисключаемы; отдых не может идти одновременно с фокусом (старт фокуса из `resting` завершает отдых).

## 3. RewardPolicy R01

Файл `src/core/reward_policy.gd`, `class_name RewardPolicy`.
Константы: `VERSION := "R01@1"`, `UNIT_MS := 1_500_000` (25 успешных минут = 1 дерево).
Правило: награда начисляется только за `completed`-сессию по её `planned_ms` (фактическое/просроченное время не добавляет минут). Остаток переносится между успешными сессиями и не меняется при отмене/отдыхе/сбоях.
```
total = remainder_ms + completed_planned_ms
reward_count = total / UNIT_MS        # целочисленное деление
new_remainder_ms = total % UNIT_MS
```
Сигнатура:
```gdscript
static func apply(remainder_ms: int, completed_planned_ms: int, version: String = VERSION) -> Dictionary
# {ok: bool, error: String, reward_count: int, new_remainder_ms: int, version: String}
```
Ошибки: `invalid_remainder` (не 0..UNIT_MS-1), `invalid_duration` (<= 0 или не целое), `unknown_policy_version` (версия не `R01@1`). Версия пишется в сессию и в корневой документ; при несовместимой версии — отказ, а не тихое пересчитывание.

Тестовые примеры (F01–F03, все длительности в минутах):
| Вход | remainder до | reward_count | remainder после |
|---|---|---|---|
| 25 (F01) | 0 | 1 | 0 |
| 50 (F02) | 0 | 2 | 0 |
| 15 → 10 (F02) | 0 → 900_000 | 0 → 1 | 900_000 → 0 |
| 40 → 10 (F02) | 0 → 900_000 | 1 → 2 (суммарно 2) | 900_000 → 0 |
| отмена 17 (F03) | 300_000 (любой) | 0 | 300_000 (без изменений) |
| 24:59 (1_499_000 мс) | 0 | 0 | 1_499_000 |

Деревья для `reward_count = n`: `ordinal = 0..n-1`, `id = "tree:<session_id>:<ordinal>"`, `species` = вид сессии, `planted_utc_ms = deadline_utc_ms` (или `end_utc_ms` успеха), координаты и `variation_seed` — детерминированно из `forest.seed`, `session_id`, `ordinal` (`TreePlacement.place_rewards`). Повторный вызов с тем же `session_id` не создаёт новых деревьев.

## 4. TimePolicy: часы, reboot, смена часов

Файл `src/core/time_policy.gd`, `class_name TimePolicy`. Чистая функция без обращений к ОС/рендеру.
Источники (интерфейс `src/core/clock.gd`, `class_name Clock`; реализация `src/core/system_clock.gd`; в тестах `TestClock`):
- `wall_utc_ms() -> int` — `Time.get_unix_time_from_system() * 1000` (UTC epoch ms);
- `mono_ms() -> int` — монотонный счётчик, **включающий сон устройства**: на Android `SystemClock.elapsedRealtime()` через адаптер; fallback (нет адаптера/desktop/headless) — `Time.get_ticks_msec()` (на Android/Linux это `CLOCK_MONOTONIC`, он **не тикает в deep sleep** — это документированное ограничение fallback, компенсируется UTC deadline при resume);
- `boot_id() -> String` — идентификатор загрузки: на Android через адаптер (`Settings.Global.BOOT_COUNT` или `/proc/sys/kernel/random/boot_id`), fallback — чтение `/proc/sys/kernel/random/boot_id`, иначе `"unknown"`.

Хранимые поля сессии: `start_utc_ms`, `deadline_utc_ms = start_utc_ms + planned_ms`, `monotonic_anchor_ms`, `boot_id`. `duration` не копится по кадрам; `remaining_ms` всегда вычисляется от якоря/дедлайна.

```gdscript
enum Decision { CONTINUE, COMPLETE, CANCEL_CLOCK_ANOMALY }
static func evaluate(planned_ms: int, start_utc_ms: int, deadline_utc_ms: int,
    monotonic_anchor_ms: int, anchor_boot_id: String,
    now_wall_ms: int, now_mono_ms: int, now_boot_id: String) -> Dictionary
# -> {decision: Decision, elapsed_ms: int, remaining_ms: int,
#     end_utc_ms: int, reanchor: bool}
```
(Обёртка `evaluate_session(session, clock)` допускается; поля и смысл те же.)

Политика (детерминированная, консервативная):
1. **Та же загрузка** (`now_boot_id == anchor_boot_id`, `anchor_boot_id != "unknown"`, `now_mono_ms >= monotonic_anchor_ms`):
   - `elapsed_ms = now_mono_ms - monotonic_anchor_ms`; монотонный источник авторитетен.
   - `elapsed_ms >= planned_ms` → `COMPLETE`, `end_utc_ms = deadline_utc_ms` (не `now_wall_ms`), `remaining_ms = 0`.
   - Иначе `CONTINUE`, `remaining_ms = planned_ms - elapsed_ms`, `reanchor = false`.
   - **Смена часов/таймзоны на той же загрузке не влияет на таймер**: прыжок UTC вперёд не завершает сессию раньше, назад — не продлевает. `zone_id` — только метка для отчётов; `start_utc_ms`/`deadline_utc_ms` не перезаписываются.
2. **Reboot / смена загрузки / монотонный откат** (`now_boot_id != anchor_boot_id` или `boot_id == "unknown"`, или `now_mono_ms < monotonic_anchor_ms`):
   - База — зафиксированный UTC deadline: `wall_elapsed = now_wall_ms - start_utc_ms`.
   - `now_wall_ms >= deadline_utc_ms` → `COMPLETE`, `end_utc_ms = deadline_utc_ms` (просрочка не добавляет минут; награда одна).
   - `now_wall_ms < start_utc_ms` (часы ушли назад за старт — неоднозначно) → `CANCEL_CLOCK_ANOMALY` (`cancel_reason="clock_anomaly"`), 0 награды, остаток/лес/история прочих сессий не меняются; факт отмены пишется в историю.
   - `start_utc_ms <= now_wall_ms < deadline_utc_ms` → `CONTINUE`, `reanchor = true`: новый `monotonic_anchor_ms = now_mono_ms`, `boot_id = now_boot_id`, `remaining_ms = deadline_utc_ms - now_wall_ms` (клампится в `[0, planned_ms]`).
3. `"unknown"` boot_id: считается как смена загрузки (консервативно, по UTC deadline); на тестах и desktop поведение то же.
4. После `COMPLETE`/`CANCEL_CLOCK_ANOMALY` reanchor не нужен; `CONTINUE` с `reanchor=true` сохраняется в ближайшем коммите/anchor-записи. Запись anchor при resume допустима (идемпотентно), но не должна менять награду/остаток.
5. **Без двойной награды**: результат `evaluate` — только решение; фактическое завершение выполняет репозиторий идемпотентным коммитом по `session_id`. Повторный reconcile после коммита видит терминальную сессию и ничего не начисляет.

Остаточный риск (честно): после reboot при переводе часов вперёд в окне сессии UTC deadline может наступить раньше реального времени; защита — не более одной награды за сессию и фиксированные `planned_ms` минут. При rollback через reboot сессия консервативно отменяется без награды. Это задокументированная политика для F09.

## 5. Хранилище: атомарный JSON (минимальный вариант)

Выбор: **один JSON-документ состояния + temp + flush + atomic replace + .bak**, без SQLite и внешних зависимостей. Причина: весь коммит (сессия + награда + остаток + деревья + история + active_session) — один файл; атомарная замена даёт «всё или ничего» (D04), SQLite в Godot потребовал бы GDExtension/плагин.

Файлы (`user://living_forest/`; путь инъектируется в `SaveStore` для тестов):
- `state.json` — основной;
- `state.json.tmp` — временный;
- `state.json.bak` — предыдущая валидная версия;
- `state.json.corrupt-<unix_ms>` — отложенная повреждённая копия (не удалять молча).

Файлы: `src/data/save_store.gd` (`class_name SaveStore`), `src/data/state_codec.gd` (`class_name StateCodec`), `src/data/forest_repository.gd` (`class_name ForestRepository`).

```gdscript
# SaveStore
func _init(state_path: String = "user://living_forest/state.json") -> void
func load_state() -> Dictionary
# {ok: bool, state: Dictionary, source: "main"|"backup"|"fresh", recovered_corrupt: bool, error: String}
func save_state(state: Dictionary) -> bool
```
Запись `save_state`:
1. Валидировать `state` кодеком; при ошибке — `false`, диск не трогать.
2. Сериализовать конверт `{schema_version, checksum, state}` (`JSON.stringify` с сортировкой ключей; checksum — `HashingContext` MD5 по канонической строке `state`).
3. Открыть `tmp` (WRITE), записать, `flush()`, `close()`.
4. Заменить: если `state.json` существует — скопировать/переименовать в `.bak`; переименовать `tmp` → `state.json`. На Windows переименование поверх существующего файла может не сработать — использовать безопасную последовательность: `state.json` → `.bak` (переименование), `tmp` → `state.json`; при сбое между шагами восстановление берёт `.bak`. На Android/Linux `rename` атомарен в пределах каталога. Точную реализацию замены покрыть тестом (main+tmp+bak не остаётся в противоречии; при сбое на любом шаге загружается целая версия).
5. Вернуть `true` только после успешной замены.

Загрузка `load_state`:
- прочитать `state.json`, проверить JSON, `schema_version`, checksum, инварианты; при успехе `source="main"`;
- иначе прочитать `.bak` с той же проверкой → `source="backup"`, повреждённый main переименовать в `.corrupt-<ts>`;
- иначе `ok=false, source="fresh"` — новый пустой лес (seed генерируется), файлы не перезаписываются до первого явного save; повреждённые файлы сохранить как `.corrupt-*`;
- невалидный `tmp` игнорируется и удаляется при следующей записи.
Ограничение: `FileAccess.flush()` сбрасывает буферы Godot, но GDScript не даёт `fsync`; при внезапном отключении питания возможна потеря последнего коммита, `.bak` ограничивает потерю одной транзакцией. Это не менять без отдельного решения (SQLite/plugin).

`ForestRepository` (транзакции; `_init(store: SaveStore)`):
```gdscript
func load() -> Dictionary                      # восстановление + reconcile-данные
func get_state() -> Dictionary                 # копия/снимок state (только чтение)
func get_session(session_id: String) -> Dictionary
func begin_session(session: Dictionary) -> Dictionary           # {ok, error?}
func update_session_anchor(session_id: String, mono_ms: int, boot_id: String, remaining_ms: int) -> Dictionary
func commit_completed(session_id: String, end_utc_ms: int, reward_ctx: Dictionary, trees: Array) -> Dictionary
func commit_cancelled(session_id: String, reason: String, now_utc_ms: int, cancel_kind: String) -> Dictionary
func set_rest(rest: Dictionary) -> Dictionary
func clear_rest(rest_finished_ms: int) -> Dictionary
func update_settings(patch: Dictionary) -> Dictionary
```
Правила коммита:
- `commit_completed`: если `session_id` уже в `sessions` с `completed` → вернуть `{ok: true, idempotent: true, reward_count, reward_ids, reward_remainder_ms, end_utc_ms}` без записи. Если в `sessions` с `cancelled` или id неизвестен → `{ok:false, error}`. Иначе: вычислить `RewardPolicy.apply`, сгенерировать деревья через `TreePlacement.place_rewards`, собрать новое состояние (сессия в истории, `active_session=null`, `reward_remainder_ms`, деревья, `settings` не менять), **сначала записать на диск**, и только при успехе заменить рабочее состояние в памяти. При ошибке записи — память не менять, `{ok:false, error:"persist_failed"}`.
- `commit_cancelled`: аналогично; если сессия уже `completed` → вернуть сохранённый успех (дедлайн имеет приоритет, `ok:true, idempotent:true, outcome:"completed"`), награду не трогать; `cancelled` повторно — идемпотентно; остаток, деревья и прочие сессии не меняются; в историю пишется `cancelled` с `end_utc_ms = now_utc_ms` (для `clock_anomaly` — `start_utc_ms`, чтобы не приписывать минуты) и `successful_ms = 0`.
- `begin_session`: только если `active_session == null`; синхронно сохраняет сессию до планирования уведомления; иначе `{ok:false, error:"already_focusing"}`.
- Все изменяющие методы возвращают `Dictionary` с `ok`; ошибка записи не оставляет частичных изменений в памяти и на диске.
- Идемпотентный ключ: `session_id` (терминальный статус в `sessions` — ledger). Отдельные `committed_*` карты не нужны.

`TreePlacement` (`src/core/tree_placement.gd`, `class_name TreePlacement`):
```gdscript
static func place_rewards(forest: Dictionary, session_id: String, species: String,
    count: int, planted_utc_ms: int) -> Array
# -> Array[Dictionary] (ForestTree.to_dict()); детерминированно, без пересечений,
#   в пределах bounds; этап 002 — простая сетка/спираль; этап 004 заменит генератор.
```
Детерминизм: одинаковые вход и `forest.seed` → одинаковые координаты и `variation_seed`; существующие деревья не сдвигаются и не перегенерируются.

## 6. Android adapter: минимальный честный путь (API 34)

Файл-обёртка в игре: `src/android/android_bridge.gd` (`class_name AndroidBridge`), без жёсткой зависимости ядра от Android: контроллер получает объект с методами-интерфейсом и при `Engine.has_singleton("LivingForestAndroid") == false` (desktop/headless/без плагина) работает как no-op заглушка. Контракт методов и результатов:
```gdscript
func is_available() -> bool
func get_elapsed_realtime_ms() -> int          # elapsedRealtime (BOOTTIME, включает сон); иначе -1
func get_boot_id() -> String                   # "" если недоступно
func has_notification_permission() -> bool
func request_notification_permission() -> void # асинхронно; результат придёт при resume/повторном запросе
func can_schedule_exact() -> bool
func schedule_focus_end(session_id: String, trigger_at_utc_ms: int, title: String, body: String) -> String
# -> "scheduled_exact" | "scheduled_inexact" | "no_permission" | "unavailable"
func cancel_focus_end(session_id: String) -> void
```
`on_session_started` в контроллере: после успешного `begin_session` вызвать `schedule_focus_end` (если `settings.notifications_enabled`), результат сохранить в snapshot (`notification_status`), но **никогда не блокировать и не отменять сессию** из-за адаптера. При `completed`/`cancelled` — `cancel_focus_end`.

Что реально нужно на Android API 34:
- **Разрешение POST_NOTIFICATIONS** (runtime, Android 13+): объявить `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>` в манифесте; запрос только из Activity (`requestPermissions`), результат — по `onRequestPermissionsResult`/повторной проверке. Без разрешения `notify()` не показывает уведомление (не крашит). Если пользователь отказал дважды — система больше не показывает диалог, предупреждать и отправлять в настройки приложения; сессия работает.
- **Точный alarm**: `SCHEDULE_EXACT_ALARM` — special access; на Android 14 (API 34) для новых установок при targetSdk 33+ **не выдаётся по умолчанию**. Проверять `AlarmManager.canScheduleExactAlarms()`; если true — `setExactAndAllowWhileIdle(RTC_WAKEUP, triggerAt, pendingIntent)`; иначе — fallback `setAndAllowWhileIdle(...)` (неточный, в Doze может задержаться до maintenance window — обещать точность нельзя). Опционально кнопка «Разрешить точные будильники» → `ACTION_REQUEST_SCHEDULE_EXACT_ALARM` (пользователь решает сам). `USE_EXACT_ALARM` не использовать (политика Play, не наш профиль). Отзыв разрешения системой отменяет будущие точные alarm — перепланировать при resume.
- **Канал уведомлений** (API 26+): создать `NotificationChannel` с importance (high/default) при первом использовании; малый иконный ресурс (монохромный silhouette) обязателен, иначе уведомление не покажется; `PendingIntent` на запуск `GodotApp` с `FLAG_IMMUTABLE`; фиксированный `notification_id` (hash от session_id) — повторная публикация не плодит дубли; `setAutoCancel(true)`.
- **Receiver**: `android:exported="false"` broadcast receiver, который по alarm ставит уведомление (текст «Фокус завершён» и т.п.) без запуска GDScript. После `Force Stop` система отменяет alarm и receiver не получит событие до следующего запуска приложения — **не обещать** срабатывание; на следующем запуске `reconcile()` доначисляет результат по данным сессии.
- **Doze / блокировка**: будильник с exact-разрешением срабатывает в Doze (`setExactAndAllowWhileIdle`); неточный — с задержкой; сам таймер от уведомления не зависит. Уведомление — best-effort, истина — состояние сессии и `reconcile()` при `NOTIFICATION_APPLICATION_PAUSED/RESUMED`, `WM_RESUMED`, старте.
- **Godot lifecycle**: `_notification(NOTIFICATION_APPLICATION_PAUSED)` / `_notification(NOTIFICATION_APPLICATION_RESUMED)` (и `NOTIFICATION_WM_CLOSE_REQUEST`/`WM_GO_BACK_REQUEST` при необходимости) в `app.gd` вызывают `controller.reconcile()`. В фоне рендер не требуется, таймер не зависит от кадров.

Путь реализации (без преждевременных обещаний):
1. **Godot 4.4.1 не имеет AndroidRuntime singleton** (в 4.4 документирован только `JavaClassWrapper`; `AndroidRuntime` появился в более новых версиях) — получать Activity/Context через `JavaClassWrapper` в 4.4 недокументированно и ненадёжно. Поэтому надёжный путь — **Android plugin v2 (Kotlin/Java) + Gradle build**: GodotPlugin-синглтон `LivingForestAndroid`, манифест с разрешениями/receiver, `export_presets` с `gradle_build/use_gradle_build=true`, установленный project-local Android build template. Это требует project-local `android/build/` (не глобальная установка), Gradle-кэша (`GRADLE_USER_HOME=.tools/gradle` или аналог) и, вероятно, NDK/CMake по требованиям Godot 4.4 к Gradle-сборке — **точный список подтверждает dev-2 спайком**; при нехватке компонентов сообщить тимлиду, не ставить глобально.
2. Fallback без Gradle: `AndroidBridge` в режиме `unavailable` (сессия, награда, reconcile, предупреждение в UI работают; уведомлений нет). Если спайк JavaClassWrapper в 4.4.1 на эмуляторе докажет получение Context и постановку alarm без плагина — допустимо как оптимизация, но не как обязательство; при неудаче не тратить время.
3. Проверка: unit-тесты контракта адаптера (no_permission/unavailable не ломают сессию) + ручная/эмуляторная проверка F07/F10 с доказательствами (logcat, `adb shell dumpsys notification`, `dumpsys alarm`); Force Stop и Doze — честно фиксировать как проверенные/непроверенные.

## 8. Привязка UI (для dev-2)

UI (`src/presentation/**`) общается только с `FocusController` (создаёт его `LFApp`); в `ForestRepository`/`SaveStore` из UI не ходить. Дополнительные read-методы контроллера (реализует dev-1, контракт обязателен):
```gdscript
func get_settings() -> Dictionary          # копия AppSettings (все поля из раздела 1)
func get_history() -> Array                # копии терминальных FocusSession, новые первыми
                                           # (start_utc_ms desc, при равенстве id desc)
func get_categories() -> Array             # копии FocusCategory
func get_last_result() -> Dictionary       # результат последнего completed/cancelled или {}
```
Списки и константы для UI (не хардкодить в экранах):
- `FocusSession.SPECIES: Array[String] = ["pine", "oak", "birch"]` — все доступны сразу, без замков;
- `FocusSession.SPECIES_LABELS := {"pine": "Сосна", "oak": "Дуб", "birch": "Берёза"}`;
- `AppSettings.DEFAULT_FOCUS_MS = 1_500_000`, `AppSettings.DEFAULT_REST_MS = 300_000`, `AppSettings.DEFAULT_SPECIES = "pine"`;
- `AppSettings.PRESETS := [{"id": "15_5", "focus_ms": 900_000, "rest_ms": 300_000}, {"id": "25_5", "focus_ms": 1_500_000, "rest_ms": 300_000}, {"id": "50_10", "focus_ms": 3_000_000, "rest_ms": 600_000}, {"id": "90_20", "focus_ms": 5_400_000, "rest_ms": 1_200_000}]` (R05, рабочие пресеты UI; не жёсткие пределы).
- Выбор вида/длительности в UI: `update_settings({"selected_species": "oak", "focus_duration_ms": 1_500_000, "selected_category_id": ""})` (сохраняет последний выбор до старта) либо сразу `start_focus("oak", 1_500_000, "")` — `start_focus` сам сохраняет валидные species/duration/category в settings в том же коммите, что и `begin_session`.
- `get_snapshot()` дополнительно всегда содержит `settings: Dictionary`, `species_list: Array`, `species_labels: Dictionary` (плюс поля из раздела 10). `progress` — float 0.0..1.0 (`1.0 - remaining_ms / planned_ms`, клампится; в `completed` = 1.0, в `cancelled` — значение на момент отмены; в `idle` = 0.0); `remaining_ms` — int ≥ 0 (в `resting` — остаток отдыха, в `rest_finished`/`idle` — 0); `planned_ms` — длительность активного фокуса или отдыха, иначе 0.
- `update_settings(patch)` возвращает `{ok: bool, error?: String, settings?: Dictionary}`; при ошибке валидации (`invalid_duration`/`invalid_species`/`unknown_setting`) ничего не сохраняет. `start_rest(-1)` берёт `settings.rest_duration_ms`.
- UI не вызывает `reconcile()` в каждом кадре: только при старте, `NOTIFICATION_APPLICATION_RESUMED`/`WM_RESUMED`, `NOTIFICATION_APPLICATION_PAUSED` и по таймеру UI (для перерисовки `remaining_ms` из `get_snapshot()`; сам `get_snapshot()` — чистое чтение без записи на диск, поэтому его можно звать каждый кадр/раз в 0.25 с; `reconcile()` пишет на диск только при терминальном переходе).
- После `session_completed`/`session_cancelled`/`rest_changed` UI перечитывает `get_snapshot()` и `get_history()`; `last_result` доступен до следующего старта/dismiss.

## 10. Раскладка файлов и сигнатуры (без конфликтов)

Правило: dev-1 владеет только `src/core/**`, `src/controllers/**`, `src/data/**`, `tests/dev_core/**`; dev-2 — только `src/presentation/**`, `src/forest/**`, `src/android/**`, `tests/dev_ui/**`, `export_presets.cfg`, `project.godot` (если нужны настройки), `android/**` (плагин/шаблон); tester — `tests/stage_002/**`, `tests/harness/**`, `tools/test-*.ps1` (если нужен запуск). Никто не редактирует чужие файлы; общие изменения — через тимлида. `src/core/.gitkeep` и т.п. можно удалить владельцу. Внешние имена `class_name` — глобальны, поэтому префиксы/имена зафиксированы ниже.

### dev-1
| Файл | class_name | Назначение |
|---|---|---|
| `src/core/focus_session.gd` | `FocusSession` | модель + `to_dict/from_dict/static create(...)` |
| `src/core/forest_state.gd` | `ForestState` | модель леса |
| `src/core/forest_tree.gd` | `ForestTree` | модель дерева |
| `src/core/focus_category.gd` | `FocusCategory` | категория |
| `src/core/app_settings.gd` | `AppSettings` | настройки |
| `src/core/rest_timer.gd` | `RestTimer` | таймер отдыха |
| `src/core/save_state.gd` | `SaveState` | корневой документ + инварианты |
| `src/core/validation.gd` | `LFValidation` | `static func validate_duration_ms(ms) -> Dictionary`, `validate_species`, `validate_settings_patch` |
| `src/core/reward_policy.gd` | `RewardPolicy` | R01@1 |
| `src/core/time_policy.gd` | `TimePolicy` | часы/reboot/clock-change |
| `src/core/clock.gd` | `Clock` | базовый интерфейс (виртуальные методы) |
| `src/core/system_clock.gd` | `SystemClock` | системные UTC/mono/boot_id |
| `src/core/focus_fsm.gd` | `FocusFsm` | чистые переходы/проверки состояний |
| `src/core/tree_placement.gd` | `TreePlacement` | детерминированное размещение |
| `src/data/state_codec.gd` | `StateCodec` | JSON+checksum+schema |
| `src/data/save_store.gd` | `SaveStore` | атомарная запись/загрузка |
| `src/data/forest_repository.gd` | `ForestRepository` | транзакции/идемпотентность |
| `src/controllers/focus_controller.gd` | `FocusController` (extends Node) | оркестрация; сигналы `state_changed(snapshot)`, `session_started(session)`, `session_completed(result)`, `session_cancelled(result)`, `rest_changed(rest)`, `notification_warning(code)` |

`FocusController` (полные сигнатуры):
```gdscript
func _init(clock: Clock, repository: ForestRepository, bridge = null) -> void
func reconcile() -> Dictionary         # {state, changed, outcome?}
func get_state_name() -> String        # idle|focusing|completed|cancelled|resting|rest_finished
func get_snapshot() -> Dictionary      # {state, active_session, active_rest, remaining_ms, planned_ms, progress,
                                       #  reward_remainder_ms, tree_count, notification_status, last_result, error?}
func start_focus(species: String, duration_ms: int, category_id: String = "") -> Dictionary
func cancel_focus() -> Dictionary      # {ok, outcome: "cancelled"|"completed", result?}
func dismiss() -> void                 # терминальное состояние -> idle
func start_rest(duration_ms: int = -1) -> Dictionary   # -1 => settings.rest_duration_ms
func stop_rest() -> Dictionary
func update_settings(patch: Dictionary) -> Dictionary
```
`get_snapshot()` сам вызывает `TimePolicy` для remaining (без записи); `reconcile()` — точка правды при resume/старте/тике таймера.

### dev-2
| Файл | class_name | Назначение |
|---|---|---|
| `src/presentation/app.gd` | `LFApp` | композиционный корень; создаёт `SystemClock`, `SaveStore`, `ForestRepository`, `FocusController`, `AndroidBridge`; lifecycle-нотификации → `reconcile()`; связывает UI; единственный владелец `src/presentation/main.tscn` |
| `src/presentation/focus_screen.gd` / `.tscn` | `FocusScreen` | MM:SS, круг/полоса прогресса, саженец/сцена роста, выбор вида/длительности, явная отмена с подтверждением, кнопка «Начать отдых» после завершения |
| `src/presentation/ui_format.gd` | `UIFmt` | `static func mmss(ms: int) -> String`, `progress(remaining_ms, planned_ms) -> float` |
| `src/presentation/history_screen.gd` / `settings_screen.gd` | `HistoryScreen`, `SettingsScreen` | заглушки/минимальные экраны по необходимости (не обязательны для gate 002) |
| `src/forest/diorama.gd` / `.tscn` (обновление существующего) | `Diorama` | показ деревьев из снимка репозитория; на 002 допустим упрощённый low-poly; `diorama_placeholder.gd` заменить/оставить только как визуальную заглушку |
| `src/forest/tree_visual.gd` | `TreeVisual` | процедурное дерево по species/variation_seed (этап 002 — минимальное; этап 003 — baseline) |
| `src/android/android_bridge.gd` | `AndroidBridge` | интерфейс из раздела 6; no-op при отсутствии плагина |
| `android/**` (если спайк одобрен) | — | Kotlin/Java plugin v2 `LivingForestAndroid`, receiver, manifest с POST_NOTIFICATIONS/SCHEDULE_EXACT_ALARM, иконка уведомления |

`LFApp` подключает `FocusController` к UI; `focus_screen.gd` не содержит бизнес-логики наград/времени. `main.tscn` на 002: заменяет заглушку foundation на рабочий экран фокуса (кнопка «Начать фокус», выбор вида/длительности, затем экран таймера). UI-тексты — русские; зоны нажатия ≥ 48 dp; safe area через `DisplayServer.get_display_safe_area()` при необходимости.

### tester
`tests/harness/test_runner.gd` (минимальный headless-раннер без внешних зависимостей), `tests/stage_002/test_f01_f11.gd` (или по файлу на тест), `TestClock` в `tests/harness/test_clock.gd` (реализует `Clock`: управляемые wall/mono/boot_id), `FakeBridge` (управляемые `no_permission`/`unavailable`/`scheduled_*`). Запуск headless Godot 4.4.1 с `--script`; отчёт PASS/FAIL/BLOCKED с доказательствами. Автотесты не заменяют F07/F10 на устройстве/эмуляторе.

## 9. Матрица тестов F01–F11 (ожидаемые результаты)

Все тесты — с инъецируемыми `TestClock` (wall/mono/boot_id), `SaveStore` с временным путём и `FakeBridge`; ожидается детерминированный результат. «+10 мин» = сдвиг `mono_ms` на 600_000 (та же загрузка) и `wall_utc_ms` на те же 600_000, если не сказано иное.

| ID | Шаги | Ожидаемый результат |
|---|---|---|
| F01 | start 25 мин; advance 1_499_999 мс → reconcile; advance 1 мс → reconcile | до дедлайна `focusing`; на дедлайне `completed`; `reward_count=1`, `reward_ids=["tree:<sid>:0"]`, remainder 0; в `sessions` одна completed с `successful_ms=1_500_000`, `end_utc_ms=deadline`; `trees.size()=1`; `active_session=null`; после save+reload состояние то же |
| F02 | start 50 → deadline; затем 15 → deadline → 10 → deadline; отдельно 40 → deadline → 10 → deadline (чистый профиль) | 50: 2 дерева, remainder 0; 15: 0 деревьев, remainder 900_000; +10: 1 дерево, remainder 0; 40: 1 дерево, remainder 900_000; +10: 2-е дерево (суммарно 2), remainder 0; ordinals 0,1; ID деревьев уникальны; старые деревья не изменились |
| F03 | start 25; advance 10 мин; cancel | `cancelled`, `cancel_reason="user"`, 0 новых деревьев, remainder и массив старых деревьев побайтно равны до/после, `successful_ms=0`, в истории есть cancelled; сумма успешных минут не изменилась; повторный `reconcile`/`cancel_focus` — идемпотентный no-op |
| F04 | start 25 → deadline → complete; повторно `reconcile()` и `commit_completed(sid, ...)`; затем `start_focus` дважды подряд | повторные завершения не меняют reward_count/remainder/trees (idempotent=true); второй `start_focus` при `focusing` отвергнут `already_focusing`; активная сессия одна; новая сессия после completed получает новый id и не трогает награду старой |
| F05 | (a) start 25, advance ровно 1_500_000, вызвать `cancel_focus()`; (b) start 25, advance 1_499_999, `cancel_focus()`; (c) start 25, advance >deadline, `cancel_focus()` | (a),(c): приоритет дедлайна → ровно один `completed`, 1 дерево, cancelled-записи нет; (b): `cancelled`, 0 наград; во всех случаях в истории ровно одна терминальная запись |
| F06 | `start_focus("pine", 0/-1/1.5/NaN/86_400_001/"abc")`; двойной `start_focus` в одном тике; `start_rest(0/-5)`; невалидный species; `start_focus` при `focusing` | все недопустимые значения отвергнуты (`invalid_duration`/`invalid_species`), состояние и файл не изменились; из двух валидных стартов принят один, вторая ошибка `already_focusing`; `active_session` одна |
| F07 | start 25; симулировать lifecycle pause/resume без изменения mono/wall; затем advance mono+wall на 25 мин без промежуточных кадров; reconcile через `NOTIFICATION_APPLICATION_RESUMED`; Android-часть — на устройстве/эмуляторе: разрешение выдано, alarm запланирован, экран заблокирован/свёрнут/Doze | headless: `completed` ровно по дедлайну, независимо от кадров/пауз; `cancel_focus_end` вызван; на Android: уведомление приходит в пределах документированных ограничений (exact/inexact, Doze) — иначе BLOCKED/частично с доказательством; таймер корректен в любом случае |
| F08 | (a) start 25, advance 10, убить процесс (новый Controller/Repository на том же файле) → reconcile; advance 15 → reconcile; (b) start 25, advance >deadline, «убить», новый процесс → reconcile; reload; (c) повторный reload после коммита | (a) `focusing` восстановлен, remaining 15 мин, после дедлайна один `completed`, 1 дерево; (b) ровно один `completed`, `end_utc_ms=deadline`, 1 дерево, нет пропавших деревьев; (c) награда не удваивается, состояние стабильно; без активной сессии при старте — `idle`/`completed` согласовано |
| F09 | (a) та же загрузка: wall +2 ч (или −2 ч), mono +10 мин; затем mono до дедлайна; (b) смена boot_id, wall = deadline + 5 мин; (c) смена boot_id, wall = start + 10 мин; (d) смена boot_id, wall < start_utc; (e) смена zone_id/таймзоны | (a) таймер по mono: нет раннего завершения/продления; `completed` на mono-дедлайне, `end_utc_ms=deadline`; (b) один `completed`, `successful_ms=planned_ms` (не +5 мин), 1 награда; (c) `focusing` с remaining = deadline − wall, новый anchor, затем завершение по новому mono-дедлайну; (d) `cancelled` `clock_anomaly`, 0 наград, remainder/лес не изменились, факт в истории; (e) UTC/zone не ломают результат, `zone_id` сохранён в сессии |
| F10 | `FakeBridge` возвращает `no_permission` (и отдельно `unavailable`); start 25; request permission → отказ; advance до дедлайна | сессия стартует и завершается успешно; `notification_status` показывает `no_permission`/`unavailable`; UI получает предупреждение (сигнал/поле snapshot) без краша; награда и история корректны; `cancel_focus_end` не падает; реальный отказ в разрешении на устройстве — сессия работает (эмулятор/устройство — с доказательством) |
| F11 | start 25 → deadline → reconcile (completed); advance 1 ч без вызова start_rest; затем `start_rest(5 мин)`, advance 5 мин; затем `start_focus` из resting; отдельно `stop_rest` | после завершения состояние `completed`, не `resting`; отдых не стартует сам; за отдых 0 деревьев/0 наград/remainder и история не меняются; по истечении → `rest_finished`; `start_focus` из `resting` → `focusing`, отдых завершён без награды; `stop_rest` → `rest_finished` |

Дополнительно (не входят в F-матрицу, но обязательны для D04-задела): сбой `save_state` (инъекция ошибки) не меняет память; повреждённый `state.json` → загрузка из `.bak` с сохранением `.corrupt-*`; отсутствие обоих файлов → `fresh`; checksum mismatch → backup/fresh; невалидная версия RewardPolicy отвергается; `commit_completed` для неизвестного/чужого `session_id` отвергается.

## 11. Открытые вопросы и риски

- R01 (1 дерево/25 мин, перенос остатка) — рабочее допущение, не подтверждено пользователем; вынесено в `RewardPolicy` с версией `R01@1`.
- Точные пределы длительностей и свободный режим (R05) не согласованы: контракт проверяет только положительность/целостность/≤24 ч.
- Android-плагин v2 требует Gradle build → возможна доустановка NDK/CMake и сеть для Gradle-зависимостей; решает спайк dev-2, глобальные установки не делать.
- `Time.get_ticks_msec()` без Android-адаптера не включает deep sleep; при наличии адаптера использовать `elapsedRealtime`. До подтверждения адаптера поведение F07/F09 на Android опирается на UTC deadline и reconcile.
- Нет `fsync` в GDScript: атомарность обеспечивается temp+replace+.bak, но не гарантируется при отключении питания; это документированное ограничение, не обещание.

## 12. Реализованные отклонения и решения тимлида (2026-12-28)

Сверено с фактическим кодом dev-1 (`src/controllers/focus_controller.gd`, `src/data/forest_repository.gd`, `src/data/save_store.gd`, `src/core/reward_policy.gd`, `src/core/forest_tree.gd`, `src/core/focus_session.gd`) и тестами (`tests/unit/**`, `tests/harness/**`, `tests/stage_002/**`). **Раздел синхронизирован с кодом после правки dev-1 по `.bak`**; при расхождении с текстом разделов 1–11 приоритет у этого раздела.

1. **Канонический API dev-1**:
   - `FocusController.new(clock_ref = null, repository_ref = null, bridge_ref = null)` — все аргументы опциональны; по умолчанию `SystemClock.new()`, `ForestRepository.new(SaveStore.new())`, `bridge = null`. Каталог/путь хранилища задаётся через `SaveStore`: `FocusController.new(clock, ForestRepository.new(SaveStore.new(state_path)), bridge)` (в тестах — `state_path = <dir>/state.json`). Конструктор вызывает `repository.load()` и синхронизирует FSM из состояния. Отдельного параметра `store_dir` нет.
   - Состояние: `FocusController.get_state_name() -> String` (`idle|focusing|completed|cancelled|resting|rest_finished`); `FocusController.get_snapshot() -> Dictionary`; `ForestRepository.get_state() -> Dictionary` (копия сырого доменного состояния). `get_snapshot()` возвращает ключи: `state`, `active_session`, `active_rest`, `remaining_ms`, `planned_ms`, `progress`, `reward_remainder_ms`, `tree_count`, `forest`, `settings`, `species_list`, `species_labels`, `notification_status`, `notification_warning`, `last_result`.
   - `RewardPolicy.apply(remainder_ms, completed_planned_ms, version = VERSION) -> Dictionary`: `{ok: bool, error: String, reward_count: int, new_remainder_ms: int, version: String}`. При ошибке `ok=false`, `error ∈ {invalid_remainder, invalid_duration, unknown_policy_version}`, `reward_count=0`; `VERSION = "R01@1"`, `UNIT_MS = 1_500_000`. Полей `valid/plants` нет.
   - ID дерева: `ForestTree.make_id(session_id, ordinal) -> "tree:<sid>:<ordinal>"` (например, `tree:s_ab12…:0`); `variation_seed = ForestTree.variation_for(forest_seed, session_id, ordinal)`.
   - Виды и подписи: `FocusSession.SPECIES = ["pine", "oak", "birch"]`, `FocusSession.SPECIES_LABELS = {"pine": "Сосна", "oak": "Дуб", "birch": "Берёза"}`.
2. **F09(d)**: после reboot/смены загрузки при `wall_now < start_utc_ms` (откат часов) `TimePolicy` возвращает `CANCEL_CLOCK_ANOMALY`; контроллер коммитит `cancelled` с `cancel_reason = "clock_anomaly"`, `successful_ms = 0`, `reward_ids = []`, `reward_count = 0`, `end_utc_ms = start_utc_ms` (минуты не приписываются), награда 0, остаток/лес/прочие сессии не меняются, факт пишется в историю; повторный `reconcile()` идемпотентен.
3. **Reboot + CONTINUE (reanchor)**: если после смены загрузки `start_utc_ms <= wall_now < deadline_utc_ms`, `reconcile()` вызывает `repository.update_session_anchor(session_id, clock.mono_ms(), boot_id, ev.remaining_ms)`. Репозиторий сохраняет `monotonic_anchor_ms = mono_ms - (planned_ms - clamp(remaining_ms, 0, planned_ms))` (якорь сдвинут на уже прошедшее время, чтобы остаток продолжал убывать от нового монотонного якоря) и новый `boot_id`; запись атомарная. `remaining_ms = deadline_utc_ms - wall_now`, клампится в `[0, planned_ms]`; дальнейший отсчёт — по новому монотонному якорю (F09(c), F08(a)).
4. **Успешное завершение**: `end_utc_ms = deadline_utc_ms` (просрочка reconcile не добавляет минут), `successful_ms = planned_ms`, `planted_utc_ms` деревьев = `deadline_utc_ms`. Повторный `commit_completed`/`reconcile` по терминальному `session_id` идемпотентен.
5. **`.bak` (SaveStore; класса `LocalStore` в коде нет)**: **после первой успешной записи создаются и `state.json`, и валидная копия `state.json.bak`** (через temp+rename: `tmp`→`state.json`, затем проверенная запись `state.json.bak.tmp`→`state.json.bak`, если `.bak` ещё нет). При последующих успешных заменах — ротация: предыдущий `state.json` переименовывается в `state.json.bak` (старый `.bak` удаляется), затем `tmp` → `state.json`; таким образом `.bak` всегда содержит предыдущую валидную версию (на первой записи — копию первой версии). Загрузка: `state.json` → `.bak` → `fresh`; повреждённый файл сохраняется как `state.json.corrupt-<unix_ms>`; при отсутствии `.bak` и валидном `state.json` — нормальный `source="main"`. Подтверждено unit-тестами: «bak created after first successful write», «first bak is valid envelope», «corrupt main after first write -> backup keeps data», «bak exists after second save» (ротация main→bak); unit-тесты — 899/899 PASS. §12 синхронизирован с кодом после правки dev-1 по `.bak` (блок первой `.bak`-копии в `save_state`).
6. **Фактические пути тестов**: dev-1 — `tests/unit/**` (`run_core_tests.gd`, `test_models.gd`, `test_reward_policy.gd`, `test_focus_fsm.gd`, `test_time_policy.gd`, `test_repository.gd`, `test_focus_controller.gd`, `test_case.gd`, `fake_clock.gd`, `fake_bridge.gd`); dev-2 — `tests/dev_ui/**` (`test_ui_flow.gd`, `capture_screens.gd`, `fake_android_bridge.gd`, `test_clock.gd`, `probe_draw.gd`); tester — `tests/harness/**` (`test_runner.gd`, `harness.gd`, `test_clock.gd`, `fake_bridge.gd`) и `tests/stage_002/**` (`test_00_harness.gd`, `test_01_storage.gd`, `test_02_app.gd`, `test_focus_f01_f11.gd`, `fixtures/focus_stage002.json`); общий smoke — `tests/smoke_test.gd`; запуск — `tools/test-acceptance.ps1`.
7. **Android adapter**: поставляется no-op `AndroidBridge` (`src/android/android_bridge.gd`, `class_name AndroidBridge`, `RefCounted`): оборачивает опциональный синглтон `"LivingForestAndroid"`; при его отсутствии (desktop/headless/prebuilt-шаблон без Gradle) все методы безопасны: `is_available() = false`, `get_elapsed_realtime_ms() = -1`, `get_boot_id() = ""`, `has_notification_permission() = false`, `request_notification_permission()` — no-op, `can_schedule_exact() = false`, `schedule_focus_end(...) = "unavailable"`, `cancel_focus_end(...)` — no-op. Контроллер при `bridge == null` или статусе `unavailable`/`no_permission` выставляет `notification_status`, испускает `notification_warning` и не блокирует сессию (F10). Исходники Android plugin v2 уже лежат в `src/android/plugin/**` (`LivingForestAndroid.kt`, `FocusAlarmReceiver.kt`, `AndroidManifest.xml`, `ic_stat_leaf.xml`, export plugin; методы Kotlin — camelCase, напр. `scheduleFocusEnd`, `cancelFocusEnd`, `getElapsedRealtimeMs`, `getBootId`, `hasNotificationPermission`, `requestNotificationPermission`, `canScheduleExact`). При этом `export_presets.cfg` всё ещё `gradle_build/use_gradle_build=false` и `permissions/post_notifications=false`; включение Gradle build/plugin v2 в экспорт — ожидается от dev-2 после спайка, без глобальных установок и с докладом тимлиду о необходимых компонентах (NDK/CMake/Gradle/сеть).
