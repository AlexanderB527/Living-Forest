# Каталог графических ресурсов

Исходные визуальные ориентиры в `references/` не предназначены для копирования как ассеты (исключены из импорта и APK через `references/.gdignore`). Использовать оригинальные процедурные модели или ресурсы с лицензией, совместимой с распространением APK; вести source, author, license, attribution, modifications, polycount, texture size.

## Фактически реализованные ассеты (этапы 002–005, по состоянию на 2026-12-28)

Все перечисленные ниже ассеты — **оригинальный процедурный GDScript** проекта Living Forest; внешние модели, текстуры, спрайты, HDRI, шрифты и звуки не используются. Общие атрибуты для всех строк таблицы: `author = команда Living Forest`; `license = оригинал проекта (без внешних ассетов)`; `attribution = не требуется`; `modifications = —`; `textures = нет` (только vertex colors / векторные примитивы; 0 байт текстур). Полигонаж — по данным `reports/003-visual.md` (фактические замеры `SpeciesShapes`/`DioramaBuilder`), если не указано иное.

### Ядро процедурной генерации (не самостоятельные ассеты, а код-билдеры)

| Файл | `class_name` | Роль | Source / License |
|---|---|---|---|
| `src/forest/visual/low_poly_builder.gd` | `LFLowPoly` | Flat-shaded билдер: треугольники/грани с плоскими нормалями и vertex colors, конусные ярусы (`add_cone_tier`), фасеточные икосаэдры/блоб (`add_icosahedron`/`add_faceted_blob`), стволы (`add_trunk`), полосы коры (`add_bark_band`), `SurfaceTool`→`ArrayMesh`. Собственной геометрии не хранит | процедурный GDScript, оригинал проекта, textures=нет |
| `src/forest/visual/lf_palette.gd` | `LFPalette` | Палитра: фон/панели/UI-токены, трава/дёрн/слои почвы, камни, трава-пучки, 9 видов деревьев (dark/mid/light, стволы, кора, ягоды, акценты) | процедурный GDScript (константы цветов), оригинал проекта |
| `src/forest/visual/diorama_camera.gd` | `DioramaCamera` | Orthographic iso-камера: yaw 45°, pitch −35.264°, дистанция 40, near 0.1, far 100, margin 1.08; `fit_to_aabb`/`fit_to_bounds`/`projected_pixel_bounds` | процедурный GDScript, оригинал проекта |

### Диорама и окружение (этапы 003/009; v0.4.0 — единый ForestView)

| Ассет | Файл / источник | Варианты | Polycount (факт) | Материал / textures |
|---|---|---|---:|---|
| `DioramaBuilder` — только общий материал «LivingForestLowPoly» (roughness 0.9, metallic 0, specular 0.15); showcase-фикстура, деревья-обманки и showcase-пруд удалены в v0.4.0 | `src/forest/visual/diorama_builder.gd` (`make_material`) | 1 | — | vertex colors, textures=нет |
| Плита-срез почвы ring1 8×8×1.2 м (дёрн + 2 слоя почвы + скальные выступы по периметру; низ y=−1.2) | `src/forest/visual/chunk_mesher.gd` (`build_plinth_mesh`), `src/forest/forest_view.gd` (`Plinth`) | 1 на `(seed, generator_version=2)` | **200 tris** (5 сегментов/сторона = 120 tris + 4 скальных выступа; бюджет ≤200) | vertex colors, «LivingForestLowPoly», textures=нет |
| Природный участок пустого старта (декор без деревьев): плита, земля LOD0, пруд ring1, камни, подлесок | `ForestView` + `ForestField` + `ChunkMesher` + `UndergrowthMesher` | `(seed, generator_version=2)`, 0 деревьев | **≈2856 tris, 10 draw calls** (факт, `within_budget`; 1 материал, 0 текстур) | vertex colors, textures=нет |
| Пруд ring1 (детерминированный, в одном из передних углов вне центральной поляны `|x|,|z|>3.0`, центр 3.6, радиусы 0.40/0.50, дно −0.24; **3 водные клетки** в 8×8) | `src/core/forest_field.gd` (`POND_*`, `_pond_depth`), меш `src/forest/visual/chunk_mesher.gd` (`build_water_mesh`) | 1 на seed (угол детерминирован) | входит в ≈2856 tris / 10 draw calls пустого участка; 1 draw call воды, без анимации/волн/водопадов | `WATER_LIGHT/MID/DEEP` (`chunk_mesher.gd`), textures=нет |
| Окружение/свет сцены `Diorama` (не меш): Environment `#10231B`, ambient `#9FB7A0` 0.38, FILMIC; Sun `#FFD9A0` 1.45, ORTHOGONAL shadow, atlas 2048; Fill `#8FB4C8` 0.25; ortho auto-fit по bounds | `src/forest/diorama.gd`, `src/forest/diorama.tscn` | 1 | — | без текстур/HDRI |

### Породы деревьев (3D, этапы 003/008; `species_shapes.gd`)

Детерминированы по `variation_seed` (`variant = absi(seed) % 3` — 3 варианта на породу; высота/ширина ±5–6%, поворот, jitter, оттенки граней). Плоские грани, vertex colors, textures=нет; source=`src/forest/visual/species_shapes.gd`, author=команда Living Forest, license=оригинал проекта, modifications=—.

С v0.3.0 (этап 008) каталог пород расширен с 3 до **9 видов** в каноническом порядке: `pine, spruce, oak, birch, maple, willow, larch, rowan, cherry` (полный контракт — `docs/STAGE_008_TEST_SPECIES.md`). Pine/oak/birch не изменены (103 / 136–156 / 123 tris). Все виды — оригинальный процедурный GDScript на примитивах `LFLowPoly` (`add_trunk`, `add_cone_tier`, `add_faceted_blob`, `add_bark_band`), 0 текстур; бюджеты LOD0 ≤260 tris, LOD1 ≤60 tris.

| Порода | Варианты (базовая высота × ширина, м) | Геометрия | Polycount LOD0 (факт) | Палитра |
|---|---|---|---:|---|
| Сосна `pine` | 3: 2.75×1.25, 3.25×1.45, 2.45×1.15 | 5-гранный ствол + 4 конусных яруса (7–8 граней, twist) с осями и смещениями | 103 tris все 3 варианта (бюджет ≤260) | `PINE_TRUNK`, `PINE_DARK/MID/LIGHT` |
| Ель `spruce` | 3: 3.60×1.55, 3.95×1.70, 3.35×1.45 | Узкая высокая пирамида: 5-гранный ствол (0.30h) + 5 плотных конусных ярусов (6/7/6/7/6 граней, twist 0.30), радиус к вершине ×(1−0.64t); темнее и синее сосны | 109 tris все 3 варианта (бюджет ≤260) | `SPRUCE_TRUNK` `#5A4330`, `SPRUCE_DARK #245C4C`, `SPRUCE_MID #2E7058`, `SPRUCE_LIGHT #3F8C68` |
| Дуб `oak` | 3: 2.15×1.85, 2.35×2.05, 1.95×1.65 | 6-гранный ствол, 2 короткие ветви, 5–6 фасеточных блобов-икосаэдров (в варианте 0 — 5 блобов) | 136 tris (v0), 156 tris (v1/v2) (бюджет ≤260) | `OAK_TRUNK`, `OAK_DARK/MID/LIGHT` |
| Берёза `birch` | 3: 2.95×1.20, 3.15×1.35, 2.70×1.10 | 5-гранный светлый ствол, 3 тёмные полосы коры, 4 фасеточных блоба | 123 tris все 3 варианта (бюджет ≤260) | `BIRCH_TRUNK`, `BIRCH_DASH`, `BIRCH_DARK/MID/LIGHT` |
| Клён `maple` | 3: 2.55×2.10, 2.80×2.30, 2.35×1.95 | Выше и стройнее дуба: высокий 6-гранный ствол (0.50h) + округлая крона из 6 блобов (v0 — 5); верхние грани с тёплым акцентом `MAPLE_ACCENT`, нижние — тёмно-зелёные | 116 tris (v0), 136 tris (v1/v2) (бюджет ≤260) | `MAPLE_TRUNK` `#5A3E2A`, `MAPLE_DARK #4E7F2E`, `MAPLE_MID #6E9E38`, `MAPLE_LIGHT #A9B84A`, `MAPLE_ACCENT #C98B3A` |
| Ива `willow` | 3: 2.30×2.60, 2.50×2.85, 2.10×2.35 | Широкая «плакучая»: 5-гранный наклонённый ствол (0.38h), 2 короткие ветви (4-гран.) + 1 верхний блоб + 5–6 вытянутых вниз блобов по периметру (радиус по y ×1.6), светлая сизая зелень | 153 tris (v0), 173 tris (v1/v2) (бюджет ≤260) | `WILLOW_TRUNK` `#6B5238`, `WILLOW_DARK #5C8A4A`, `WILLOW_MID #7DA65A`, `WILLOW_LIGHT #A8C97C` |
| Лиственница `larch` | 3: 3.45×1.35, 3.20×1.25, 3.70×1.45 | Хвойная, но светлая жёлто-зелёная: 5-гранный ствол (0.42h) + 4 конусных яруса (6/7/6/7 граней) с увеличенным шагом и просветами, светлые вершины | 91 tris все 3 варианта (бюджет ≤260) | `LARCH_TRUNK` `#6A4E36`, `LARCH_DARK #6B8F3A`, `LARCH_MID #86A845`, `LARCH_LIGHT #B0C75C` |
| Рябина `rowan` | 3: 1.95×1.25, 2.15×1.35, 1.80×1.15 | Небольшое тонкое деревце: 5-гранный ствол (0.55h) + 3 малых блоба-«зонтика» + 2 (v0/v2) или 3 (v1) красных блоба-ягоды (радиус ≈0.12 ширины, ~0.14 м) на нижнем краю кроны | 113 tris (v0/v2), 133 tris (v1) (бюджет ≤260) | `ROWAN_TRUNK` `#7A6A55`, `ROWAN_DARK #3F7A3A`, `ROWAN_MID #559446`, `ROWAN_LIGHT #76B257`, `ROWAN_BERRY #C63A2E` |
| Вишня `cherry` | 3: 2.05×2.20, 2.25×2.40, 1.90×2.00 | Низкий тёмный 5-гранный ствол (0.45h) + 2 ветви (4-гран.) + широкая плоская «шапка» из 4–5 розовых блобов цветения (v0 — 4), верхние грани светлые, нижний центральный — `CHERRY_CORE` | 113 tris (v0), 133 tris (v1/v2) (бюджет ≤260) | `CHERRY_TRUNK` `#4E3A32`, `CHERRY_DARK #D98BA6`, `CHERRY_MID #F0AFC2`, `CHERRY_LIGHT #FBD7E0`, `CHERRY_CORE #E87E9C` |
| Саженец 3D (в лесу; рост по `ForestGrowth.visual_scale`, `SPROUT_BASE_SCALE=0.50` с v0.4.0) | 9 видов (`pine`/`spruce`/`oak`/`birch`/`maple`/`willow`/`larch`/`rowan`/`cherry`), `growth` 0.15–1.0 | хвойные (pine/spruce/larch) — 5-гранный ствол + 2 конусных яруса (6 граней) вида; лиственные (oak/maple/cherry/willow) — 5-гранный ствол + 1 блоб палитры вида; birch — ствол + полоса коры + 1 блоб; rowan — ствол + блоб + ягода-октаэдр (8 tris) | 33–49 tris | палитра вида |
| LOD1 деревьев для леса этапа 004/008 (`TreeMeshLibrary`, `src/forest/visual/tree_mesh_library.gd`) | **9 пород × 3 варианта**; используется для внешних колец (`ring > 4`) и молодых/саженцев (`stage <= 1`); кэш по `(species, variant, lod)` (9×3×2 = 54 меша) | pine — 4-гран. ствол + 2 конуса (5 граней); spruce — 4-гран. ствол + 2 узких конуса (5 граней); larch — 4-гран. ствол + 2 светлых конуса (5 граней); oak — ствол + 2 блоба; maple — ствол + 2 блоба (`MAPLE_*`/акцент); willow — ствол + 2 вытянутых вниз блоба; rowan — ствол + блоб кроны + блоб-ягода; cherry — ствол + 2 розовых блоба; birch — ствол + полоса коры + 2 блоба | pine 40, spruce 40, larch 40, oak 50, maple 50, willow 50, rowan 50, cherry 50, birch 60 tris (бюджет ≤60) | палитра вида |

### 3D-превью деревьев в UI (этап v0.1.0) и исторический 2D-саженец

С финальной доработки v0.1.0 (2026-12-29) карточки пород на главной, экран фокуса (рост/увядание) и экран завершения используют реальное 3D-превью `src/presentation/tree_preview_3d.gd` (`TreePreview3D`): `SubViewportContainer` + прозрачный `SubViewport` + ортографическая `Camera3D` + меши `SpeciesShapes.build_tree(species, variation_seed)` с общим материалом `DioramaBuilder.make_material()` (`LivingForestLowPoly`). С v0.3.0 (этап 008) используются все **9 пород** (`pine`/`spruce`/`oak`/`birch`/`maple`/`willow`/`larch`/`rowan`/`cherry`, 3 варианта), `growth` 0.0–1.0 (масштаб; на экране фокуса 0→100% за 60 с тестовой минуты), `wither` 0.0–1.0 (наклон + оттенок); текстуры не используются. Карточки видов на главной — `Species_<id>` (3D-превью, подпись, выделение, без замков, горизонтальный скролл), в настройках — `SpeciesOption_<id>` (сетка 3×3).

| Ассет | Файл / источник | Варианты | Объём | Материал / textures | Статус |
|---|---|---|---|---|---|
| `SaplingGrowth` (`src/presentation/sapling_growth.gd`) — оригинальная векторная иллюстрация через `_draw()` (`draw_colored_polygon`/`draw_line`/`draw_circle`), не 3D-меш, автор=команда Living Forest, лицензия=оригинал проекта | процедурный GDScript, оригинал проекта | 9 записей `SPECIES`: `pine` (conifer, 3 яруса), `spruce` (conifer, 4 яруса), `oak` (broad), `birch` (slender, белый ствол + штрихи), `maple` (broad), `willow` (weeping), `larch` (conifer, 3 яруса), `rowan` (broad + ягоды), `cherry` (broad); `growth` 0.0–1.0 (росток при <0.14, затем саженец), `wither` 0.0–1.0 (увядание при отмене) | 2D-полигоны (не триангулированный меш; polycount не применим), 0 текстур | вершины/цвета задаются кодом; textures=нет | **В UI больше не используется** (v0.1.0): оставлен только для dev-probe (`tests/dev_ui/probe_draw.gd`)/истории; не входит в сцену и не является наградой |

Примечание: с v0.3.0 (этап 008) все 9 пород реализованы в 3D (`SpeciesShapes`), включая саженцы `add_sapling`; 9 записей `SaplingGrowth` — исторические векторные превью (dev-probe), не 3D-породы и не награды. С v0.4.0 (этап 009) showcase-фикстура удалена из UI: пустой старт — природный участок `ForestView` без деревьев (0 чужих деревьев), бейдж «Ваш лес · 0»; старые showcase-методы `DioramaBuilder` удалены, пруд строится из `ForestField` ring1.

### Тестовая длительность 1 мин, 9 видов и ForestSync (v0.3.0–v0.4.0, этапы 008/009)

- Тестовая длительность **60 000 мс**: чип «1 мин · тест» (`Duration1Test`) последним в ряду длительностей на главной (`HomeScreen`) + кнопка «Начать тестовый фокус · 1 мин» (`StartTestFocusButton`) в настройках. Обычные пресеты 15/25/50/90 не изменены; выбор тестового чипа не перезаписывает `focus_duration_ms`/`rest_duration_ms`.
- С **v0.4.0 (этап 009)** тестовая сессия помечается `is_test=true` и при успешном завершении высаживает 1 дерево выбранного вида (все 9) сразу полностью взрослым: `growth_floor = ForestGrowth.FULL_AGE_MS` (7 дней), `planted_utc_ms = deadline`; остаток R01 не меняется. Обычные сессии R01/R02 без изменений: 25 мин → 1 растение (саженец, `growth_floor=0`, `reward_remainder_ms=0`). `ForestGrowth.SPROUT_BASE_SCALE` увеличен 0.28→**0.50**, чтобы саженец был заметен в лесу.
- Превью саженца на экране фокуса (`TreePreview3D.growth`, `FocusProgress`, подпись «Рост: N%») проходит 0→100% за 60 с; завершение показывает полностью выросшее дерево выбранного вида и для тестовой сессии подпись «Тестовый режим · дерево высажено взрослым».
- Контракты: виды/палитры — `docs/STAGE_008_TEST_SPECIES.md`, ForestSync/пруд/взрослое дерево — `docs/STAGE_009_FOREST_SYNC.md`.

### Иконки и системные векторные ресурсы

| Ассет | Файл / источник | Варианты | Объём | Лицензия / textures |
|---|---|---|---|---|
| Иконка приложения | `assets/icon.svg` (оригинальный SVG проекта, этап 001) | 1 | векторный SVG | оригинал проекта; textures=нет (растровых текстур нет) |
| Иконка уведомления Android (монохромный лист) | `src/android/plugin/src/main/res/drawable/ic_stat_leaf.xml` | 1 | векторный drawable | оригинал проекта; textures=нет |

### Лес и подлесок (3D, этап 004; `src/forest/forest_view.gd`, `src/forest/visual/*`)

Оригинальные процедурные меши без текстур (vertex colors, 1 общий материал «LivingForestLowPoly»); author=команда Living Forest, license=оригинал проекта, modifications=—, textures=нет. Чанки/кольца — по `ForestConfig`/`ForestField` этапа 004; скрытые чанки не строятся; перестройка земли/воды/скал/подлесока только при смене `(seed, generator_version, ring)`, деревья — MultiMesh при изменении состояния/роста.

| Ассет / узел | Source | Варианты / LOD | Polycount / лимиты (факт) |
|---|---|---|---|
| `ForestView` (корневой узел леса: `Plinth`, `GroundLod0`, `GroundLod1`, `Water`, `Rocks`, `Undergrowth`, `Trees`) | `src/forest/forest_view.gd` | кольца 1..10 (`4k²` чанков: ring1=4, ring10=400), только раскрытые чанки; **используется всегда, включая пустой старт** (0 деревьев, не showcase; природный участок-декор) | Бюджеты v0.4.0: **≤70 draw calls (`MAX_DRAW_CALLS=70`), ≤180k tris (`MAX_TRIANGLES=180000`), деревья ≤120k tris**. Факт v0.4.0: пустой участок ≈**2856 tris / 10 draw calls**; **1000 смешанных 9 видов** (seed 54321): **50 батчей, 61–63 draw calls, 100386–108840 tris** (деревья 70487–70961), `within_budget=true`. Историч. факт этапа 004 для 1000 сосен (seed 12345, 3 породы): 14 draw calls / ≈69.9k tris (3-видовая раскладка). 1 материал, 0 текстур |
| Земля (`ChunkMesher.build_ground_mesh` / `build_ground_mesh_for_chunks`) | `src/forest/visual/chunk_mesher.gd` | LOD0 — кольца ≤2, клетка 0.25 м, **16×16 клеток/чанк**; LOD1 — внешние кольца, клетка 1.0 м (4×4); 4×4 м чанк; цвета по высоте/биому (подводная, песок, поляна, холм, трава), бесшовные высоты из `ForestField` | LOD0: **512 tris/чанк** (16×16 клеток; 4 чанка ring1 = 2048 tris); LOD1: 32 tris/чанк; ≤16k tris при ring10 |
| Вода (`ChunkMesher.build_water_mesh`) | `src/forest/visual/chunk_mesher.gd` | один плоский гранёный меш на раскрытую территорию, y = `WATER_LEVEL + 0.008`; рисуется там, где `ForestField.height_at < WATER_LEVEL`; шаг 0.25 (ring ≤2) / 0.5 (ring ≤4) / 1.0 (внешние); вне центральной поляны (`WATER_FREE_R=3.0`) — включая **пруд ring1 (3 водные клетки)**; цвет по глубине (`WATER_LIGHT`→`WATER_DEEP`) | ≤2000 tris (тест), 1 draw call, без анимации |
| Скалы (`ChunkMesher.build_rock_mesh` + `build_rock_instances`) | `src/forest/visual/chunk_mesher.gd` | один фасеточный икосаэдр-камень (seed 7701, мшистые грани `ROCK_MOSS`), детерминированные трансформы из `ForestField.rock_clusters_for_chunk` (масштаб от радиуса, yaw от hash) | 20 tris/камень, ≤200 инстансов, один `MultiMeshInstance3D` (1 draw call), бюджет ≤5k tris |
| Подлесок (`UndergrowthMesher` + `batch_transforms`) | `src/forest/visual/undergrowth_mesher.gd` | 7 видов: `grass`, `flower`, `fern`, `bush`, `mushroom`, `reed`, `pebble`; по одному мешу на вид, MultiMesh-батч на вид (≤7 draw calls); внешние кольца `ring > 4` разрежены до ≤3 предметов/чанк и масштаб ×0.85 | tris/вид: grass 4, flower 6, fern 6, bush 9, mushroom 10, reed 4, pebble 8 (все ≤12); бюджет ≤25k tris; 0 текстур |
| Деревья леса (`TreeMeshLibrary` + `ForestBatches`) | `src/forest/visual/tree_mesh_library.gd`, `src/forest/visual/forest_batches.gd` | **9 пород × 3 варианта (`variation_seed % 3`) × LOD0/LOD1 = до 54 батчей деревьев** (9×3×2, было 18); `MultiMesh` по ключу `species:variant:lod` (≤54 батчей, ≤54 tree draw calls); LOD0 — полный меш `SpeciesShapes` для колец ≤4 и stage >1; LOD1 — внешние кольца (`ring > 4`) или молодые/саженцы (`stage <= 1`); трансформ: `x,z` + высота `ForestField`, yaw по `variation_seed`, масштаб `ForestGrowth.visual_scale` × вариация 0.94–1.06; старые координаты не меняются; `species_counts` — 9 ключей (`ForestBatches.empty_species_counts()`) | LOD0: pine 103, spruce 109, oak 136–156, birch 123, maple 116–136, willow 153–173, larch 91, rowan 113–133, cherry 113–133 tris; LOD1: pine 40, spruce 40, larch 40, oak 50, maple 50, willow 50, rowan 50, cherry 50, birch 60 tris (≤60); бюджет деревьев ≤120k tris, ≤54 батчей; общий бюджет `ForestView` ≤70 draw calls, ≤180k tris |

### Животные (3D, этап 005; `src/forest/wildlife/*`)

Оригинальные процедурные low-poly модели 13 видов (по `WildlifeConfig.SPECIES_ORDER`), без текстур (vertex colors, 1 общий материал «LivingForestLowPoly»); author=команда Living Forest, license=оригинал проекта, modifications=—, textures=нет. Модель ориентирована вперёд по `+X`, стоит на `y=0`, состоит из частей `body`/`head`/`legs` (≤3 `MeshInstance3D` на животного); 3 варианта на вид (`absi(variation_seed) % 3`: оттенок ±5%, а у оленя/лося рога есть в вариантах 0 и 2, в варианте 1 — без рогов). Кэш по `(species, variant)`.

| Вид | Source | Варианты | Факт tris (варианты) | Бюджет tris | Размер `size_m`, м |
|---|---|---|---:|---:|---:|
| Заяц `rabbit` | `src/forest/wildlife/animal_shapes.gd` | 3 (цвет ±5%) | 120 | 180 | 0.45 |
| Лиса `fox` | `animal_shapes.gd` | 3 | 158 | 260 | 0.85 |
| Олень `deer` | `animal_shapes.gd` | 3 (рога: v0/v2 — 192, v1 — 144) | 144–192 | 380 | 1.5 |
| Бабочка `butterfly` | `animal_shapes.gd` | 3 | 44 (2 MeshInstance3D, без ног) | 300 | 0.12 |
| Мелкая птица `small_bird` | `animal_shapes.gd` | 3 | 92 | 300 | 0.18 |
| Белка `squirrel` | `animal_shapes.gd` | 3 | 120 | 300 | 0.28 |
| Ёж `hedgehog` | `animal_shapes.gd` | 3 | 124 | 300 | 0.25 |
| Сова `owl` | `animal_shapes.gd` | 3 | 122 | 300 | 0.45 |
| Утка `duck` | `animal_shapes.gd` | 3 | 110 | 300 | 0.45 |
| Кабан `boar` | `animal_shapes.gd` | 3 | 124 | 300 | 1.1 |
| Лось `elk` | `animal_shapes.gd` | 3 (рога: v0/v2 — 192, v1 — 144) | 144–192 | 300 | 1.7 |
| Волк `wolf` | `animal_shapes.gd` | 3 | 132 | 300 | 1.2 |
| Медведь `bear` | `animal_shapes.gd` | 3 | 148 | 300 | 1.6 |

Прочие ассеты/компоненты wildlife (не самостоятельные меши, а код визуализации и анимации; процедурный GDScript, оригинал проекта, textures=нет):
| Файл | `class_name` | Роль |
|---|---|---|
| `src/forest/wildlife/animal_animator.gd` | `AnimalAnimator` | Процедурная анимация частей по состояниям FSM (`idle`, `rest`, `roam`, `seek_food`, `feed`, `seek_water`, `drink`, `flee`, `chase`, `shelter`): дыхание/покачивание, шаг/бег с фазой, привязанной к пройденной дистанции (нет скольжения при нулевой скорости), опускание головы в `feed`/`drink`, сжатие/скрытие в `rest`/`shelter`; неизвестные состояния и `dead`/`hurt` безопасно сводятся к `idle` (анимаций смерти/травм нет) |
| `src/forest/wildlife/animal_visual.gd` | `AnimalVisual` (Node3D) | Узел одного животного: `body`/`head`/`legs` (≤3 `MeshInstance3D`), интерполяция `prev_x/prev_z → x/z`, высота из `ForestField` (+0.35 + size_m·1.1 для `movement == "air"`, ≥`WATER_LEVEL` для утки), поворот по heading, вызов `AnimalAnimator.update`; возвращает `get_mesh_instance_count()`, `get_triangles()`, `get_parts()` |
| `src/forest/wildlife/wildlife_view.gd` | `WildlifeView` (Node3D) | Пул визуалов по видам (пул ≤24 узлов, переиспользование без роста), лимит видимых агентов по профилю (`saver` 10, `balanced` 24, `high` 40 из `WildlifeConfig.PROFILES`), интерполяция alpha/tick, `sync_from_snapshot`/`sync_from_state`/`advance`/`clear_wildlife`; лимиты: ≤3 mesh instances на агента, ≤160 draw calls и ≤20k tris на wildlife (факт для 24 животных: draw calls 72/160, tris 3760/20k), 1 материал, 0 текстур, флаг `within_budget` |
| `src/forest/diorama.gd` (интеграция) | `Diorama` | Единая сцена v0.4.0: всегда `ForestView` из реального `ForestState` (0 деревьев — природный участок-декор, N — реальный лес; showcase/«Демо-участок» удалены), `set_forest_state`/`set_wildlife_snapshot`/`set_wildlife_state`/`clear_wildlife`/`get_wildlife_render_stats`, `advance_wildlife(dt)` (только передний план), `DioramaRoot/ForestView` и `DioramaRoot/Wildlife`; бейдж «Ваш лес · N» по фактическому `tree_count` |

Логика поведения/заселения wildlife (не графика) — `src/core/wildlife_config.gd`, `wildlife_habitat.gd`, `wildlife_state.gd`, `wildlife_pathfinder.gd`, `wildlife_fsm.gd`, `wildlife_simulator.gd`, `src/controllers/wildlife_controller.gd`.

## Требования каталога (продуктовый план; не отменяются фактом реализации)

## Деревья (все сразу, список предложен)
Сосна, ель, дуб, берёза, клён, ива, лиственница, рябина, цветущая вишня. Для каждого: ствол, крона, материал, seed вариаций, стадии росток/саженец/молодое/взрослое, непрерывные параметры роста. Силуэт различим в фиксированной изометрии. На стартовом визуальном срезе минимум сосна, дуб и берёза; расширить до каталога перед полной приёмкой.
**Статус v0.4.0 (этапы 008–009):** все 9 видов реализованы в 3D (`SpeciesShapes` + `LFPalette` + `TreeMeshLibrary` LOD1 + саженцы 9 видов), 3 варианта на вид, доступны сразу в UI; контракт и факт tris — в таблице «Породы деревьев» выше, `docs/STAGE_008_TEST_SPECIES.md`, `docs/STAGE_009_FOREST_SYNC.md`. Showcase-фикстура удалена: пустой старт — природный участок `ForestView` без деревьев; тестовая 1-мин сессия высаживает 1 взрослое дерево выбранного вида (`growth_floor=FULL_AGE_MS`).
## Подлесок
Трава, цветы, ягоды/кустарники, папоротники, мох, грибы, камыши; окружение: камни, коряги, скалы, почва, вода. Берег: ивы и камыши; холмы: хвойные; поляны: цветы; тень: папоротники, грибы, мох.
## Животные (список предложен)
| Вид | Порог-пример | Поведение/анимации |
|---|---:|---|
| Бабочка | 1 | Полёт/посадка у цветов |
| Мелкая птица | 3 | Полёт, посадка, клевание |
| Заяц | 10 | Прыжки, кормление, укрытие, бегство |
| Белка | 15 | Прыжки, лазание, кормление |
| Ёж | 20 | Поиск в подлеске, отдых |
| Лиса | 35 | Ходьба, принюхивание, бег, отдых, преследование |
| Сова | 40 | Полёт, посадка на ветви, отдых |
| Утка | 50 | Плавание, берег, чистка перьев; только с водой |
| Олень | 75 | Ходьба, пастьба, питьё, стадо, бегство |
| Кабан | 100 | Ходьба, рытьё, кормление |
| Лось | 150 | Ходьба, питьё, кормление |
| Волк | 200 | Ходьба, группа, короткое преследование |
| Медведь | 250 | Поиск пищи, отдых, чесание |
Пороги условные, конфигурируемые. Среда обязательна. Суточная активность вне MVP (Environment отложен). Стартовые животные для вертикального среза: заяц, лиса, олень; видоспецифичные анимации, не скольжение. Не добавлять смерть, домашнее содержание, размножение.
## Ресурсный контроль
Тесты на несовпадение масштабов, clipping и контакт с землёй, прозрачности, draw calls, LOD, корректность импорта GLB и лицензий. Тестовые ресурсы не выдавать за финальные.

## Лицензии и происхождение

Оригинальные ассеты проекта (все меши, саженцы, иконки выше) созданы кодом команды Living Forest в этом репозитории и не требуют внешней атрибуции; сторонние модели, текстуры, спрайты, HDRI, шрифты и звуки в APK/проекте **отсутствуют**. Референсы в `references/` — только визуальные ориентиры, в APK не входят.

Компоненты, используемые при сборке/поставке (не путать с ассетами):

| Компонент | Версия (факт) | Лицензия / условия | Где |
|---|---|---|---|
| Godot Engine | 4.4.1-stable | MIT (`LICENSE.txt`, `COPYRIGHT.txt`; встроенный default font — часть дистрибутива Godot, атрибуция в `COPYRIGHT.txt`) | движок в APK и редактор/export templates в `.tools/` |
| Godot Android library / плагин-хост (`org.godotengine:godot`) | 4.4.1.stable | MIT (движок) | Android-сборка/APK |
| Eclipse Temurin JDK | 17.0.21.1+2 | GPLv2+CE | только сборка (`.tools/jdk`), не входит в APK |
| Android SDK (cmdline-tools, platform-tools 37.0.3, build-tools 34.0.0, platform android-34) | Android CLI 1.1.17205650 и др. | Android Software Development Kit License Agreement | только сборка/отладка (`.tools/android-sdk`) |
| Android Emulator 37.3.10 и system image `android-34;default;x86_64` | 37.3.10 / 4.0.0 | Android SDK Preview License Agreement (emulator) / Android SDK License | только тестирование (`.tools/`), не входит в APK |
| Android NDK / CMake | NDK 23.2.8568313 / CMake 3.10.2.4988404 | NDK — Apache-2.0/Android SDK Terms; CMake — BSD-3-Clause | только сборка (`.tools/`), глобально не устанавливались |
| Gradle | 8.2 | Apache-2.0 | только сборка, кэш в `.tools/gradle` |
| Android Gradle Plugin | 8.2.0 | Apache-2.0 | только сборка |
| Kotlin / kotlin-stdlib | 1.9.20 | Apache-2.0 | плагин/сборка (stdlib может входить в APK как зависимость плагина) |
| AndroidX-библиотеки (в составе Godot Android library/плагина) | по зависимостям Godot 4.4.1 | Apache-2.0 | Android-сборка/APK |
| Плагин `LivingForestAndroid` (`src/android/plugin/**`) | этап 002 | оригинал проекта (Kotlin-код команды; без сторонних библиотек кроме Godot Android library/AndroidX) | APK |
| Gradle-кэш/лицензии инструментов | — | тексты в `.tools/licenses/`, `.tools/jdk/legal/`, `.tools/android-sdk/licenses/`, Godot `LICENSE.txt`/`COPYRIGHT.txt` | вне APK; для поставки собрать сводку notices (без секретов/ключей) |

Проверка: перед финальной поставкой сверить состав APK (нет `references/`, нет сторонних моделей/текстур/шрифтов/звуков, нет `INTERNET`/лишних разрешений), приложить список лицензий/атрибуций и `apksigner verify` (требования этапа 007, `docs/STAGE_007_ANALYSIS.md`).
