# Этап 008 — тестовая длительность 1 минута и все 9 видов деревьев

Статус: спецификация (аналитик, 2026-12-29). Код не изменялся. Источник истины: `docs/DECISIONS.md` (D03–D05, R01, R02, R06, T22/T23) → `docs/PRODUCT_SPEC.md` → `docs/VISUAL_DESIGN_SPEC.md` → эта документ. Решения ниже, помеченные **[новое]**, фиксируют пробелы, не описанные в DECISIONS; их нужно перенести в `docs/DECISIONS.md` (T25/T26) при реализации.

## 1. Тестовая длительность 60 000 мс

### 1.1. Что уже есть (не менять)
- `LFValidation.validate_duration_ms` (`src/core/validation.gd:30-34`) уже принимает любое целое `0 < ms <= 86_400_000`; 60 000 валиден.
- `FocusController.start_focus(species, 60000, category_id)` (`src/controllers/focus_controller.gd:298`) уже запускает 1-минутную сессию; `planned_ms=60000`, `deadline = start + 60000`.
- В настройках уже есть кнопка `StartTestFocusButton` («Начать тестовый фокус · 1 мин», `src/presentation/settings_screen.gd:330-337`) → `test_focus_requested` → `_on_test_focus_requested` (`src/presentation/app.gd:634-646`) запускает `start_focus(selected_species, 60000, ...)`. Кнопка блокируется в `focusing`.
- `AppSettings.PRESETS` (15/5, 25/5, 50/10, 90/20, `src/core/app_settings.gd`) и `DURATION_PRESETS` (`src/presentation/app.gd:29-34`) не меняются. `max_duration`, `DEFAULT_FOCUS_MS=1_500_000`, `DEFAULT_REST_MS=300_000` не меняются.
- R01@1 (`RewardPolicy`): 1 растение / 25 успешно завершённых минут, остаток переносится, при отмене не меняется. 1 мин → `0` растений, `reward_remainder_ms += 60 000` (0 → 60 000 → … → 1 500 000 → 1 растение, остаток 0). Никаких исключений для тестовой длительности в награде, истории и статистике.

### 1.2. [новое] Чип «1 мин · тест» на главной
- В `HomeScreen` ряд `DurationRow` (`src/presentation/home_screen.gd:119-123, 162-183`) показывает пресеты 15/25/50/90 **и** пятый чип тестовой длительности последним: `entry = {"focus_minutes": 1, "rest_minutes": 5, "test": true}`.
- Наличие тестовой записи задаёт `App._build_duration_list` (`src/presentation/app.gd:234-251`): после четырёх пресетов добавляется тестовая запись (сейчас там уже есть авто-добавление пользовательской длительности из `settings.focus_duration_ms`; сохранить его, но не дублировать `1`, если тестовая запись уже есть). `DURATION_PRESETS` не трогать.
- Узел: `Button` с именем `Duration1Test`, текст **«1 мин · тест»**, `size_flags_horizontal = EXPAND_FILL`, тач-цель ≥96 px как у остальных. Чтобы 5 кнопок не переполняли 720-px портрет: шрифт чипа ≤20 px (или двухстрочный `1 мин\nтест` при 22 px), `content_margin_left/right ≤8`; `DurationRow` не должен выходить за `content` панели (проверка в `test_ui_flow`/`test_update_layout` по `get_global_rect()`). Обычные кнопки `Duration15/25/50/90` сохраняют имя и текст `N мин`.
- Стиль выбранного чипа: как у выбранной длительности (`primary`, `CTA_TEXT`), но текст/бейдж «тест» остаётся видимым (не полагаться только на цвет — доступность).
- Поведение: нажатие выбирает `selected_minutes = 1`, `_rest_hint` показывает «<Вид> · отдых 5 мин»; «Начать фокус» → `start_requested(1, selected_species)` → `App._on_start_requested` → `start_focus(species, 1 * 60000, category)` (существующий путь `minutes * 60000`). Существующая кнопка в настройках продолжает работать и использует `selected_species`/`selected_category_id` из настроек.
- **[новое] Персистентность:** выбор тестового чипа **не записывается** в `focus_duration_ms`/`rest_duration_ms` (в `App._on_selection_changed`, `src/presentation/app.gd:647-656`, при `minutes == 1` обновляется только `selected_species`). Причина: обычные пресеты 15/25/50/90 и сохранённый выбор пользователя не должны подменяться тестовой минутой между запусками; настройки после теста остаются прежними (R05, п.1). После перезапуска главная открывается на сохранённом обычном пресете. Если `settings.focus_duration_ms` всё же равен 60000 (например, из будущей ручной настройки), `_selected_minutes_for` находит тестовую запись и выбирает её, а не падает на fallback `_durations[1]`.
- Выбор вида (`Species_*`) при выбранном тестовом чипе сохраняется в `selected_species` как обычно.
- Ограничение: одновременно активна одна сессия; при `focusing` кнопки длительности/старта недоступны как сейчас (экран фокуса перекрывает главную).

### 1.3. Визуальный рост 0→100% за 60 с
- `FocusScreen._refresh` (`src/presentation/focus_screen.gd:239-245`): `progress = clamp((planned_ms - remaining_ms) / planned_ms, 0, 1)`; для 60 000 мс на 30 с → 50%, на 60 с → 100%; `Рост: N%` = `round(progress*100)`, `ProgressBar.value = progress*100`, `TreePreview3D.growth = lerp(0.08, 1.0, progress)` (на старте подпись «Рост: 0%», геометрия 8% масштаба — существующее поведение, сохранить).
- Таймер идёт от `TimePolicy` (UTC deadline + monotonic anchor), не от кадров; при сворачивании/блокировке/убийстве процесса и возврате после дедлайна — немедленное завершение (reconcile), рост на экране завершения = 1.0.
- После завершения в лесу дерево (если начислено) растёт по R02 (7 дней, `ForestGrowth`), не по 60 с. «Созревание за 60 с» относится к превью саженца на экране фокуса/завершения; для тестовой сессии 1 мин дерево по R01 не начисляется (0 растений), поэтому в лесу ничего не появляется.
- Показ вида на экране фокуса/завершения: `FocusScreen.set_species`/`CompleteScreen` используют `TreePreview3D` с `species_id` сессии (см. §3.4).

### 1.4. Граничные сценарии
| Сценарий | Ожидание |
|---|---|
| 1 мин + отмена на 59.9 с | `cancelled`, 0 растений, remainder не меняется, 0 минут в статистике, факт в истории |
| 1 мин, дедлайн достигнут, then cancel | приоритет завершения (F05); `completed`; remainder +60000 |
| Двойное завершение / повторный reconcile | одна запись сессии, remainder начислен один раз (идемпотентность по `session_id`) |
| Повторный запуск после завершения | новая сессия, новый `id`, remainder снова +60000 |
| 25 × 1 мин подряд | 1 растение выбранного вида, remainder 0; 26-я минута → remainder 60000 |
| 1 мин, `focus_duration_ms` в настройках до/после | не изменяется выбранным чипом; `rest_duration_ms` не изменяется |
| Старые сохранения/бэкапы с `focus_duration_ms=1500000` | без изменений |
| Импорт бэкапа с сессией `planned_ms=60000` | валиден (1..86_400_000), история/остаток сохраняются как есть |

## 2. Каталог 9 видов деревьев

Единый канонический порядок (он же `FocusSession.SPECIES` и `SpeciesShapes.SPECIES_IDS`):
`["pine", "spruce", "oak", "birch", "maple", "willow", "larch", "rowan", "cherry"]`.

### 2.1. ID, подписи, статус
| # | id | `SPECIES_LABELS` (канон) | Полное описание | Статус |
|---|---|---|---|---|
| 1 | `pine` | Сосна | Сосна | есть 3D |
| 2 | `spruce` | Ель | Ель | **новая 3D** |
| 3 | `oak` | Дуб | Дуб | есть 3D |
| 4 | `birch` | Берёза | Берёза | есть 3D |
| 5 | `maple` | Клён | Клён | **новая 3D** |
| 6 | `willow` | Ива | Ива | **новая 3D** |
| 7 | `larch` | Лиственница | Лиственница | **новая 3D** |
| 8 | `rowan` | Рябина | Рябина | **новая 3D** |
| 9 | `cherry` | Вишня | Цветущая вишня | **новая 3D** |

- `SPECIES_LABELS` остаётся единственным источником коротких подписей для `FocusSession`, `UIFmt.species_name`, `FocusScreen`, `CompleteScreen`, `HomeScreen`, `SettingsScreen`. «Цветущая вишня» — полное описание для `ASSET_CATALOG.md`/карточки (при ширине карточки ≥150 px и шрифте 20 px допустимо «Цветущая вишня»; по умолчанию в `SPECIES_LABELS` — «Вишня», чтобы не ломать узкие чипы и строку `_rest_hint`).
- `SaplingGrowth.SPECIES` (`src/presentation/sapling_growth.gd`) уже содержит все 9 id (историческая 2D-иллюстрация, в UI не используется, только `tests/dev_ui/probe_draw.gd`). Не удалять; палитры 2D можно не синхронизировать.

### 2.2. Новые палитры `LFPalette` (`src/forest/visual/lf_palette.gd`, после BIRCH_*)
Существующие `PINE_*`, `OAK_*`, `BIRCH_*` не менять. Новые константы (оригинальные, в том же тоне, что `PINE/OAK/BIRCH`; плоские vertex colors, textures=нет):

| Вид | Ствол | Тёмный | Средний | Светлый | Акцент |
|---|---|---|---|---|---|
| `spruce` | `SPRUCE_TRUNK #5A4330` | `SPRUCE_DARK #245C4C` | `SPRUCE_MID #2E7058` | `SPRUCE_LIGHT #3F8C68` | — |
| `maple` | `MAPLE_TRUNK #5A3E2A` | `MAPLE_DARK #4E7F2E` | `MAPLE_MID #6E9E38` | `MAPLE_LIGHT #A9B84A` | `MAPLE_ACCENT #C98B3A` (тёплые верхние грани крон) |
| `willow` | `WILLOW_TRUNK #6B5238` | `WILLOW_DARK #5C8A4A` | `WILLOW_MID #7DA65A` | `WILLOW_LIGHT #A8C97C` | — |
| `larch` | `LARCH_TRUNK #6A4E36` | `LARCH_DARK #6B8F3A` | `LARCH_MID #86A845` | `LARCH_LIGHT #B0C75C` | — |
| `rowan` | `ROWAN_TRUNK #7A6A55` | `ROWAN_DARK #3F7A3A` | `ROWAN_MID #559446` | `ROWAN_LIGHT #76B257` | `ROWAN_BERRY #C63A2E` |
| `cherry` | `CHERRY_TRUNK #4E3A32` | `CHERRY_DARK #D98BA6` | `CHERRY_MID #F0AFC2` | `CHERRY_LIGHT #FBD7E0` | `CHERRY_CORE #E87E9C` (глубина кроны) |

Контраст к траве/фону: хвойные (тёмно-зелёные/бирюзовые) читаются на `GRASS_* #356E35..#5EA64C`; лиственница светлее сосны (жёлто-зелёная); ива светлее и серее дуба/клёна; клён теплее и выше дуба; рябина с красными точками; вишня розовая — единственная розовая крона, различима в любом масштабе.

### 2.3. Силуэты, геометрия, размеры, полигонаж
Все породы: 3 варианта `variant = absi(variation_seed) % 3`, детерминированный `RandomNumberGenerator` по `variation_seed`; высота × `randf_range(0.95, 1.05)`, ширина × `randf_range(0.94, 1.06)`; ствол от `y=0`; LOD0 ≤260 tris, LOD1 ≤60 tris. Геометрия новых пород строится только из существующих примитивов `LFLowPoly` (`add_trunk`, `add_cone_tier`, `add_faceted_blob`, `add_bark_band`), без новых мешей/текстур.

| id | Силуэт (отличие в изометрии) | Геометрия (рецепт) | Варианты (база высота×ширина, м) | LOD0 tris (по вариантам) | LOD1 |
|---|---|---|---|---|---|
| `pine` | 4 широких яруса, широкая «юбка» | существующий: 5-гран. ствол + 4 конуса (7/8/7/8) | 2.75×1.25, 3.25×1.45, 2.45×1.15 | 103 / 103 / 103 | 40 |
| `spruce` | Узкая высокая «пирамида» из 5 плотных ярусов, острая вершина; темнее и синее сосны | 5-гран. ствол (0.30h) + 5 конусных ярусов (6/7/6/7/6 граней), радиусы к верху падают сильнее (×0.58), вершина — тонкий шпиль | 3.60×1.55, 3.95×1.70, 3.35×1.45 | 109 / 109 / 109 | 40 |
| `oak` | Приземистый, широкий, низкая раскидистая крона | существующий: 6-гран. ствол + 2 ветви + 5–6 блобов | 2.15×1.85, 2.35×2.05, 1.95×1.65 | 136 / 156 / 156 | 50 |
| `birch` | Стройная светлая белая с тёмными штрихами; узкая ажурная крона | существующий: 5-гран. ствол + 3 полосы + 4 блоба | 2.95×1.20, 3.15×1.35, 2.70×1.10 | 123 / 123 / 123 | 60 |
| `maple` | Выше и стройнее дуба: высокий голый ствол (0.50h), компактная округлая «шапка» в верхней трети, тёплые оранжево-жёлтые блики сверху | 6-гран. ствол до 0.50h + 6 блобов (верхний венец 3 в `MAPLE_MID→MAPLE_ACCENT`, нижние 3 в `MAPLE_DARK→MAPLE_MID`), v0 — 5 блобов | 2.55×2.10, 2.80×2.30, 2.35×1.95 | 116 / 136 / 136 | 50 |
| `willow` | Широкая, ниже ростом, «плакучая»: свисающие вниз вытянутые вертикальные блобы по периметру, светлая сизая зелень; читается у воды | 5-гран. наклонённый ствол (0.38h) + 2 короткие ветви (4-гран.) + 1 верхний блоб + 5–6 вытянутых вниз блобов (радиус по y ×1.6, центр на 0.37–0.50h) по кольцу | 2.30×2.60, 2.50×2.85, 2.10×2.35 | 153 / 173 / 173 | 50 |
| `larch` | Хвойная, но светлая жёлто-зелёная, с просветами между 4 ярусами и заметным стволом; мягче сосны | 5-гран. ствол (0.42h) + 4 конусных яруса (6/7/6/7) с увеличенным шагом по высоте (просветы) и светлыми вершинами `LARCH_LIGHT` | 3.45×1.35, 3.20×1.25, 3.70×1.45 | 91 / 91 / 91 | 40 |
| `rowan` | Небольшое тонкое деревце: 3 маленьких светлых блоба-«зонтика» + 2–3 красные грозди ягод (`ROWAN_BERRY`), серо-коричневый ствол | 5-гран. ствол (0.55h) + 3 малых блоба (радиус 0.30–0.36 ширины) + 2 (v0/v2) или 3 (v1) блоба-ягоды радиусом ≥0.11 ширины (≈0.14 м) на нижнем краю кроны | 1.95×1.25, 2.15×1.35, 1.80×1.15 | 113 / 133 / 113 | 50 |
| `cherry` | Низкий тёмный ствол с 2 ветвями, широкая плоская «шапка» из розовых облаков цветения (единственная розовая крона); чуть ниже клёна | 5-гран. наклонённый ствол (0.45h) + 2 ветви (4-гран.) + 4–5 широких блобов `CHERRY_DARK→CHERRY_MID`, верхние грани `CHERRY_LIGHT`, нижний центральный — `CHERRY_CORE`; v0 — 4 блоба | 2.05×2.20, 2.25×2.40, 1.90×2.00 | 113 / 133 / 133 | 50 |

Формулы полигонажа (для самопроверки в unit-тестах): `add_trunk(N)` = `2N + (N-2)`; `add_cone_tier(N)` = `3N`; `add_bark_band(N)` = `3N-2`; `add_faceted_blob` = 20. Итоги выше посчитаны по ним (совпадают с фактом для pine 103, oak 136/156, birch 123).

Различимость в фиксированной изометрии (yaw 45°, pitch −35.264°) — критерий приёмки: на скриншоте диорамы с 9 видами (по 1–3 каждого) силуэты и цвета попарно отличимы: хвойные `spruce` (узкая высокая бирюзовая) / `pine` (широкая 4 яруса) / `larch` (светлая жёлто-зелёная с просветами); лиственные `oak` (низкий широкий) / `maple` (высокий, тёплые блики) / `birch` (белый ствол) / `willow` (свисающие вниз) / `rowan` (маленькая, красные ягоды) / `cherry` (розовая).

### 2.4. LOD1 (`TreeMeshLibrary._build_lod1`, ≤60 tris; те же формулы)
| id | LOD1 рецепт | tris |
|---|---|---:|
| `spruce` | 4-гран. ствол + 2 узких конуса (5 граней, радиус 0.55/0.36) | 40 |
| `maple` | 4-гран. ствол + 2 округлых блоба (`MAPLE_MID/MAPLE_LIGHT` + `MAPLE_DARK/MAPLE_ACCENT`) | 50 |
| `willow` | 4-гран. ствол + 2 вытянутых вниз блоба (`WILLOW_MID/WILLOW_LIGHT`, `WILLOW_DARK/WILLOW_MID`) | 50 |
| `larch` | 4-гран. ствол + 2 конуса (5 граней, `LARCH_DARK/MID`, `LARCH_MID/LIGHT`) | 40 |
| `rowan` | 4-гран. ствол + 1 блоб кроны + 1 блоб-ягода (`ROWAN_BERRY`) | 50 |
| `cherry` | 4-гран. ствол + 2 розовых блоба (`CHERRY_DARK/MID`, `CHERRY_MID/LIGHT`) | 50 |

### 2.5. Саженцы (`SpeciesShapes.add_sapling`/`build_sapling`)
Сейчас `match` в `add_sapling` (`species_shapes.gd:62-73`) знает только oak/birch и всё прочее сводит к pine (палитра сосны). Добавить ветки для 6 видов (те же 2–3 примитива, 33–49 tris): хвойные `spruce` (2 узких конуса, `SPRUCE_*`), `larch` (2 конуса, `LARCH_*`); лиственные `maple` (ствол + блоб `MAPLE_*`), `rowan` (ствол + блоб + маленькая ягода `ROWAN_BERRY`), `cherry` (ствол + розовый блоб `CHERRY_*`), `willow` (ствол + вытянутый блоб `WILLOW_*`). Используется в `tests/dev_ui/test_diorama.gd` и историческом API; в UI саженец — `TreePreview3D` (`build_tree`) / LOD1 в лесу.

### 2.6. Карточки и превью
- `HomeScreen._build_species_cards` уже строит карточки по `species_ids` (передаётся из `App._init_ui` из `FocusSession.SPECIES`), `TreePreview3D` берёт меш по `SpeciesShapes.SPECIES_IDS` → после расширения обоих списков 9 карточек работают через существующий `HBoxContainer` в `ScrollContainer` (горизонтальный скролл, без замков, выделение рамкой `SELECTED_BORDER`). Проверить: 9 карточек ×146 px + отступы ≈1394 px — скролл; `SpeciesScroll` высота 96 px сохраняется; можно уменьшить ширину карточки до 128–136 px и шрифт подписи до 20–22 px, чтобы «Лиственница» не обрезалась (`AUTOWRAP_OFF` сейчас).
- `TreePreview3D` (`src/presentation/tree_preview_3d.gd:177`) уже валидирует вид через `SpeciesShapes.SPECIES_IDS` с fallback `pine` — после расширения `SPECIES_IDS` работает для всех 9 без изменений кода; `_fit_camera` учитывает AABB (willow широкая/низкая, spruce высокая — auto-fit корректен).
- `SettingsScreen._build_intervals_section` (`settings_screen.gd:226-236`) хардкодит `["pine","oak","birch"]` и `HBoxContainer` — заменить итерацию на `FocusSession.SPECIES`; 9 кнопок в одну строку не помещаются → `ScrollContainer` (горизонтальный, как на главной) или `GridContainer` 3×3 / `HFlowContainer`; имена `SpeciesOption_<id>` сохранить (тесты ищут `SpeciesOption_oak` и т.п.), стиль `_style_select` уже общий.

## 3. Затрагиваемые файлы и API (точный список)

### 3.1. Ядро и данные (dev-1)
| Файл | Место | Изменение |
|---|---|---|
| `src/core/focus_session.gd` | :10-11 | `SPECIES` → 9 id в каноническом порядке §2; `SPECIES_LABELS` → 9 подписей §2.1. `from_dict` fallback `"pine"` оставить |
| `src/core/validation.gd` | :37-40, :91-92 | `validate_species` уже опирается на `FocusSession.SPECIES` — правок не требуется; `validate_duration_ms` уже принимает 60000. Проверить тестами, не менять диапазон |
| `src/core/app_settings.gd` | :7, :63-65 | `DEFAULT_SPECIES="pine"` и валидация через `LFValidation` — без правок; `PRESETS` не менять |
| `src/core/forest_tree.gd` | :8, :45 | дефолт `"pine"` — без правок (рендерер делает fallback) |
| `src/core/forest_growth.gd` | :10 | `BASE_SCALES` дополнить: `{"pine":1.0, "spruce":1.05, "oak":1.1, "birch":0.95, "maple":1.05, "willow":0.92, "larch":1.02, "rowan":0.82, "cherry":0.90}`. Значения pine/oak/birch не менять (тест `oak > pine > birch`) |
| `src/core/tree_placement.gd` | :14, :33, :52 | уже проверяет `FocusSession.SPECIES.has(species)` — правок не требуется; проверить размещение каждого из 9 видов |
| `src/core/forest_state.gd` | — | species не хранит; правок нет (проверить) |
| `src/core/save_state.gd` | :140-141, :233-234, :256-257 | валидация через `LFValidation.validate_species` → автоматически принимает 9 видов; старые сохранения (pine/oak/birch) валидны. Правок кода не требуется; добавить тесты |
| `src/data/backup_codec.gd` | :526, :594, :666 | валидация species/selected_species через `LFValidation` → принимает 9 видов; формат/`schemaVersion`/checksum/лимиты не менять. Правок кода не требуется; добавить roundtrip-тесты |
| `src/data/forest_repository.gd` | :148-149 | через `LFValidation.validate_species` — без правок |
| `src/controllers/focus_controller.gd` | :133-134 | `get_snapshot` уже отдаёт `species_list`/`species_labels` из `FocusSession` — без правок; 9 видов попадут в UI автоматически |
| `src/core/species.gd.uid` | — | осиротевший `.uid` без `species.gd` (мусор); удалить или игнорировать — на функциональность не влияет |

### 3.2. Лес и визуал (dev-2 / dev-1 по владению)
| Файл | Место | Изменение |
|---|---|---|
| `src/forest/visual/lf_palette.gd` | :37-54 | + 6 наборов констант §2.2 (существующие не трогать) |
| `src/forest/visual/species_shapes.gd` | :6, :10-17, :56-74, :83-194 | `SPECIES_IDS` → 9 id; `add_tree` match на 9 видов; новые `add_spruce/add_maple/add_willow/add_larch/add_rowan/add_cherry`, `_add_*_local` по §2.3; `add_sapling` — 6 новых веток §2.5; `build_pine/oak/birch` оставить как legacy-API |
| `src/forest/visual/tree_mesh_library.gd` | :23, :41-64 | убрать хардкод `["pine","oak","birch"]` → `SpeciesShapesScript.SPECIES_IDS.has(species)`; `_build_lod1` match на 9 видов по §2.4; ключ кэша `species:variant:lod` уже обобщён; бюджет кэша 9×3×2 = 54 меша |
| `src/forest/visual/forest_batches.gd` | :16, :23-24 | `species_counts` — все 9 ключей (или динамически); allowlist → `SpeciesShapesScript.SPECIES_IDS` (или `FocusSession`-список, но без зависимости core в visual — использовать `TreeMeshLibraryScript`/SpeciesShapes). Ключ батча `species:variant:lod` уже обобщён → до 54 батчей деревьев |
| `src/forest/forest_view.gd` | :255 | дефолт `species_counts` в `_info` — 9 ключей; `within_budget`/бюджеты трис: проверить, что `tree_tris ≤ 120k` при 1000 деревьев; в `get_info()` числа батчей/draw calls вырастут (см. §6 риски) |
| `src/forest/visual/diorama_builder.gd` | :18-24, :265, :270-293 | `PREVIEW_TREES` showcase (3 сосны, 2 дуба, 2 берёзы) и `SHOWCASE_SEED` **не менять** (фикстура «Демо-участок», тест 3/2/2); `species_counts` стартовый словарь — 9 ключей; fallback `SpeciesShapes.SPECIES_IDS.has(species)` уже обобщён; `add_tree` через SpeciesShapes заработает для 9 |
| `src/forest/diorama.gd` | — | правок не требуется (делегирует в DioramaBuilder/ForestView) |
| `src/forest/visual/low_poly_builder.gd` | — | правок не требуется (все примитивы уже есть) |

### 3.3. UI (dev-2)
| Файл | Место | Изменение |
|---|---|---|
| `src/presentation/app.gd` | :29-34, :234-251, :253-257, :622-632, :634-646, :647-656, :738-746 | `DURATION_PRESETS` не менять; `_build_duration_list` добавляет тестовую запись `{focus_minutes:1, rest_minutes:5, test:true}` последней и не дублирует 1-мин пользовательскую; `_selected_minutes_for` находит 1 при `focus_ms==60000`; `_on_start_requested(1, species)` уже даёт `1*60000`; `_on_selection_changed` при `minutes==1` не пишет `focus_duration_ms`/`rest_duration_ms`, но сохраняет `selected_species`; `_on_test_focus_requested` без изменений (кнопка настроек); `_sync_home_selection_from_settings` не должен возвращать 1-мин выбор после теста (в настройках его нет) |
| `src/presentation/home_screen.gd` | :119-123, :162-183, :260-277, :294-298 | чип `Duration1Test` «1 мин · тест» из записи `test:true`; шрифт/отступы, чтобы 5 кнопок не переполняли ряд; `_rest_minutes_for(1)` = 5; выделение/`_on_duration_pressed(1)` без изменений логики; `_species_name_for` уже из `FocusSession.SPECIES_LABELS`; 9 карточек — проверить ширину/подписи; `set_selection` должен корректно принимать 1 |
| `src/presentation/settings_screen.gd` | :226-236, :330-337, :600-610 | список видов из `FocusSession.SPECIES` вместо `["pine","oak","birch"]`; раскладка 9 кнопок (ScrollContainer/Grid), имена `SpeciesOption_<id>` сохранить; `StartTestFocusButton` без изменений |
| `src/presentation/tree_preview_3d.gd` | :11, :177 | код не менять (после расширения `SPECIES_IDS` работает для 9); при желании `variation_seed` для карточек |
| `src/presentation/ui_format.gd` | :5-9 | `SPECIES_LABELS` дополнить 6 подписями или делегировать в `FocusSession.SPECIES_LABELS` (единый источник) — `statistics_screen`/`settings_screen` показывают названия видов в истории |
| `src/presentation/focus_screen.gd` | :182-187, :239-245, :304-305 | правок кода не требуется (рост/подпись уже от `planned_ms`, вид из `SPECIES_LABELS`); проверить 60 000 мс и новые виды визуально |
| `src/presentation/complete_screen.gd` | :82, :118-121, :145-146 | правок не требуется; проверить новые виды и 0 растений/1 мин |
| `src/presentation/statistics_screen.gd` | :472 | использует `UIFmt.species_name` → подхватит 9 подписей |

### 3.4. Тесты, фикстуры, документация (tester / analyst)
| Файл | Место | Почему затронуто |
|---|---|---|
| `tests/unit/test_focus_controller.gd` | :75 | `t.eq(snap.species_list, ["pine","oak","birch"])` → обновить на 9 id в каноническом порядке; :402-403 `cactus`/42 по-прежнему invalid |
| `tests/unit/test_models.gd` | :109-115, :119-135 | добавить валидность 6 новых видов и отказ `cactus`; `AppSettings.PRESETS.size()==4` и `DEFAULT_SPECIES=="pine"` сохраняются |
| `tests/unit/test_forest_visual_stage004_005.gd` | :36 | цикл `for sp in ["pine","oak","birch"]` → 9 видов (LOD0 ≤260, LOD1 ≤60, LOD1 < LOD0, кэш, stage≤1 → LOD1); :52 fallback `cactus` → pine сохраняется |
| `tests/unit/test_forest_stage004.gd` | :120-128, :574 | `BASE_SCALES` pine/oak/birch сохраняются; добавить 6 новых видов (ростущая шкала, размещение, без регрессий) |
| `tests/stage_004/test_w01_w04.gd` | :267-268 | `species_list` расширить до 9; W02 «все виды доступны и сохраняются» |
| `tests/dev_ui/test_diorama.gd` | :60-77, :90-105 | циклы по 3 видам расширить до 9 (3 варианта высот, детерминизм, саженцы); showcase 3/2/2 и 1097 tris не менять |
| `tests/dev_ui/test_ui_flow.gd` | :103-124, :130-150 | уже итерирует `species_list`; добавить чип `Duration1Test`, старт 1 мин → таймер `01:00`, 50% на 30 с, завершение → 0 растений, remainder 60000, экран завершения, отмена; проверить отсутствие переполнения `DurationRow`; выбор каждого из 9 видов и `Species_*` |
| `tests/stage_007/test_02_backup_ui.gd`, `tests/stage_007/test_d01_d04.gd`, `tests/unit/test_backup_stage007.gd`, `tests/unit/test_repository.gd` | фикстуры с `"species":"pine"/"oak"/"birch"` | старые фикстуры должны продолжать проходить без изменений (обратная совместимость); добавить новые: сессия/дерево/настройки с `spruce/maple/willow/larch/rowan/cherry`, экспорт→импорт→roundtrip, отклонение `cactus`, сессия `planned_ms=60000` |
| `tests/stage_002/*`, `tests/stage_005/*`, `tests/stage_006/*` | — | не менять; прогнать без регрессий |
| `tests/dev_ui/capture_screens.gd` | — | добавить скриншоты: главная с 9 видами и чипом «1 мин · тест», фокус 1 мин на 0/50/100%, диорама со всеми 9 видами |
| `docs/ASSET_CATALOG.md` | :28-48, :63-68, :100-103 | таблица пород → 9 строк + факт tris/LOD1; `TreeMeshLibrary`/`ForestBatches` лимиты: батчи деревьев до 54 (9×3×2), budgets в `ForestView` пересчитать; примечание, что showcase остаётся 3 вида |
| `docs/DECISIONS.md` | T23/T24 | добавить T25 (тестовая длительность 1 мин: чип на главной, не персистится, R01 без исключений) и T26 (9 видов, палитры/геометрия, сохранение schema v1); `CHANGELOG.md`/`RELEASES.md` — release-ops |

## 4. Миграция сохранений и резервных копий
- **Формат не меняется**: `state.json` schema v1, бэкап `living-forest-backup` schemaVersion 1, checksum SHA-256, лимиты и набор полей — без изменений. Миграция данных не требуется: старые документы содержат только `pine/oak/birch`, которые остаются валидными в новом списке из 9.
- **Обратная совместимость «новое → старое»**: APK v0.2.x с 3 видами отклонит сохранение/бэкап, где встречается новый вид (`invalid_session_species`/`invalid_tree_species`/`invalid_settings_species`/`invalid_species`) — это ожидаемое поведение строгой валидации; откат версии APK с уже посаженными новыми видами не поддерживается (данные не теряются, старая версия просто не примет файл). Зафиксировать в release notes.
- **Санитизация рендера**: `TreePreview3D`, `TreeMeshLibrary.get_tree_mesh`, `ForestBatches.apply`, `DioramaBuilder` при неизвестном id (например, повреждённые данные в обход валидации) по-прежнему сводят к `pine` — не падать; `ForestBatches`/`ForestView.species_counts` не должны терять новые виды.
- **Импорт в активной сессии**: без изменений — отказ до завершения (D03/T18). Импорт с новыми видами/1-мин сессиями валиден; импорт со старыми данными — валиден; `pre_import` snapshot ≤3 работает как раньше.
- **settings.selected_species** при загрузке: `AppSettings.from_dict` берёт валидный вид, иначе `pine`; `HomeScreen`/`SettingsScreen` при неизвестном выбранном виде сбрасывают на первый (`pine`).
- **Остаток/история**: `reward_remainder_ms` может стать `60000` после тестового фокуса; это штатное значение R01 (не ошибка), статистика считает успешные минуты `successful_ms=60000` = 1 мин.

## 5. Критерии приёмки
1. **Тестовая длительность**: на главной в ряду длительностей виден чип «1 мин · тест» (`Duration1Test`), 5 кнопок не переполняют панель на 720×1280; обычные 15/25/50/90 и `AppSettings.PRESETS` не изменены; кнопка «Начать тестовый фокус · 1 мин» в настройках работает.
2. **Сессия 1 мин**: `planned_ms=60000`, таймер `01:00`, на 30 с — «Рост: 50%» и `FocusProgress=50`, на 60 с — completed, рост 100%, `0` растений, `reward_remainder_ms += 60000`; повторный запуск снова +60000; 25×1 мин → 1 растение; отмена — без награды и без изменения остатка, факт в истории, 0 минут в итоге; `focus_duration_ms`/`rest_duration_ms` не перезаписаны выбором чипа.
3. **9 видов в ядре**: `FocusSession.SPECIES` — 9 id в порядке §2; `SPECIES_LABELS` и `UIFmt.species_name` дают подписи §2.1; `LFValidation.validate_species` принимает все 9 и отклоняет `cactus`/нестроки; `AppSettings.apply_patch`/`from_dict` сохраняют любой из 9; `SaveState`/`BackupCodec` принимают сессии/деревья/настройки с любым из 9; неизвестный id отклоняется с прежними кодами ошибок.
4. **Модели**: `SpeciesShapes.SPECIES_IDS` — 9; для каждого вида 3 варианта с разной высотой, детерминированные по seed, LOD0 ≤260 tris, LOD1 ≤60 tris и легче LOD0, stage≤1 использует LOD1; 6 новых видов имеют палитры §2.2, геометрию §2.3–2.4, саженцы §2.5; pine/oak/birch меши побайтно/по полигонажу не изменились (103/136–156/123; LOD1 40/50/60).
5. **3D-превью и UI**: карточки `Species_<id>` на главной для всех 9 видов (3D-превью, подпись, выделение, без замков), скролл; в настройках 9 кнопок `SpeciesOption_<id>` без горизонтального переполнения; выбор сохраняется как `selected_species` и восстанавливается после перезапуска; экран фокуса/завершения показывает выбранный вид и его подпись; `TreePreview3D` корректен для всех 9 (auto-fit для высокой ели и широкой ивы).
6. **Лес**: посадка/рост/размещение каждого из 9 видов — дерево на land (не вода/скала), `growth_floor`/масштаб по R02, `TreeMeshLibrary`/`ForestBatches` создают батчи для всех 9×3 вариантов; showcase по-прежнему 7 деревьев 3/2/2 (1097 tris); 1000 деревьев смешанных 9 видов в бюджете трис (≤120k деревья) и без ошибок/утечек.
7. **Бэкапы**: экспорт→импорт состояния с 9 видами, деревьями, `planned_ms=60000`, `reward_remainder_ms=60000` — побайтное равенство сессий/деревьев/настроек/остатка; старые бэкапы 3 видов импортируются без изменений; повреждённые/неизвестный вид/активная сессия — отказ без потери данных.
8. **Визуальная проверка**: скриншоты (720×1280 headless/локально и эмулятор с `gl_compatibility` как T10/T14): главная с 9 карточками и чипом «1 мин · тест», фокус 1 мин на 0/50/100% для нескольких новых видов, диорама со всеми 9 видами — силуэты/цвета различимы, нет клиппинга, тач-цели ≥96 px, контраст текста ≥4.5:1.
9. **Отсутствие регрессий**: `tests/unit/run_core_tests.gd` PASS; `test_diorama` 84 PASS (+ новые проверки); `test_ui_flow` 104 PASS (+ новые); `test_stats_settings` 173 PASS; `smoke_test.gd` SMOKE PASS; `tools/test-acceptance.ps1` 45 PASS / 0 FAIL / 3 BLOCKED (F07-android, F10-android, D01-device), новых FAIL/BLOCKED нет; `docs/ASSET_CATALOG.md` обновлён.
10. **R01/R02/R05 и негативные сценарии** (нулевая/отрицательная длительность, двойной старт, двойное завершение, отмена на границе, kill/restart, смена часов, офлайн, импорт невалидных данных) — поведение не меняется.

## 6. Тест-матрица
| ID | Проверка | Уровень/файл | Ожидание |
|---|---|---|---|
| T01-duration | `validate_duration_ms(60000)` ok; `start_focus(sp,60000)` → `planned_ms=60000`, deadline=start+60000; R01: completed → 0 деревьев, remainder 60000; повтор 25× → 1 дерево; история/статистика: 1 успешная минута | unit (`test_focus_controller`, `test_models`, `test_reward_policy`), stage_002 | PASS, существующие R01-тесты без изменений |
| T02-ui-chip | Главная: `Duration1Test` «1 мин · тест» виден в `DurationRow`; 5 кнопок в пределах панели; нажатие выбирает 1, `StartButton` запускает сессию 60000, таймер `01:00`; через 30 с 50%, через 60 с completed+0 растений; `focus_duration_ms` остаётся прежним; настройки: `StartTestFocusButton` работает | dev_ui (`test_ui_flow`), скриншот | PASS |
| T03-ui-cancel | 1 мин: отмена на 30 с → «Рост» остановлен/увядание, cancelled, остаток не изменён; отмена на границе → приоритет завершения | dev_ui/unit | PASS (F05 без регрессий) |
| SP01-core | 9 id в `FocusSession.SPECIES`, 9 подписей, `UIFmt.species_name`; `validate_species` ok для 9, invalid для `cactus`/null/42 | unit (`test_models`, `test_focus_controller`) | PASS |
| SP02-settings | `AppSettings.apply_patch({"selected_species": id})` ok для всех 9; `from_dict` сохраняет; `selected_species` переживает restart; `SaveState`/`BackupCodec` принимают 9 видов в сессии/дереве/настройках | unit (`test_models`, `test_repository`, `test_backup_stage007`) | PASS |
| SP03-meshes | 9 видов × 3 варианта: LOD0 ≤260, LOD1 ≤60, LOD1<LOD0, детерминизм, 3 разные высоты, stage≤1 → LOD1; `cactus` → pine; pine/oak/birch счётчики tris не изменились; новые палитры применены (цвета вершин присутствуют) | unit (`test_forest_visual_stage004_005`), dev_ui (`test_diorama`) | PASS |
| SP04-diorama | `DioramaBuilder.build_scene` с earned-лесом из 9 видов: все виды в меше/`species_counts`; showcase 7 деревьев 3/2/2, ≤8000 tris; скриншот диорамы 9 видов — различимость | dev_ui (`test_diorama`), capture_screens | PASS |
| SP05-plant | `TreePlacement.place_rewards`/`place_trees` для каждого из 9 видов: land, без пересечений/воды, id/ordinal, `growth_floor=0`; повтор идемпотентен; невалидный вид отклонён | unit (`test_forest_stage004`), stage_004 W01/W02 | PASS |
| SP06-grid | `ForestView.sync_from_state`/`ForestBatches.apply` с 9 видами (по 3 варианта): батчи `species_variant_lod` для всех, `species_counts` содержит все 9; 1000 деревьев смешанных видов: tree tris ≤120k, без ошибок | unit (`test_forest_visual_stage004_005`), perf-замер P01 | PASS (draw calls — см. риск §7) |
| SP07-ui-species | Главная: 9 карточек `Species_<id>` (3D-превью, подпись, выделение, enabled); скролл не ломает панель; настройки: 9 `SpeciesOption_<id>` без overflow; выбор каждого вида → `selected_species`, экран фокуса/завершения показывает имя и меш вида | dev_ui (`test_ui_flow`, `test_stats_settings`, `test_update_layout`), скриншоты | PASS |
| SP08-backup | Roundtrip состояния с 9 видами + 1-мин сессией/остатком 60000: экспорт→импорт равенство; старый бэкап 3 видов импортируется; новые виды в старом APK отклоняются (юнит на strict-валидацию); повреждённый/чужой вид → отказ без потери данных | unit (`test_backup_stage007`), stage_007 D02/D03, dev_ui (`test_02_backup_ui`) | PASS |
| SP09-regress | `run_core_tests.gd`, `test_diorama` 84+, `test_ui_flow` 104+, `test_stats_settings` 173, `smoke_test.gd`, `tools/test-acceptance.ps1` 45 PASS/0 FAIL/3 BLOCKED; ручная/эмуляторная проверка V01/V02 для новых экранов | все | PASS |
| SP10-visual | Скриншоты: главная (9 карточек + чип), фокус 1 мин (0/50/100%), завершение, диорама 9 видов; эмулятор (`gl_compatibility`, T10/T14) | capture_screens, emulator | PASS/PARTIAL (по доступности устройства; симуляцию не выдавать за устройство) |

Команды (локальный тулчейн `.tools/`, глобальные настройки не менять):
```powershell
# unit + visual suite
.tools\godot\Godot_v4.4.1-stable_win64_console.exe --headless --path . --script res://tests/unit/run_core_tests.gd
# UI flow / diorama / stats+settings / update layout / smoke
... --headless --path . --script res://tests/dev_ui/test_ui_flow.gd        # 104 PASS baseline
... --headless --path . --script res://tests/dev_ui/test_diorama.gd        # 84 PASS baseline
... --headless --path . --script res://tests/dev_ui/test_stats_settings.gd # 173 PASS baseline
... --headless --path . --script res://tests/dev_ui/test_update_layout.gd
... --headless --path . --script res://tests/smoke_test.gd                 # SMOKE PASS
# acceptance (этапы 002/004/005/006/007)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1   # 45 PASS / 0 FAIL / 3 BLOCKED baseline
```

## 7. Риски и открытые вопросы
- **Draw calls/батчи**: `ForestBatches` создаёт батч на `species:variant:lod`; с 9 видами максимум 54 батча деревьев (было 18) + земля/вода/скалы/подлесок → ориентир `ForestView` ≤35 draw calls (ASSET_CATALOG) может быть превышен в худшем случае (все 9 видов × 3 варианта в смешанном лесу). Нужно либо подтвердить новый бюджет (≤54 батчей деревьев, ≤70 draw calls) и замерить P01 на 1000 деревьев, либо ограничить варианты для редких видов (LOD1-слияние) — решение тимлида; по умолчанию расширить бюджет и зафиксировать факт в `ASSET_CATALOG.md`.
- **Порог «84/104/173»**: тесты `test_diorama`/`test_ui_flow`/`test_stats_settings` жёстко считают PASS-проверки; новые проверки увеличат счётчики — приёмка «не меньше baseline, 0 FAIL».
- **Ширина карточек/чипа на 720 px**: «Лиственница» и «1 мин · тест» могут не влезть в текущие 146 px/26 px; допустимо уменьшить шрифт/ширину карточек (без изменения числа видимых элементов и без overflow), проверить `test_update_layout`.
- **Обратная совместимость APK**: бэкап/сохранение с новыми видами не читается старым APK v0.2.x (строгая валидация) — предупредить в release notes; откат версии не поддерживается.
- **Диорама-шоукейс**: если product захочет показывать новые виды в пустом лесу, тест `test_diorama` (7 деревьев, 3/2/2, 1097 tris) и лимит ≤8000 tris придётся пересматривать; в этой спецификации showcase не меняется.
- **Визуальная приёмка на устройстве**: эмулятор без Vulkan (T10/T14) — скриншоты делать с `gl_compatibility`; реальное устройство остаётся PARTIAL, как и в этапах 003–007.
- **R01 и продуктовая трактовка «дерево созревает за 1 минуту»**: в этой спецификации это визуальный рост саженца на экране фокуса (0→100% за 60 с), при этом награда остаётся 0 растений (R01@1, T23). Если пользователь ожидает, что за 1 минуту в лесу появится взрослое дерево, это изменит R01 — требует явного решения пользователя, не реализовывать по умолчанию.
