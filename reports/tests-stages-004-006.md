# Отчёт тестировщика — этапы 004, 005, 006 (W01–W04, A01–A05, S01–S04)

Дата: 2026-12-28
Окружение: Windows, Godot `4.4.1.stable.official.49a5bc7b6` (`--headless`, `APPDATA=.tools/appdata`, `LOCALAPPDATA=.tools/localappdata`), реальный API `src/core/**`, `src/data/**`, `src/controllers/**` (dev-1). Seed/время инъецируются (`TestClock`, `ForestState.defaults(seed)`, `now_utc_ms`), хранилище изолировано в `.tools/acceptance-tmp/<run>/<case>/`.

## Команда и результат

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1
# эквивалент: godot --headless --path . --script res://tests/harness/test_runner.gd [-- <подстрока файла>]
```

- **Полный прогон: 37 PASS, 0 FAIL, 2 BLOCKED (39), exit 2** (BLOCKED — только Android-only кейсы `F07-android`/`F10-android` этапа 002, проверенные ранее на эмуляторе; см. `reports/tests-stage002.md`). Лог: `build/acceptance-all.log`, stderr чистый (утечек/SCRIPT ERROR нет), длительность ~38 с.
- **Этап 002 без изменений: 17 PASS, 0 FAIL, 2 BLOCKED** (F01–F11 headless, S-D04, S-R01, H00, F07-app, F10-app).
- **Этап 004: 9 PASS** (W01a, W01b, W01c, W01-seeds, W01-repo, W02, W03, W04, W01-migration).
- **Этап 005: 6 PASS** (A00-config, A01, A02, A03, A04, A05).
- **Этап 006: 5 PASS** (S00-calendar, S01, S02, S03, S04).
- Фильтр: `tools\test-acceptance.ps1 -Filter test_00` → 1 PASS, exit 0.

## Файлы (зона тестировщика)

- `tests/harness/test_runner.gd` — автопоиск `test_*.gd` в `tests/stage_002`, `tests/stage_004`, `tests/stage_005`, `tests/stage_006` (фиксированный порядок этапов), фильтр по имени файла.
- `tests/harness/harness.gd` — `fixture()` обобщён (путь `res://`, относительный `tests/...` или имя в `tests/stage_002/fixtures`).
- `tests/stage_004/test_w01_w04.gd` — W01–W04 + миграция v1→v2 + сбой записи.
- `tests/stage_005/test_a01_a05.gd` — A00/A01–A05 + атомарность wildlife.
- `tests/stage_006/test_s01_s04.gd` — S01–S04 + CalendarMath.
- `reports/tests-stages-004-006.md` — этот отчёт.

## Результаты по тестам

### Этап 004 — Forest & Vegetation

| ID | Статус | Доказательство |
|---|---|---|
| W01a | PASS | N=1/10/100/500/1000 (seed 20261228): `trees.size()==N`, `earned_count==N`, literal bounds кольца 1/1/3/7/10 (8×8, 8×8, 24×24, 56×56, 80×80), все деревья внутри bounds с отступом 0.35, `surface.kind=="land"`, не вода/скала, `slope<=0.45`, min pairwise distance ≥1.1, id уникальны, `growth_floor=0`; независимый повторный прогон побайтно совпадает по id/x/z/variation_seed; `save_state`+`load_state` — деревья и bounds идентичны. |
| W01b | PASS | Рост 10→100→500→1000 (seed 7777): старые 10/100/500 деревьев (id, x, z, species, variation_seed, planted_utc_ms) не изменились; новые добавлены в конец; bounds ring1→3→7→10 только растёт; 1000 уникальных id; виды сессий сохранены. |
| W01c | PASS | `required_ring`: 0→1, 12→1, 13→2; `capacity(k)=12k²`; `chunks_in_ring(k)=4k²−4(k−1)²` (ring2=12, всего 16); кольцо расширяется при 13-м дереве, старые 12 деревьев, `ForestField.surface_at` и `Undergrowth` на старом чанке не изменились; невалидные species/count/time/session_id отклонены без мутации; дубль `place_rewards` отклонён; `is_valid_position` правила; id `tree:<sid>:0`. |
| W01-seeds | PASS | 12 независимых seed × 30 деревьев: 0 деревьев в воде/скалах/не-land; все 30 размещаются. |
| W01-repo | PASS | Реальная сессия 25 мин: сбой `save_state` → `persist_failed`, в памяти 0 деревьев, bounds ring1, статус focusing; после восстановления записи — 1 дерево вида сессии, id `tree:<sid>:0`, land; вторая сессия 50 мин → 3 дерева, старое дерево не изменилось, bounds ring1; reload — деревья/bounds идентичны. |
| W02 | PASS | `FocusSession.SPECIES==["pine","oak","birch"]`; для каждого вида сессия 50 мин: `settings.selected_species`, species сессии и 2 деревьев, `reward_session_id`, id `tree:<sid>:<ordinal>`, `variation_seed = ForestHash.hash_ints(...)&0x7FFFFFFF`, вариации различаются, reload сохраняет деревья/вариации/координаты/настройки; `update_settings({"selected_species":"oak"})` + `start_focus("")` использует oak; невалидный вид в настройках отвергнут. Визуальная различимость силуэтов — вне headless. |
| W03 | PASS | `ForestGrowth`: age 0/1/7/30 дней = 0/86.4M/604.8M/2592M; growth_value 0/1/7/1.0/1.0 (кламп, монотонно); stage 0/1/3/3; visual_scale монотонен. Репозиторий: `touch_growth` на T — changed=false; T+1d — floor=1d (stage 1); повтор идемпотентен (`changed=false, updated=0`); T+7d — floor=7d; откат на T−1d — floor и age/scale/stage не уменьшаются; пропуск сразу T+30d — floor=30d, затем откат держит 30d; дерево не исчезает, id/координаты/variation неизменны, история/остаток не изменились; floor сохраняется после reload; сбой записи → `persist_failed`, память и диск без изменений, повтор после восстановления успешен. |
| W04 | PASS | N=1/10/100/500/1000: все раскрытые чанки (4k²) непустые, items ≤14, лимиты по видам (`Undergrowth.CAPS`), ключи item, координаты внутри чанка, только суша/берег (без воды/скал), `reed` только shore, `flower` только land+meadow, `fern/mushroom` только land+forest, допустимые биомы; суммарно >0 и в бюджете; деревья/`earned_count`/remainder не изменились; детерминизм после `clear_cache`; reload даёт тот же подлесок; чанк кольца k+1 не входит в раскрытые. |
| W01-migration | PASS | Legacy v1 (generator_version=1, bounds ring3, дерево z=12, сессия, remainder): загрузка → generator_version 2, bounds ring3 покрывает дерево, все поля дерева/сессии/остатка сохранены, миграция записана на диск; новые деревья добавляются, старое не двигается, bounds не сжимается; generator_version 99 отвергнут `SaveState.validate` и не сохраняется; v2 bounds не по правилу кольца отвергнут. |

### Этап 005 — Wildlife

| ID | Статус | Доказательство |
|---|---|---|
| A00-config | PASS | 13 видов в `SPECIES_ORDER`/`SPECIES`; пороги совпадают с R03 (10/35/75/1/3/15/20/40/50/100/150/200/250); все состояния валидны и без `dead/hurt`; `validate_species_table().ok`; профили saver/balanced/high = (10,500,2,40)/(24,250,4,60)/(40,200,6,80); fox имеет chase, rabbit/deer — flee без chase; duck/butterfly без drink, small_bird без seek_water; run_speed кролика > лисы. |
| A01 | PASS | Пороги 0/1/3/10/15/20/35/40/50/75/100/150/200/250 (seed 12345): вид присутствует в `desired_counts(high)` тогда и только тогда, когда `N>=threshold` и выполнена среда (независимый оракул по метрикам: rabbit bush+meadow≥10, fox+rabbit, wolf+deer/elk/boar, duck water≥4&shore≥2 и т.д.); популяция 1..max_pop, high ≤40. Дерево 50 без воды (seed 6, water<4) → утки нет; с водой/берегом (seed 1) → утка есть; 35 деревьев с водой → утки нет (порог 50). Профили на 250: все ≤ cap, базовые rabbit/fox/deer сохраняются, saver заполняет 10 и отбрасывает bear. `create_initial` валиден, агенты на проходимых клетках, id уникальны; повторный reconcile с тем же now идемпотентен (JSON равен); reconcile из `{}` даёт ту же популяцию и seed; saver ≤10 валиден. Активная focusing-сессия не влияет на reconcile wildlife (популяция равна, сессия не тронута), wildlife сохраняется и валиден после reload. |
| A02 | PASS | 10 сим-минут (2400 шагов × 250 мс) на лесу 75 деревьев: rabbit/fox/deer наблюдают состояния только из `WildlifeFsm.allowed_states`, есть `roam`, `idle`/`rest`, `feed`; deer при наличии воды — `seek_water` и `drink`; запрещённых `dead/hurt/dying/injured` нет; популяция и набор видов не изменились; validate ok на каждом 60-м шаге и в конце; детерминизм шага (2 прогона × 120 шагов JSON равны); `WildlifeFsm.next_state` для rabbit/fox/deer/duck/butterfly возвращает только разрешённые состояния. |
| A03 | PASS | fox+rabbit (seed 12345, 35 деревьев): наблюдаются chase у лисы и flee у кролика, кролик достигает shelter; погоня завершается ≤ `chase_max_ms` (+1 тик), после неё `cooldown_until_ms > sim_ms`; во время cooldown повторная chase отсутствует; агенты не удаляются, популяции 1/1, запрещённых состояний нет, validate ok. Вручную: при активном cooldown chase не стартует; после истечения — стартует; добыча в shelter недоступна; вне detect_radius chase нет (если точка валидна); fox не преследует deer; wolf преследует deer, deer получает flee; лес не изменён. |
| A04 | PASS | Найдены водная и скальная клетки (seed 1, 50 деревьев): rabbit/fox/deer не проходимы в воду, rabbit/fox/deer/duck — в скалу; duck проходима на воде, не на суше; путь A* вокруг скалы найден, все точки проходимы; при `max_nodes=2` путь пуст; `nearest_passable` валиден (radius 0 при непроходимой точке → -INF); rabbit в roam 120 шагов движется и никогда не в воде/скале; duck 120 шагов только в water/shore; искусственно невалидные позиции (rabbit в воде, duck на суше) санитизируются шагом; validate ok; сохранение/reload: `path` пуст, позиции проходимы, validate ok. |
| A05 | PASS | 24 ч офлайн: reconcile <500 мс (фактически ~1 с вместе с остальными проверками кейса), sim delta ≤ 60×250=15000, `last_sim_utc_ms = now`, validate ok, популяция равна `desired_counts(balanced)`, состояния разрешены, таймеры/cooldown клампированы, path пуст, позиции проходимы; детерминизм 2 прогонов; вход не мутируется. 10 мин: 0<delta≤15000, валидно. Откат часов: sim_ms не меняется, `last_sim_utc_ms` следует новому wall, валидно. saver/high на 10 дней: delta ≤ max_offline_steps×tick, валидно. После reconcile step 20×250 мс валиден. Лес/история/остаток не меняются wildlife-reconcile и `set_wildlife`; сбой записи `set_wildlife` → `persist_failed`, память (wildlife={}) и диск без изменений, forest/history/remainder не тронуты, после восстановления сохраняется, reload валиден; legacy state без `wildlife` валиден и даёт `{}`; невалидный wildlife (`dead`, population mismatch) отвергается `SaveState.validate`; `WildlifeController`: reconcile сохраняет валидно, snapshot balanced active 1..24, `advance`/`save_if_due` валидны, переключение профиля на saver ограничивает ≤10. |

### Этап 006 — UI/Statistics (headless-часть)

| ID | Статус | Доказательство |
|---|---|---|
| S00-calendar | PASS | `CalendarMath`: epoch, разница дат, 2026-06-15 — понедельник (ISO 1), leap day 2028-02-29 roundtrip, Feb 2028 = 29 дней, Feb 2026 = 28, Apr = 30, Dec = 31; неделя offset +180 начинается в Пн 00:00 локально и длится 7 дней; месяц Feb 2028 = [1 фев 00:00, 1 мар 00:00) локально = 29 дней. |
| S01 | PASS | Фикстура 25m pine (reward 1) + 50m oak (reward 2) + отмена 17m: `total_success_ms=4_500_000`, `total_success_minutes=75`, `successful_sessions=2`, `cancelled_sessions=1`, `plants_earned=3`; отмена в history с `success_ms=0`, `planned_ms=17m`, в минуты/активность/разбивку не входит; сумма 24 бакетов = 4.5M, разбивка категорий = 4.5M; сортировка history новыми первыми; вход не мутируется. Стык с реальным `FocusController`+`StatisticsController`+R01: 3 дерева в лесу, remainder 0, те же метрики (3 растения, 2 успеха, 1 отмена), сумма бакетов и разбивки = 4.5M. |
| S02 | PASS | (a) сессия без категории: `category_id=""`, имя «Без категории», разбивка 25m. (b) создание «Учёба» `#4FA85A` (trim, id `cat:1`, сигнал `categories_changed`); дубль имени (регистр) → `category_exists`; пустое/длинное имя, плохие цвета → `invalid_category` без изменения списка; сессия 50m oak с категорией: all=4.5M/2 успеха/3 растения, фильтр категории=3.0M/1/2 с именем, `__none__`=1.5M/1, category+none=all; разбивка фильтра суммируется. (c) rename «Курс»/`#8FD16B`, старые сессии показывают новое имя; rename в дубль отвергнут, неизвестный id → `category_not_found`; архивация: `archived=true`, категория не в `get_categories(false)` но есть в `(true)`, `selected_category_id` сброшен в `""`, старые сессии по archived id учитываются и показывают имя, выбор архивной в настройках → `invalid_category`, архивация неизвестной → `category_not_found`. (d) неизвестный `category_id` в истории → «Без категории», учитывается в `__none__`, без краша. (e) сбой записи: create/архив/цель → `persist_failed`, память и диск без изменений, после восстановления create/archive успешны; `categories_changed` эмитится на create/rename/archive. |
| S03 | PASS | Offset +180 (UTC+3): границы дня [15.06 00:00 лок, 16.06 00:00 лок); сессия ровно в 00:00 лок входит в новые сутки, 23:59:59.999 — в текущие; 20:59:59.999 UTC (=23:59:59.999 лок) в текущие, 21:00 UTC (=00:00 след. суток) — в следующие; пересечение полуночи (старт 23:50, конец 00:15) целиком в день завершения. День 15.06: A+E=50m (3.0M), 2 успеха, 1 отмена (C, 0 минут), 2 растения, история [C,E,A], 00:00-бакет = 3.0M; день 14.06 = B 50m; день 16.06 = D 10m. Неделя (Пн 00:00 лок): A+E+D=60m (3.6M), 3 успеха, 1 отмена, 7 бакетов, сумма 3.6M; B (Вс 23:59:59.999) в прошлой неделе. Месяц июнь (30 бакетов): B+A+E+D=110m (6.6M), 4 успеха, 1 отмена, сумма 6.6M; F (1 июля 00:00 лок) исключён; июль (31 бакет) содержит F. Смена offset на -300: окно 15.06 05:00Z..16.06 05:00Z, D (10m completed)+C (cancel) = 0.6M, 1 успех, 1 отмена, история [D,C]. Сумма по локальным дням (+180) = 135m = все completed (без потерь/дублей). Offset 0 15.06 UTC: D (21:00Z) completed 10m + C cancelled (20:59Z) = 0.6M. Пустой период: нули, все бакеты 0, history [], goal.achieved=false. Feb 2028: 29 бакетов, границы с 1 фев по 1 мар локально. Вход не мутируется. |
| S04 | PASS | (a) goal 0: enabled=false, target 0, progress 0, achieved=false, today_success_ms=25m (отмена 20m исключена). (b) goal 30: target 1.8M, progress=25/30≈0.8333, achieved=false; goal одинаков для week и не зависит от category-фильтра. (c) 25m+10m=35m: progress=35/30≈1.1667 (>1, UI клампит полосу), achieved=true, today_success_ms=2.1M; ровно 35/35 → progress=1.0, achieved=true. Реальные контроллеры: по умолчанию goal выключен; `set_daily_goal(30)` сохраняет настройку, прогресс 25/30, achieved=false; лес/история/остаток не изменились; после реальной сессии +10m (remainder 10m по R01) прогресс 35/30, achieved=true. (d) `set_daily_goal(0)` выключает цель, метрики/история/лес те же. (e) `-1, 1441, 1.5, 2.5, "abc", null, NaN` → `invalid_goal`, настройка не меняется; границы 1 и 1440 валидны, 0 = выкл; лес/история не меняются. |

## Найденные дефекты

- **Дефектов в продуктовом коде (src/core, src/data, src/controllers) по W01–W04, A01–A05, S01–S04 не найдено** — все проверки прошли на реальном API dev-1.
- В ходе написания тестов исправлены только ошибки самих тестов (не продукта): ожидание вида на индексе 500 (дерево #501 — pine, #101 — birch); `_validate_placement` требовал `planted_utc_ms == BASE_UTC` для деревьев реальной сессии; `Pathfinder.find_path` возвращает словари `{x,z}` (исправлено `pt.y`→`pt.z`); `store_dir()` пересоздаёт каталог кейса — путь сохранения вычисляется один раз; сортировка истории `["D","C"]` по `end_utc_ms desc`; `goal.enabled` — bool (убрано лишнее `int()`); освобождение `StatisticsController` (Node) для чистого выхода.
- Замечание по производительности тестов: W01a ~6.6 с (полная проверка 500k пар для 1000 деревьев), W04 ~10 с (400 чанков), A02 ~9.3 с (2400 шагов); полный прогон ~38 с — приемлемо для headless.

## Что не проверено и почему

- Визуальные критерии этапов 004/006: камера auto-fit, силуэты пород, цвета/тени, LOD/MultiMesh, V01/V02-скриншоты, safe area, тач-цели — требуют эмулятора/устройства и скриншотов (вне headless-тестов; W02 отмечает различимость силуэтов как визуальную).
- Реальная производительность на устройстве (P01/P02: FPS, память, нагрев, батарея, 1000 деревьев + животные) — только устройство/эмулятор.
- Android-only кейсы этапа 002 (F07/F10 доставка уведомлений, Doze) остаются BLOCKED в headless-прогоне; проверены ранее на эмуляторе (см. `reports/tests-stage002.md`, delivery/Doze — PARTIAL).
- `src/forest/**` и `src/presentation/**` (визуализация леса/животных, новые экраны статистики) не входят в зону тестировщика и не проверялись этими тестами; `tests/unit/**` dev-1 не запускались.
- `tools/build-android.ps1 -CheckOnly` и smoke test в этом прогоне не перезапускались (src не изменялся тестировщиком).

## Готовность следующего шага

Headless-приёмка этапов 004–006 пройдена: 20 новых PASS (W01–W04, A01–A05, S01–S04), этап 002 без регрессий (17 PASS), итого 37 PASS / 0 FAIL / 2 BLOCKED (Android-only). Для закрытия оставшихся пунктов нужны визуальные скриншоты на эмуляторе/устройстве (V01/V02, породы/анимации) и замеры P01/P02 на реальном устройстве.
