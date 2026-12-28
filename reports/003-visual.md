# Отчёт по этапу 003 — Visual baseline

Дата: 2026-12-28
Статус этапа: **baseline реализован и принят с зафиксированным ограничением V01 п.6**: V02 PASS (эмулятор/720×1280, OpenGL override), V01 PASS по пп.1–5,7–8 и PARTIAL по п.6 (эффективная область под диораму на главной 55.6% высоты 720×1280, но реальная проекция квадратной 8×8-плиты в истинной изометрии занимает 666.7×508.2 px = 39.7% высоты; увеличена до 92.6% ширины; дальнейшее увеличение высоты требует кропа/оверскана или иной геометрии — принято как техническое ограничение, без кропа). Реальное устройство/Vulkan — не проверялось.

## Что реализовано

- Процедурная low-poly диорама 8×8 (без внешних моделей/текстур/шрифтов/HDRI):
  - `src/forest/visual/low_poly_builder.gd` (`LFLowPoly`) — flat-shaded треугольники/грани с плоскими нормалями и vertex colors, конусные ярусы, фасеточные блобы, стволы, полосы коры.
  - `src/forest/visual/lf_palette.gd` (`LFPalette`) — палитра травы/почвы/пород/камней/UI.
  - `src/forest/visual/species_shapes.gd` (`SpeciesShapes`) — детерминированные по `variation_seed` сосна/дуб/берёза (3 варианта на породу) + саженцы; плоские грани.
  - `src/forest/visual/diorama_builder.gd` (`DioramaBuilder`) — плита 8×8×1.2 с дёрном и слоями почвы, фасеточный рельеф, камни, пучки травы, showcase-фикстура и `sync_from_state` для сохранённых деревьев.
  - `src/forest/visual/diorama_camera.gd` (`DioramaCamera`) — orthographic iso-камера (yaw 45°, pitch −35.264°) с `fit_to_aabb`/`fit_to_bounds` и эффективным прямоугольником под UI.
  - `src/forest/diorama.gd` + `diorama.tscn` (`Diorama`) — Environment `#10231B`, ambient `#9FB7A0` 0.38, FILMIC, тёплый Sun `#FFD9A0` 1.45 с ORTHOGONAL shadow, Fill `#8FB4C8` 0.25; переключение showcase/earned; сохранены узлы `Diorama/Camera`, `DioramaRoot` для smoke.
- UI-интеграция: `home_screen.gd` — компактная панель, крупная диорама, бейдж «Демо-участок» / «Ваш лес · N»; `stub_screen.gd` — «Мой лес» как прозрачный оверлей над 3D без элементов управления камерой; `app.gd` — синхронизация Diorama с FocusController (`set_forest_state`, framing при смене экрана/размера, badge), null-guard для тестов без Diorama.
- Бюджеты (факт): showcase 1097 tris ≤ 8000; ≤ 2 mesh instances, 1 материал без текстур, 1 shadow light, atlas 2048; плита 90 tris (≤120); сосна 103, дуб 156, берёза 123 (≤260); саженцы 33–49; камень 20 (≤24); трава 12 (≤12); 3 варианта на породу, детерминизм вершин.
- Тесты: `tests/dev_ui/test_diorama.gd` (84 PASS), `tests/dev_ui/test_ui_flow.gd` (101 PASS), `tests/smoke_test.gd` (`SMOKE PASS`), общий acceptance 37 PASS / 0 FAIL / 2 BLOCKED (Android-only headless).

## Скриншоты (V01/V02)

- Локальные 720×1280 (Godot SubViewport, gl_compatibility): `build/screenshots/local_ref/stage003_main.png`, `stage003_forest.png`, `stage003_forest_earned.png`, `stage003_focus.png`, `stage003_complete.png`, `stage003_main_earned.png`.
- Эмулятор (AVD `living_forest_api34`, 1080×2340, APK 165 262 237 байт, SHA-256 `98C56945E1DB31E6264DB901F0C0C4E5D9D34365CC0DE4D9B6E7C53978CB8C72`; runtime-флаги `gl_compatibility`/`opengl3` из-за T10): `build/screenshots/stage003_emulator_main.png`, `stage003_emulator_forest.png`.
- Визуальная проверка лида/команды по чек-листу `docs/STAGE_003_ANALYSIS.md`:
  - V01: объёмная плита с видимым срезом почвы/дёрна (3 слоя), плоскогранная геометрия без гладких сфер/текстур, все три породы различимы (сосна — узкая ярусная, дуб — широкий округлый, берёза — светлый ствол с тёмными штрихами), тёплый янтарный ключевой свет + мягкие тени + ambient, ortho-ракурс с auto-fit, композиция главного экрана с CTA «Начать фокус» и нижней навигацией, «Мой лес» без оверлея/управления камерой; запрещённых элементов (звук/погода/день-ночь/замки/пауза/кнопки камеры) нет. **PASS** (с оговоркой: оценка по local/эмулятор, не реальное устройство).
  - V02: портрет, заголовок ниже safe-top, CTA/навигация выше safe-bottom; кириллица читается; тач-цели крупные (≥96 px в проектных px); контраст палитры соблюдён (крупный текст/кнопки); доступные подписи у кнопок; обрезаний нет. **PASS на эмуляторе**; реальное устройство — **PARTIAL/BLOCKED** (не подключено).
- Расхождения/упрощения: палитра травы ярче/светлее референса (лайм-зелёный), showcase-фикстура отделена бейджем «Демо-участок» от заработанного леса; терраин 003 — фиксированная 3×3 фасеточная плита (не ForestField/чанки этапа 004); животные/вода появятся на этапах 004–005.

## Решения и ограничения

- Никаких внешних ассетов: все модели/саженцы/иконки процедурные в GDScript; лицензия — оригинал проекта (см. `docs/ASSET_CATALOG.md`).
- Эмулятор использует OpenGL override только для отображения (T10); APK/проект остаются `mobile`/Vulkan.
- Реальное устройство и Vulkan-кадр не проверялись; при подключении телефона требуется повторить V02/скриншоты.
- Следующие шаги: визуальная интеграция 004–005 (ForestView/ChunkMesher/wildlife visuals) и UI 006–007 (статистика/настройки/backup/SAF) реализованы в соответствующих этапах; см. `reports/007-stabilization.md`.

## Финальные правки V01/V02 (2026-12-28, после замечаний tester)

- `focus_screen.gd`: таймер 132→120 px; Notice 22→24 px; подписи графика активности 20→24 px.
- `ui_style.gd`: `PANEL_BORDER #4f8a64`, `CARD_BORDER #528f6a` — контраст границ secondary-кнопок/панелей 3.35–4.69:1 (было 1.7–2.0:1).
- `home_screen.gd`: компактная панель (~470 px, padding 10, separation 4, карточки пород 146×96), effective rect камеры 720×~712 = 55.6% высоты 720×1280 (было 49%); `stub_screen.gd`/`app.gd`: «Мой лес» на весь viewport, заголовок/кнопка поверх 3D; эффективная область 83.4% высоты 720×1280 (86.4% на 720×1560), камера фитит по ширине без боковых полей.
- Итоговые скриншоты 720×1280 — `build/screenshots/local_ref/` (`stage003_*`, `stage006_*`), эмуляторный скриншот статистики — `build/screenshots/stage006_emulator_statistics.png`; этапная сборка 007 — APK 167 684 704 Б, SHA-256 `0A9D4CC121A87A65C014C72BD9D1B6B919C3BEA9E9B4A35F6911595FD21A9928` (историческая; заменена финальной сборкой v0.1.0).
- Проверки после правок: smoke PASS, `test_diorama` 84 PASS, `test_ui_flow` 104 PASS, `test_stats_settings` 165 PASS, acceptance 45 PASS / 0 FAIL / 3 BLOCKED.

## Финальная визуальная доработка v0.1.0 (2026-12-29)

- 2D-спрайты `SaplingGrowth` (`src/presentation/sapling_growth.gd`) в UI заменены реальным 3D-превью `src/presentation/tree_preview_3d.gd` (`SubViewportContainer` + `SubViewport` с прозрачным фоном + ортографическая `Camera3D` + меши `SpeciesShapes`, тот же материал `LivingForestLowPoly`): карточки пород на главной (`home_screen.gd`), рост/увядание на экране фокуса (`focus_screen.gd`) и дерево на экране завершения (`complete_screen.gd`). `sapling_growth.gd` больше не используется в UI, остаётся только для dev-probe (`tests/dev_ui/probe_draw.gd`)/истории.
- В showcase-диораму добавлен статичный 3D-пруд (`src/forest/visual/diorama_builder.gd`: `add_pond`, центр `(2.15, 2.35)` в масштабе плиты, радиус `0.95` в масштабе плиты, 8-гранный фан воды 16 tris по рельефу; палитра воды `LFPalette.WATER_DARK/WATER_MID/WATER_LIGHT` в `lf_palette.gd`); без анимации, волн и водопадов — визуальное разнообразие showcase, не меняющее earned-лес и награды.
- Финальный APK релиза v0.1.0: `build/living-forest-debug.apk` / ассет `living-forest-debug-0.1.0.apk` — **168 737 591 байт**, SHA-256 `A9D955D5B041E74ABAF602AAE6C1F0AB7CF8723E0E5825B26C5909438262B031`, debug-подпись v2, package `com.livingforest.app` 0.1.0 (versionCode 1), только `POST_NOTIFICATIONS` + `SCHEDULE_EXACT_ALARM` (без INTERNET/storage); `mobile`/Vulkan. Эмуляторные скриншоты `stage003_emulator_*` относятся к более ранней сборке и для v0.1.0 не переснимались; реальное устройство/Vulkan не проверялись. См. `docs/RELEASES.md`.
