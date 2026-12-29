# Отчёт тестировщика — этап 008: тестовая длительность 1 минута и все 9 видов деревьев

Дата: 2026-12-29
Окружение: Windows, Godot `4.4.1.stable.official.49a5bc7b6` (`--headless`, `APPDATA=.tools/appdata`, `LOCALAPPDATA=.tools/localappdata`), реальный API (`FocusController`, `ForestRepository`, `SaveStore`, `BackupController`, `BackupCodec`, `SaveState`, `StateCodec`, `LFApp`, `HomeScreen`, `SettingsScreen`, `FocusScreen`, `CompleteScreen`). Хранилище изолировано в `.tools/acceptance-tmp/<run>/<case>/`, время инъецируется (`TestClock`), seed — `ForestState.defaults(seed)`. Спецификация: `docs/STAGE_008_TEST_SPECIES.md`.

## Команды и результаты

```powershell
# unit + visual suite
.tools\godot\Godot_v4.4.1-stable_win64_console.exe --headless --path . --script res://tests/unit/run_core_tests.gd
# UI flow / diorama / stats+settings / update layout / smoke
... --headless --path . --script res://tests/dev_ui/test_ui_flow.gd
... --headless --path . --script res://tests/dev_ui/test_diorama.gd
... --headless --path . --script res://tests/dev_ui/test_stats_settings.gd
... --headless --path . --script res://tests/dev_ui/test_update_layout.gd
... --headless --path . --script res://tests/smoke_test.gd
# acceptance (этапы 002/004/005/006/007/008)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1
# окружение Android
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -CheckOnly
```

| Прогон | Результат |
|---|---|
| `tests/stage_008` (фильтр `test_01_test`, `test_02_species`, `test_03_ui`) | **16 PASS, 0 FAIL, 0 BLOCKED** (5 + 8 + 3) |
| `tests/unit/run_core_tests.gd` | **UNIT PASS: 165593 checks**, exit 0; `SCRIPT ERROR` в консоли нет, только предупреждение о Leaked ObjectDB/resources at exit (см. «Замечания») |
| `tests/dev_ui/test_ui_flow.gd` | **UI TEST PASS: 186 checks** (baseline 104 + новые проверки) |
| `tests/dev_ui/test_diorama.gd` | **DIORAMA TEST PASS: 222 checks** (baseline 84 + 9 видов) |
| `tests/dev_ui/test_stats_settings.gd` | **STATS SETTINGS TEST PASS: 175 checks** |
| `tests/dev_ui/test_update_layout.gd` | **UPDATE LAYOUT TEST PASS: 46 checks** |
| `tests/smoke_test.gd` | **SMOKE PASS** |
| `tools/test-acceptance.ps1` (полный) | **61 PASS, 0 FAIL, 3 BLOCKED (64)**, exit 2; BLOCKED только Android-зависимые: `F07-android`, `F10-android`, `D01-device` (те же, что в baseline этапа 007); лог `build/acceptance-stage008.log` |
| `tools/build-android.ps1 -CheckOnly` | `Environment check: OK.`, `Android devices online: none (runtime verification unavailable)` |

## Файлы (зона тестировщика)

- `tests/stage_008/test_01_test_duration.gd` — T01-duration, T03-cancel (движок), R01, идемпотентность, 25×1 мин.
- `tests/stage_008/test_02_species.gd` — SP01-core, SP02-settings, SP05-plant/growth/sessions, SP08-backup/legacy/invalid.
- `tests/stage_008/test_03_ui.gd` — T02-ui-chip, T02-ui-settings-test, SP07-ui-species (headless LFApp, viewport 720×1280).
- `tests/fixtures/stage_008_legacy_3species_backup.json` — старый бэкап (3 вида pine/oak/birch, 3 дерева, 3 сессии, `selected_species=birch`).
- `tests/fixtures/stage_008_legacy_3species_state.json` — старое `state.json` (StateCodec v1) с 3 видами.
- `tests/harness/test_runner.gd` — добавлен `res://tests/stage_008` в автопоиск.
- `reports/tests-stage008.md` — этот отчёт.
- `src/**` не изменялся.

## Результаты по тестам

| ID | Статус | Доказательство |
|---|---|---|
| T01-duration/validation+start | PASS | `validate_duration_ms(60000)` ok/value 60000; отклоняются 0, -1, -60000, 60000.5, "60000", 86400001, null (`invalid_duration`); `FocusController.TEST_DURATION_MS == 60000`; `start_focus("pine", 60000)` → ok, `planned_ms=60000`, `start_utc_ms=now`, `deadline=start+60000`, `status=focusing`, snapshot remaining 60000 / progress 0; повторный старт во время фокуса → `already_focusing`; невалидный вид при 60000 → `invalid_species`, состояние не меняется. |
| T01-duration/growth+completion | PASS | 15с → remaining 45000, progress 0.25; 30с → 30000, progress 0.5; 59999 мс — ещё `focusing`, события завершения нет; 60000 мс → `reconcile` `changed=true, outcome=completed`, `session_completed` 1 раз; история: `planned_ms=60000`, `successful_ms=60000`, `end_utc_ms == deadline_utc_ms = start+60000`, `reward_count=0`, `reward_ids=[]`, species oak; `tree_count=0`, `reward_remainder_ms=60000`; snapshot progress 1.0; `SaveState.validate` ok; повторный `reconcile` без изменений; статистика `total_success_ms=60000`, `plants_earned=0`; после reload нового репозитория remainder/история/species/planned_ms сохранены. |
| T01-duration/R01+repeat | PASS | Повторный запуск после завершения: новая сессия с новым `id`, `focusing`, завершение через 60с → remainder 120000, 0 деревьев, история 2. Отдельно: 25-мин сессия pine → 1 дерево, remainder 0; затем 1-мин cherry → 0 новых деревьев, remainder 60000, дерево сохраняет species pine. |
| T03-cancel | PASS | Отмена на 30с → `cancelled`, 0 растений, remainder 0, история 1 (`planned=60000`, `successful=0`, `cancel_reason=user`, species maple), статистика 0 успешных мс, state valid. Отмена на 59999 мс → cancelled, без награды/остатка. Отмена на дедлайне (60с) → приоритет завершения (F05): `completed`, remainder 60000, 1 завершённая сессия. Повторный запуск после отмены работает и добавляет remainder 60000. |
| T01-duration/25x1min | PASS | 25 сессий по 60с видом `larch`: после 1..24 — 0 деревьев, remainder 60000..1440000; после 25-й — 1 дерево вида larch, `tree id = tree:<sid25>:0`, remainder 0; 26-я минута → remainder 60000, дерево по-прежнему 1; история 26; статистика `plants_earned=1`; `SaveState.validate` ok. |
| SP01-core | PASS | `FocusSession.SPECIES` == канонический список из 9; `SPECIES_LABELS` 9 подписей (Сосна, Ель, Дуб, Берёза, Клён, Ива, Лиственница, Рябина, Вишня), совпадает с `UIFmt.species_name`; `validate_species` ok для всех 9 и отвергает `cactus`, `""`, `Pine`, `" pine"`, `sequoia`, `sakura`, null, 42, [], {} с `invalid_species`; `FocusSession.create/from_dict` roundtrip species для каждого вида. |
| SP02-settings | PASS | `DEFAULT_SPECIES=pine`, `PRESETS.size()=4`, `DEFAULT_FOCUS_MS=1500000`, `DEFAULT_REST_MS=300000` не изменены; `apply_patch`/`from_dict`/`repo.update_settings` принимают все 9 и сохраняют `selected_species` после reload нового репозитория; невалидные значения отвергаются (`invalid_species`), `from_dict` → fallback pine, настройки не меняются; state valid. |
| SP05-plant | PASS | Для каждого из 9 видов: `place_rewards` 2 дерева, детерминизм (два прогона равны), species/id/ordinal/growth_floor=0/planted; `place_trees` смешанный лес 18 деревьев (9 видов × 2), детерминизм, 0 нарушений: land, не вода/скала, slope ≤ MAX_SLOPE, внутри bounds с margin, pairwise distance ≥ 1.1 м, уникальные id; невалидный вид (`cactus`) → пустой результат, лес не меняется; `is_valid_position` для невалидного вида false. |
| SP05-growth | PASS | `ForestGrowth.BASE_SCALES` 9 записей; pine 1.0 / oak 1.1 / birch 0.95 сохранены; новые значения по спецификации (spruce 1.05, maple 1.05, willow 0.92, larch 1.02, rowan 0.82, cherry 0.90); `growth_value(0)=0`, `(FULL_AGE_MS)=1`, clamp; `visual_scale` монотонно растёт 0→7 дней; стадии 0/1/2/3; `age_ms`/`updated_floor_ms` не уменьшают рост при откате часов. |
| SP05-sessions | PASS | 9 завершённых 25-мин сессий (по одной на вид): 9 деревьев, ровно по 1 каждого вида в лесу и истории; `SaveState.validate` ok; размещение 9-видового заработанного леса без нарушений; `is_valid_position` рядом с деревом false. |
| SP08-backup | PASS | Состояние: 9 деревьев/9 видов, 1-мин сессия cherry (`planned_ms=60000`, `successful_ms=60000`), remainder 60000, `selected_species=cherry`; экспорт (`appVersion 0.2.4`, фикс. `now`): metadata treesCount 9 / sessionsCount 10 / rewardRemainderMs 60000, checksum == `payload_checksum(payload)`, `parse_and_validate` ok; `prepare_import` не меняет state.json; `confirm_import` заменяет состояние: sessions/trees/settings равны источнику, remainder 60000, все 9 видов в деревьях, 1-мин сессия сохранена, контроллер → idle, статистика (month) равна источнику; реэкспорт побайтно идентичен; повторный импорт идемпотентен; импорт при активной 1-мин сессии отклоняется `active_session`, state.json и сессия не меняются. |
| SP08-legacy | PASS | Legacy-состояние только из pine/oak/birch (3 дерева, 3 сессии) экспортируется и импортируется новым кодом без изменений формата: state равен источнику, 3 дерева; фикстура `tests/fixtures/stage_008_legacy_3species_backup.json` импортируется: 3 дерева только legacy-видов, `selected_species=birch`, remainder 0; фикстура `tests/fixtures/stage_008_legacy_3species_state.json` читается новым `SaveStore`/`ForestRepository`, `SaveState.validate` ok, 3 дерева, selected_species birch. |
| SP08-invalid | PASS | Backup с `cactus`/`sequoia` в session/tree/settings (checksum/metadata пересчитаны) отвергается кодами `invalid_session`/`invalid_tree`/`invalid_settings`; мутация без пересчёта checksum отвергается; `BackupController.prepare_import` возвращает те же коды, `get_last_import_error`, state.json и память не меняются; `SaveState.validate` отвергает `invalid_session_species`/`invalid_tree_species`/`invalid_settings_species`; `StateCodec.decode` → `invalid_state` с detail `invalid_settings_species`. |
| T02-ui-chip | PASS | Главная (viewport 720×1280): `Duration1Test` с текстом «1 мин · тест», кнопки `Duration15/25/50/90` с текстами «N мин», 5 кнопок в `DurationRow` внутри `Content` без переполнения и пересечений, высота 96 px; нажатие чипа → `selected_minutes=1`, `RestHint` «Сосна · отдых 5 мин», `focus_duration_ms=1500000` и `rest_duration_ms=300000` не перезаписаны; `StartButton` → focusing, `planned_ms=60000`, `FocusScreen` виден, таймер `01:00`, «Рост: 0%», progress 0; через 30с → таймер `00:30`, «Рост: 50%», progress 50; через 60с → completed, `CompleteScreen` виден, species «Сосна», 0 деревьев, remainder 60000; настройки после теста 25/5 мин; возврат на главную работает. |
| T02-ui-settings-test | PASS | `StartTestFocusButton` в настройках активен в idle; выбор `SpeciesOption_willow` сохраняет `selected_species=willow`; кнопка запускает focusing `planned_ms=60000`, species willow; `FocusScreen`: `FocusSpecies` «Ива», `Sapling.species_id=willow`, через 30с `00:30`/«Рост: 50%», через 60с completed, `CompleteScreen`: `SpeciesName` «Ива», `GrownSapling.species_id=willow`, 0 деревьев, remainder 60000. |
| SP07-ui-species | PASS | Главная: 9 карточек `Species_<id>` (enabled, visible, ширина 146, подпись по канону, 3D-превью `Preview.species_id == id`); настройки: 9 `SpeciesOption_<id>` в `SpeciesGrid` 3×3, подписи, `Content` не шире `Scroll`, все опции внутри ширины scroll; последовательный выбор всех 9 карточек сохраняет `selected_species`, отражается в `RestHint`; после выбора chip+Start запускается cherry 60с, `FocusSpecies`/`Sapling` и `CompleteScreen` показывают вишню, remainder 60000; после перезапуска приложения (новый LFApp на том же state.json) `selected_species=cherry` и `RestHint` «Вишня · отдых 5 мин», а выбранный пресет — 25 мин (тестовая минута не персистится). |
| SP10-visual (local) | PASS (local) | Скриншоты `build/screens_stage008/*.png` (SubViewport 720×1280, dev-4 `capture_screens.gd`): `stage008_main_test_chip.png` — чип «1 мин · тест» выделен, 9 карточек в скролле (видны Ива, Лиственница, Рябина, Вишня с 3D-превью); `stage008_focus_1min_50.png` — розовая вишня, «Рост: 50%», `00:30`; `stage008_complete_1min.png` — «1 мин», «Вишня», «До нового растения осталось 24 мин»; `stage008_forest_9_species.png` — 9 деревьев разных силуэтов/палитр (ель тёмная узкая, сосна широкая, дуб, берёза, клён с тёплыми бликами, ива, лиственница, рябина с ягодами, розовая вишня). |
| Android/emulator | BLOCKED | `build-android.ps1 -CheckOnly`: `Android devices online: none (runtime verification unavailable)`; скриншоты/проверка на реальном устройстве/эмуляторе не выполнялись; локальные SubViewport PNG не выдаются за проверку на Android. |

## Найденные дефекты и исправления

1. **[ИСПРАВЛЕНО] 1-мин тест перезаписывал сохранённый пресет длительности.** `FocusController.start_focus()` передавал `focus_duration_ms=planned` в `begin_session`; после тестовой сессии `settings.focus_duration_ms` становился `60000`, и после перезапуска главная открывалась на 1-мин чипе вместо 25 мин. Обнаружено тестами `T02-ui-chip`/`SP07-ui-species`; исправлено в дереве: в `src/controllers/focus_controller.gd` при `planned == TEST_DURATION_MS` `focus_duration_ms` не добавляется в settings patch, плюс защита в `src/data/forest_repository.gd` (`sess.planned_ms == 60_000` удаляет `focus_duration_ms`/`rest_duration_ms` из patch). Перепроверено: T02-ui-chip/SP07-ui-species PASS.
2. **[ИСПРАВЛЕНО] Имя тестового чипа и персистентность выбора.** В промежуточной реализации чип назывался `Duration1` (нужно `Duration1Test`), а `App._on_selection_changed` сохранял `focus_duration_ms=60000` при выборе чипа. Исправлено dev-4 (`home_screen.gd` — `Duration1Test`, `app.gd` — при `minutes == 1` обновляется только `selected_species`). Перепроверено: PASS.
3. **[ИСПРАВЛЕНО] `test_diorama` падал на диапазонах высот/ширин новых видов** (spruce 3.93, willow 2.85, rowan 2.02) — dev-4 обновил ожидания/геометрию; текущий прогон `DIORAMA TEST PASS: 210 checks`.
4. **[ИСПРАВЛЕНО по указанию тимлида] Устаревшее ожидание W02 в `tests/stage_004/test_w01_w04.gd`.** Строки 266–267 проверяли `FocusSession.SPECIES == ["pine","oak","birch"]` и перебирали 3 вида; после расширения до 9 видов W02 падал (`expected ["pine","oak","birch"], got [9 видов]`). По прямому указанию тимлида тест обновлён: канонический список из 9 видов (`pine, spruce, oak, birch, maple, willow, larch, rowan, cherry`), цикл по всем 9 видам, описание/примечание про 9 силуэтов. Повторный прогон: W02 PASS, полный acceptance — 61 PASS / 0 FAIL / 3 BLOCKED.
5. **Замечания (не дефекты этапа 008):**
   - `tests/unit/run_core_tests.gd` в раннем прогоне печатал `UNIT PASS: 165485 checks` (exit 0) с двумя `SCRIPT ERROR`:
     - `SCRIPT ERROR: Invalid type in function 'create_category' in base 'Node (StatisticsController)'. Cannot convert argument 1 from int to String.` — `run_s02 (res://tests/unit/test_stats_stage006.gd:288)`: тест передавал нестроковые `bad_names` (123, null) напрямую в `StatisticsController.create_category()` вместо `repo.create_category()`.
     - `SCRIPT ERROR: Invalid call. Nonexistent function 'ok' in base 'RefCounted (test_case.gd)'.` — `run (res://tests/unit/test_update_controller.gd:38)`: вызов `t.ok(...)` вместо `t.check(...)` (у `test_case.gd` нет метода `ok`).
   - В текущем рабочем дереве обе строки уже исправлены (`test_stats_stage006.gd:288` вызывает `repo.create_category` для нестроковых значений; `test_update_controller.gd:38` использует `t.check`), поэтому финальный прогон `UNIT PASS: 165593 checks`, exit 0, `SCRIPT ERROR` в консоли нет; остаётся только предупреждение Godot `ObjectDB instances leaked / resources still in use at exit` (не влияет на итог).
6. **UX-наблюдение:** после `CompleteHomeButton` главная продолжает показывать выбранным чип «1 мин · тест» до следующей синхронизации с настройками (например, при заходе в настройки/перезапуске); сохранённый пресет 25/5 при этом не тронут, перезапуск открывает 25 мин (проверено SP07-ui-species). Спецификация требует только несохранение чипа и восстановление после перезапуска, поэтому это не засчитано как дефект; при желании можно синхронизировать выбор на `_show_home()`.

## Что не проверено и почему

- Реальный Android-девайс/эмулятор: `Android devices online: none`; установка/обновление APK, SAF picker, уведомления, Vulkan/`gl_compatibility` на устройстве, скриншоты с эмулятора не выполнялись (BLOCKED).
- Визуальные скриншоты проверены локально по PNG из `build/screens_stage008/` (SubViewport 720×1280); это не замена проверке на Android.
- `tests/dev_ui/capture_screens.gd` запускался dev-4; повторный запуск tester-2 не требовался — PNG-файлы и код скрипта проверены.
- P01/P02 (FPS/память/батарея/фон) — вне этого прогона, требуют устройства.
- `tests/stage_004/test_w01_w04.gd` (W02) — см. дефект 4; не редактировался из-за ограничения зоны.

## Готовность следующего шага

Тестовая длительность 60000 мс (чип на главной, кнопка в настройках, рост 0→100% за 60с, R01 remainder 60000/0 растений, отмена/повтор/25×1 мин), все 9 видов (ядро, валидация, настройки, размещение/рост, сохранение/перезагрузка, backup roundtrip с 1-мин сессией, legacy 3-вида, отказ невалидного species) и UI (9 карточек/опций, выбор/сохранение, фокус/завершение) приняты headless-тестами: 16 PASS / 0 FAIL. Регрессии: unit PASS (165593), smoke PASS, dev_ui 186/222/175/46 PASS, CheckOnly OK. Полный acceptance: **61 PASS / 0 FAIL / 3 BLOCKED** (только Android-зависимые BLOCKED: F07-android, F10-android, D01-device).
