# Релизы и версионирование APK

Репозиторий: `https://github.com/AlexanderB527/Living-Forest` (ветка по умолчанию `main`, **public** — необходимо для автообновления без встроенного токена).
Правила ниже обязательны для каждого релиза APK.

## Схема версий

- Формат — SemVer: `vMAJOR.MINOR.PATCH` (тег и название релиза без пробелов: `v0.1.0`).
- `MAJOR` — несовместимые изменения продукта/формата сохранения; `MINOR` — новые возможности этапа; `PATCH` — исправления без изменения формата.
- Версия APK задаётся в `export_presets.cfg` (`[preset.0.options]`):
  - `version/name="X.Y.Z"` — `versionName` (без префикса `v`, совпадает с тегом без `v`);
  - `version/code=N` — `versionCode`, целое число, строго увеличивается на **каждый** релиз (в том числе патч) и никогда не уменьшается.
- Формат резервной копии (`living-forest-backup`, `schemaVersion=1`) и схема состояния (`state.json`) версионируются отдельно; изменение `versionName`/`versionCode` не меняет их автоматически.

## Что входит в релиз

- Git-тег `vX.Y.Z` на коммите ветки `main`, который содержит исходники, документацию и `CHANGELOG.md` с секцией `[X.Y.Z]`.
- GitHub Release с тем же тегом; имя — `Living Forest vX.Y.Z — <краткое содержание>`.
- APK прикрепляется **ассетом** Release (не коммитится в Git; `build/` в `.gitignore`):
  - имя файла: `living-forest-debug-X.Y.Z.apk` (исходный артефакт сборки: `build/living-forest-debug.apk`);
  - `Content-Type`: `application/vnd.android.package-archive`.
- В описании релиза обязательны:
  1. **Список доработок** по этапам/пунктам (что вошло в релиз);
  2. **Ограничения и известные проблемы** (что не проверено/не входит);
  3. размер APK в байтах и SHA-256;
  4. `versionName`/`versionCode`, package, `minSdk`/`targetSdk`;
  5. пометка, что APK **debug** (debug-подпись), и разрешения: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET` (только проверка/загрузка обновлений с GitHub), `REQUEST_INSTALL_PACKAGES` (установка обновления системным установщиком); без storage/`ACCESS_NETWORK_STATE`.

## Сборка

Требуется локальный тулчейн из `.tools/` (не входит в Git; см. `docs/ANDROID_EXPORT.md`). Глобальные настройки не меняются.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -CheckOnly
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1
```

Скрипт запускает headless smoke test, затем Gradle-экспорт `Android Debug`; артефакт — `build/living-forest-debug.apk`. Тяжёлые каталоги `android/build/{libs,build,assets,.gradle}` и `src/android/plugin/{build,.gradle}` в Git не входят (см. `.gitignore`); `libs/` восстанавливается из `android_source.zip` по инструкции `src/android/plugin/README.md`. Debug keystore создаётся Godot локально в `.tools/` и в репозиторий не попадает.

## Проверка APK перед релизом

```powershell
# Размер и SHA-256
(Get-Item build\living-forest-debug.apk).Length
(Get-FileHash build\living-forest-debug.apk -Algorithm SHA256).Hash

# Подпись (v2, 1 debug signer) и манифест
& .\.tools\android-sdk\build-tools\34.0.0\apksigner.bat verify --print-certs build\living-forest-debug.apk
& .\.tools\android-sdk\build-tools\34.0.0\aapt2.exe dump permissions build\living-forest-debug.apk
& .\.tools\android-sdk\build-tools\34.0.0\aapt2.exe dump badging build\living-forest-debug.apk | Select-String "package:|sdkVersion|targetSdkVersion"

# Headless-приёмка (включает O01-apk: сеть/установка только для автообновления, без storage)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1
```

Ожидаемо: `apksigner verify` — `Verifies` (APK Signature Scheme v2); `aapt2 dump permissions` — `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET`, `REQUEST_INSTALL_PACKAGES` (нет `ACCESS_NETWORK_STATE`, storage); `package: name='com.livingforest.app' versionCode='N' versionName='X.Y.Z'`; `sdkVersion:'24'`, `targetSdkVersion:'34'`. Headless-приёмка на релизной сборке — без FAIL (часть Android/device-пунктов остаётся BLOCKED без реального устройства).

## Автообновление в приложении

- `src/controllers/update_controller.gd` при запуске запрашивает `https://api.github.com/repos/AlexanderB527/Living-Forest/releases/latest`, сравнивает SemVer тега `vX.Y.Z` с `APP_VERSION`, выбирает APK-ассет (`living-forest-debug-*.apk`) и показывает баннер «Обновить» на главной + секцию «Обновления» в настройках.
- По нажатию скачивает APK в `user://updates/`, проверяет размер и SHA-256 из `digest` релиза, затем открывает системный установщик Android через Kotlin plugin v2 (`installUpdate`: `FileProvider` Godot `${applicationId}.fileprovider`, `ACTION_VIEW`, `FLAG_GRANT_READ_URI_PERMISSION`). Android обновляет приложение поверх с сохранением данных, если package и ключ подписи те же; при первом обновлении может потребоваться разрешить «Установка неизвестных приложений» для Living Forest (`ACTION_MANAGE_UNKNOWN_APP_SOURCES`).
- Обязательное условие: репозиторий и релизы **public**; тег нового релиза должен быть строго новее установленной версии; `version/code` увеличивается. Приватный репозиторий сделает проверку обновлений недоступной (ошибка HTTP).

Дополнительно перед публикацией сверяются: `git status` (нет секретов/ключей/APK/`build/`), `.gitignore` исключает артефакты, `CHANGELOG.md` и `docs/DECISIONS.md` обновлены, APK скачан из Release и его размер/SHA-256 совпадают с заявленными.

## Публикация (GitHub Release)

1. Создать/переключить ветку `main`, обновить `export_presets.cfg`, `CHANGELOG.md`, документацию; коммит.
2. Создать аннотированный тег `vX.Y.Z` на этом коммите и запушить ветку и тег в `origin` (`https://github.com/AlexanderB527/Living-Forest.git`). Токены/секреты не прописываются в remote URL и файлы — используются существующие учётные данные Git.
3. Через GitHub API (`POST /repos/AlexanderB527/Living-Forest/releases`, затем загрузка ассета по `upload_url` с `Content-Type: application/vnd.android.package-archive`) создать Release с телом по требованиям выше и приложить APK.
4. Проверить `GET /repos/AlexanderB527/Living-Forest/releases/tags/vX.Y.Z` и `GET .../releases/{id}/assets`: тег, имя ассета, размер и SHA-256 совпадают.
5. Внести фактические URL релиза/ассета в `CHANGELOG.md`/`docs/RELEASES.md` (или в отчёт релиза).

## Релиз v0.4.0 (2026-12-29) — ForestSync: единый реальный лес и тестовое взрослое дерево

- Тег: `v0.4.0`, ветка `main`, репозиторий public.
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.4.0` (имя: `Living Forest v0.4.0 — ForestSync`).
- Ассет: `living-forest-debug-0.4.0.apk`.
- Размер: **181 914 025 байт**.
- SHA-256: `786D88A6FF170DBCA98702C77556D135D9177CAEC5CE3A186AB25CB63595C86B`.
- Package: `com.livingforest.app`, `versionName=0.4.0`, `versionCode=7`, `minSdk=24`, `targetSdk=34`, `arm64-v8a` + `x86_64`; debug-подпись v2 (тот же сертификат `7ec1c73f…`), `mobile`/Vulkan; разрешения без изменений: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET` (только проверка/загрузка обновлений с GitHub), `REQUEST_INSTALL_PACKAGES`; без storage/`ACCESS_NETWORK_STATE`.
- Содержимое: единый реальный лес из `ForestState` на главной и в «Мой лес» (showcase/«Демо-участок» удалены; бейдж «Ваш лес · N» по фактическому `tree_count`; пустой старт — природный участок с плитой ring1 200 tris, землёй LOD0 16×16=512 tris/чанк, детерминированным прудом ring1 3 водные клетки, камнями и подлеском, ≈2856 tris / 10 draw calls); тестовая 1-мин сессия (`is_test=true`) высаживает 1 дерево выбранного вида (все 9) сразу взрослым (`growth_floor=FULL_AGE_MS`, remainder R01 не меняется), обычные сессии R01/R02 без изменений (25 мин → саженец, `SPROUT_BASE_SCALE=0.50`); синхронизация после завершения/отмены/импорта/restart, рост по времени и `touch_growth`, auto-fit; 1000 смешанных 9 видов — 50 батчей, 61–63 draw calls, 100386–108840 tris (деревья 70487–70961), `within_budget`.
- Проверки: unit 166221 PASS (exit 0), smoke PASS, `test_diorama` 629, `test_ui_flow` 288, `test_stats_settings` 182, `test_update_layout` 46, acceptance 72 PASS / 0 FAIL / 3 BLOCKED (`F07-android`, `F10-android`, `D01-device`); `build-android.ps1 -CheckOnly` OK. Реальное Android-устройство/эмулятор не проверялись (`adb devices` пусто, только локальные Vulkan-скриншоты 720×1280 в `build/screens_stage009/`); Android-зависимые тесты BLOCKED.
- Совместимость: `generator_version=2`, старые координаты сохранённых деревьев не пересчитываются (старое дерево в углу пруда может оказаться у воды); `is_test` — необязательное поле, старые сохранения/бэкапы без него валидны; новый бэкап с `is_test` не читается APK v0.3.0 — откат версии не поддерживается. Автообновление v0.3.0 обнаружит `v0.4.0` (`versionCode 7 > 6`) через `/releases/latest`.

## Релиз v0.3.0 (2026-12-29) — тестовая 1 мин на главной и все 9 пород деревьев

- Тег: `v0.3.0`, ветка `main`, репозиторий public.
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.3.0`.
- Ассет: `living-forest-debug-0.3.0.apk`.
- Размер: **173 288 118 байт**.
- SHA-256: `84DB86A72F3B6C5CC1D1D3048C3AAB77590BC1828E0FCA0D5B060D3B7AD6A3D9`.
- Package: `com.livingforest.app`, `versionName=0.3.0`, `versionCode=6`, `minSdk=24`, `targetSdk=34`, `arm64-v8a` + `x86_64`; debug-подпись v2 (тот же сертификат `7ec1c73f…`), `mobile`/Vulkan; разрешения без изменений: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET` (только проверка/загрузка обновлений с GitHub), `REQUEST_INSTALL_PACKAGES`; без storage/`ACCESS_NETWORK_STATE`.
- Содержимое: тестовая длительность 60 000 мс на главной — чип `Duration1Test` «1 мин · тест» (не персистится, обычные пресеты 15/25/50/90 и R01@1 без изменений; 1 мин → 0 растений, remainder +60 000) + кнопка `StartTestFocusButton` в настройках; все 9 пород (`pine, spruce, oak, birch, maple, willow, larch, rowan, cherry`) в ядре/валидации/бэкапах/размещении/росте, 6 новых процедурных low-poly 3D-моделей (3 варианта, LOD0 ≤260 / LOD1 ≤60 tris, палитры `LFPalette`, саженцы), `TreeMeshLibrary`/`ForestBatches` до 54 батчей, `ForestView.MAX_DRAW_CALLS=70`, showcase без изменений (7 деревьев 3/2/2); 9 карточек пород на главной и 9 опций 3×3 в настройках, выбор сохраняется в `selected_species`.
- Проверки: unit 165611 PASS (exit 0), smoke PASS, `test_ui_flow` 187, `test_diorama` 457, `test_stats_settings` 175, `test_update_layout` 46, acceptance 61 PASS / 0 FAIL / 3 BLOCKED (`F07-android`, `F10-android`, `D01-device`); `build-android.ps1 -CheckOnly` OK. Реальное устройство/эмулятор не проверялись (`adb devices` пусто).
- Обновление и совместимость: `versionCode 6 > 5`, SemVer `0.3.0` — автообновление v0.2.x обнаружит релиз через `/releases/latest` (public) и установит APK поверх с сохранением данных. Формат `state.json`/`living-forest-backup` не менялся; старые сохранения/бэкапы 3 видов валидны; APK v0.2.x не примет новые виды (строгая валидация) — откат версии после появления новых видов не поддерживается.

## Релиз v0.2.3 (2026-12-29) — исправление настроек/обновления

- Тег: `v0.2.3`, ветка `main`, репозиторий public.
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.2.3`.
- Ассет: `living-forest-debug-0.2.3.apk`.
- Размер: **171 394 714 байт**.
- SHA-256: `F58B88B954432C5C3536C3D04CF544C41078D6F56549C3EA6AB480A1D028ED3A`.
- Package: `com.livingforest.app`, `versionName=0.2.3`, `versionCode=5`, `minSdk=24`, `targetSdk=34`, debug v2, тот же сертификат `7ec1c73f…`, разрешения без изменений.
- Исправления: секция «Обновления» в настройках — кнопки вертикально, короткие подписи, контент не расширяет фрейм; кнопка «Обновить · vX.Y.Z» на главной открывает настройки, прокручивает к секции «Обновления» и сразу запускает загрузку APK.

## Релиз v0.2.2 (2026-12-29) — тестовый режим 1 мин

- Тег: `v0.2.2`, ветка `main`, репозиторий public.
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.2.2`.
- Ассет: `living-forest-debug-0.2.2.apk`.
- Размер: **169 995 519 байт**.
- SHA-256: `1E54FB41FECD2450453151F0F472685541D1BB7A447F4481F72AD0EE4D3575EE`.
- Package: `com.livingforest.app`, `versionName=0.2.2`, `versionCode=4`, `minSdk=24`, `targetSdk=34`, debug-подпись v2 (тот же сертификат `7ec1c73f…`), разрешения без изменений (`POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET`, `REQUEST_INSTALL_PACKAGES`).
- Содержимое: в настройках секция «Тестовый режим» → кнопка «Начать тестовый фокус · 1 мин» (`StartTestFocusButton`): фокус 60 секунд, саженец за минуту вырастает до 100%; награда/остаток/история по обычным правилам R01 (1 мин → 0 растений, remainder 60 000 мс); кнопка недоступна во время активного фокуса. Плюс все изменения v0.2.1/v0.2.0.

## Релиз v0.2.1 (2026-12-29) — экран концентрации

- Тег: `v0.2.1`, ветка `main`, репозиторий public.
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.2.1`.
- Ассет: `living-forest-debug-0.2.1.apk`.
- Размер: **169 994 535 байт**.
- SHA-256: `A638F8B43354046DD2A888E12247A35A4805BD51EE276B9C5C83FAB36B472A02`.
- Package: `com.livingforest.app`, `versionName=0.2.1`, `versionCode=3`, `minSdk=24`, `targetSdk=34`, `arm64-v8a` + `x86_64`; debug-подпись v2, тот же сертификат `7ec1c73f…`; разрешения без изменений: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET`, `REQUEST_INSTALL_PACKAGES`.
- Содержимое: экран концентрации по утверждённому макету — крупный 3D-саженец на объёмной мини-диораме (плита с дёрном/почвой, `TreePreview3D.show_base=true`), подпись «Рост: N%», крупный таймер `MM:SS` с тонкой полосой прогресса внизу, кнопка «Отменить фокус»; текст про уведомления (разрешения/задержка/недоступность) полностью убран с экрана. Ошибки отмены выводятся отдельной строкой `FocusError`. Остальное как в v0.2.0 (автообновление, этапы 001–007, 3D-превью, пруд).
- Обновление с v0.2.0: приложение само увидит `v0.2.1` (versionCode 3 > 2) и предложит скачать/установить поверх с сохранением данных.

## Релиз v0.2.0 (2026-12-29) — автообновление APK

- Тег: `v0.2.0`, ветка `main`, репозиторий **public** (нужно для автообновления без токена).
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.2.0`.
- Ассет: `living-forest-debug-0.2.0.apk`.
- Размер: **168 803 357 байт**.
- SHA-256: `062DA0BC3F1582AD7FDC4B93DDF8A3A2118E48307654F67D28D9EBC1C58536B9`.
- Package: `com.livingforest.app`, `versionName=0.2.0`, `versionCode=2`, `minSdk=24`, `targetSdk=34`, `arm64-v8a` + `x86_64`; debug-подпись v2 с тем же сертификатом, что у v0.1.0 (`7ec1c73f…`), поэтому установка поверх v0.1.0 сохраняет данные.
- Разрешения: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `INTERNET` (только проверка/загрузка обновлений с GitHub), `REQUEST_INSTALL_PACKAGES` (системный установщик обновления); без storage/`ACCESS_NETWORK_STATE`.
- Содержимое: автообновление (`UpdateController` + AndroidBridge + Kotlin plugin v2 `installUpdate`/`canRequestPackageInstalls`/`openInstallPermissionSettings`; секция «Обновления» в настройках; баннер «Обновить» на главной; проверка SemVer, скачивание в `user://updates/`, проверка размера/SHA-256 из `digest` релиза; in-place установка без удаления приложения); включает все доработки v0.1.0 (3D-превью, пруд, этапы 001–007).
- Ограничения/не проверено: реальное Android-устройство и полный цикл установки обновления через системный установщик не проверялись (эмулятор/устройство отсутствуют); для первого перехода с v0.1.0 на v0.2.0 нужно один раз установить APK v0.2.0 вручную (в v0.1.0 ещё нет модуля обновления); затем новые релизы `vX.Y.Z` с `versionCode` больше текущего обнаруживаются автоматически. При установке через системный установщик Android может запросить разрешение «Установка неизвестных приложений» для Living Forest.

## Релиз v0.1.0 (2026-12-29)

- Тег: `v0.1.0`, ветка `main`.
- Репозиторий: `https://github.com/AlexanderB527/Living-Forest` (при создании — `private`; видимость можно переключить на `public` позже).
- Release: `https://github.com/AlexanderB527/Living-Forest/releases/tag/v0.1.0`.
- Ассет: `living-forest-debug-0.1.0.apk` (вложение Release; исходный путь `build/living-forest-debug.apk`).
- Размер: **168 737 591 байт**.
- SHA-256: `A9D955D5B041E74ABAF602AAE6C1F0AB7CF8723E0E5825B26C5909438262B031`.
- Package: `com.livingforest.app`, `versionName=0.1.0`, `versionCode=1`, `minSdk=24`, `targetSdk=34`, архитектуры `arm64-v8a` + `x86_64`.
- Подпись: debug (APK Signature Scheme v2, 1 signer). Разрешения: только `POST_NOTIFICATIONS` и `SCHEDULE_EXACT_ALARM`; `INTERNET`/storage отсутствуют (`export_presets.cfg`: `permissions/internet=false`). Рендерер: `mobile`/Vulkan.
- Содержимое: этапы 001–007 (Focus Engine, визуальный baseline, лес/растительность, животные, статистика/настройки, backup/SAF), плюс финальная доработка: 3D-превью деревьев `tree_preview_3d.gd` в карточках/фокусе/завершении вместо 2D `sapling_growth.gd` и статичный 3D-пруд в showcase (`DioramaBuilder.add_pond`).
- Ограничения: реальное Android-устройство и `mobile`/Vulkan не проверялись; F07 delivery/Doze — PARTIAL; SAF picker на устройстве не проверялся; D01-device/O01-offline-device — BLOCKED/PARTIAL; P01/P02 — BLOCKED; A02 — PARTIAL; V01 п.6 — принятое ограничение; APK debug (не release-подпись).
