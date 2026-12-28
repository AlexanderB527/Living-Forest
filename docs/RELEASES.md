# Релизы и версионирование APK

Репозиторий: `https://github.com/AlexanderB527/Living-Forest` (ветка по умолчанию `main`).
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
  5. пометка, что APK **debug** (debug-подпись), и что разрешения — только `POST_NOTIFICATIONS` + `SCHEDULE_EXACT_ALARM`, без `INTERNET`/storage.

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

# Headless-приёмка (включает O01-apk: проверка манифеста APK без INTERNET/storage)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1
```

Ожидаемо: `apksigner verify` — `Verifies` (APK Signature Scheme v2); `aapt2 dump permissions` — только `POST_NOTIFICATIONS` и `SCHEDULE_EXACT_ALARM` (нет `INTERNET`, `ACCESS_NETWORK_STATE`, storage); `package: name='com.livingforest.app' versionCode='N' versionName='X.Y.Z'`; `sdkVersion:'24'`, `targetSdkVersion:'34'`. Headless-приёмка на релизной сборке — без FAIL (часть Android/device-пунктов остаётся BLOCKED без реального устройства).

Дополнительно перед публикацией сверяются: `git status` (нет секретов/ключей/APK/`build/`), `.gitignore` исключает артефакты, `CHANGELOG.md` и `docs/DECISIONS.md` обновлены, APK скачан из Release и его размер/SHA-256 совпадают с заявленными.

## Публикация (GitHub Release)

1. Создать/переключить ветку `main`, обновить `export_presets.cfg`, `CHANGELOG.md`, документацию; коммит.
2. Создать аннотированный тег `vX.Y.Z` на этом коммите и запушить ветку и тег в `origin` (`https://github.com/AlexanderB527/Living-Forest.git`). Токены/секреты не прописываются в remote URL и файлы — используются существующие учётные данные Git.
3. Через GitHub API (`POST /repos/AlexanderB527/Living-Forest/releases`, затем загрузка ассета по `upload_url` с `Content-Type: application/vnd.android.package-archive`) создать Release с телом по требованиям выше и приложить APK.
4. Проверить `GET /repos/AlexanderB527/Living-Forest/releases/tags/vX.Y.Z` и `GET .../releases/{id}/assets`: тег, имя ассета, размер и SHA-256 совпадают.
5. Внести фактические URL релиза/ассета в `CHANGELOG.md`/`docs/RELEASES.md` (или в отчёт релиза).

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
