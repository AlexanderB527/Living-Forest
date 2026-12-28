# Сборка и экспорт Android

## Зафиксированные параметры проекта (этап 001)

| Параметр | Значение |
|---|---|
| Движок | Godot 4.x, минимум 4.4 (`config/features=("4.4", "Mobile")`), GDScript |
| Рендерер | `mobile`, постоянное освещение-заглушка |
| Ориентация | портрет, viewport 720×1280, stretch `canvas_items` / `expand` |
| Пакет | `com.livingforest.app`, версия `0.2.0` (versionCode 2; обновление поверх 0.1.0 без удаления) |
| Архитектуры | `arm64-v8a`, `x86_64` (эмулятор) |
| Экспорт | preset `Android Debug`, `gradle_build/use_gradle_build=true` (Gradle + Android plugin v2 `LivingForestAndroid`) |
| Разрешения | `POST_NOTIFICATIONS` (runtime), `SCHEDULE_EXACT_ALARM` (special access, без `USE_EXACT_ALARM`), `INTERNET` (только проверка/загрузка обновлений с GitHub), `REQUEST_INSTALL_PACKAGES` (системный установщик обновления); storage/ACCESS_NETWORK_STATE/wake lock отключены |
| Подпись | debug keystore; ключи и пароли не хранятся в репозитории |

Локальный тулчейн подтверждён 2026-12-28: CheckOnly, headless smoke test и экспорт debug APK выполнены (см. `reports/001-foundation.md`).

## Локальный тулчейн в `.tools/` (игнорируется Git)

| Компонент | Версия | Путь |
|---|---|---|
| Godot | 4.4.1-stable (`4.4.1.stable.official.49a5bc7b6`) | `.tools/godot/Godot_v4.4.1-stable_win64_console.exe` |
| Export templates | 4.4.1.stable | `.tools/appdata/Godot/export_templates/4.4.1.stable/` (`android_debug.apk`, `version.txt`; полный `.tpz` — в `.tools/downloads/`) |
| JDK | Eclipse Temurin 17.0.21.1+2 | `.tools/jdk` (`bin/java.exe`) |
| Android cmdline-tools / CLI | cmdline-tools 24.0, Android CLI 1.1.17205650 | `.tools/android-sdk/cmdline-tools/latest`, служебные данные CLI — `.tools/android-user-home` |
| platform-tools / adb | 37.0.3 (adb 1.0.41) | `.tools/android-sdk/platform-tools` |
| build-tools | 34.0.0 | `.tools/android-sdk/build-tools/34.0.0` |
| Android platform | android-34 | `.tools/android-sdk/platforms/android-34` |
| Emulator | 37.3.10 | `.tools/android-sdk/emulator/emulator.exe` |
| System image | android-34 default x86_64 (4.0.0) | `.tools/android-sdk/system-images/android-34/default/x86_64` |
| AVD | `living_forest_api34` | `.tools/avd/living_forest_api34.avd` (`ANDROID_AVD_HOME`) |
| Debug keystore | создан Godot локально | `.tools/appdata/Godot/keystores/debug.keystore` |
| Лицензии | Godot MIT/COPYRIGHT; Android SDK Terms; Android SDK Preview License (emulator); JDK GPLv2+CE | `.tools/licenses/`, `.tools/jdk/legal/`, `.tools/android-sdk/licenses/android-sdk-license` |

Официальные артефакты и контрольные суммы сверены перед распаковкой: Godot (SHA-512 из `SHA512-SUMS.txt` релиза), Temurin (SHA-256 из официального Adoptium API), Android cmdline-tools (SHA-1 из `repository2-3.xml` на `dl.google.com`). Emulator и system image установлены Android CLI из официального репозитория Google. Условия Android SDK License Agreement и Android SDK Preview License Agreement (для emulator) приняты с согласия пользователя; `android-sdk-license` сохранён в `.tools/android-sdk/licenses/` (новый Android CLI показывает Terms при первом запуске и не создаёт отдельный файл preview-лицензии).

## Требования

- Редакторская сборка Godot 4.4 или новее (не export template) и export templates той же версии, включая `android_debug.apk`.
- OpenJDK 17 (более новые версии JDK поддерживаются, 17 рекомендуется) и `java` в `PATH` или `JAVA_HOME`.
- Android SDK с `platform-tools` (`adb`), `build-tools` 34.0.0, `platforms/android-34`, NDK `23.2.8568313`, CMake `3.10.2.4988404` (нужны для Gradle-сборки Android plugin v2).
- Gradle 8.2 / AGP 8.2.0 / Kotlin 1.9.20 / `org.godotengine:godot:4.4.1.stable` (загружаются Gradle wrapper и Maven один раз в локальный кэш `.tools/gradle`; глобальный `~/.gradle` не используется).
- Android build template распакован в `android/build/**` из официального `android_source.zip` (лёгкие файлы отслеживаются Git; тяжёлые `libs/`, `build/`, `assets/`, `.gradle/` игнорируются). Плагин: исходники `src/android/plugin/**`, готовые AAR — `addons/LivingForestAndroid/bin/{debug,release}`. Для чистого checkout восстановить `android/build/libs` из `android_source.zip` по инструкции `src/android/plugin/README.md`.
- Для prebuilt-режима (без Gradle) можно временно вернуть `gradle_build/use_gradle_build=false` и `permissions/post_notifications=false`, но Android-уведомления и plugin v2 тогда недоступны (fallback no-op `AndroidBridge`).
- Для экспорта включён `rendering/textures/vram_compression/import_etc2_astc=true` в `project.godot` — обязательное требование Android-экспорта Godot 4.4.
- Доступный Android-телефон или эмулятор с включённой отладкой по USB — только для установки и запуска.

Официальные требования: https://docs.godotengine.org/en/4.4/tutorials/export/exporting_for_android.html

## Настройка без глобальных установок

Скрипт сборки ничего не скачивает и не меняет глобальные настройки. При наличии каталогов в `.tools/` он автоматически использует их для своей дочерней среды, не меняя глобальные переменные/реестр пользователя:

- `APPDATA` → `.tools/appdata` (настройки Godot, export templates, debug keystore);
- `LOCALAPPDATA` → `.tools/localappdata` (кэш Godot);
- `JAVA_HOME` → `.tools/jdk`;
- `ANDROID_HOME` / `ANDROID_SDK_ROOT` → `.tools/android-sdk`;
- `ANDROID_USER_HOME` → `.tools/android-user-home`;
- `ANDROID_AVD_HOME` → `.tools/avd` (если каталог существует; для локального AVD);
- `GRADLE_USER_HOME` → `.tools/gradle` (локальный кэш Gradle/Maven).

Godot ищется в `.tools/godot/*.exe` (предпочтительно `*_console.exe`) либо через `-Godot`, `GODOT`, `PATH`. Android SDK ищется в `ANDROID_HOME`/`ANDROID_SDK_ROOT`, `%LOCALAPPDATA%\Android\Sdk`, `.tools/android-sdk`; JDK — в `JAVA_HOME`/`JDK_HOME`, `java` в `PATH`. Без `.tools/` скрипт использует глобальные пути как раньше.

В Editor Settings → Export → Android при ручном запуске редактора укажите **Java SDK Path** и **Android SDK Path** (для локального тулчейна — `.tools/jdk` и `.tools/android-sdk`). Debug keystore задаётся в Editor Settings или через переменные `GODOT_ANDROID_KEYSTORE_DEBUG_*`; не коммитьте `.keystore`/`.jks` и не записывайте пароли в файлы проекта. `references/.gdignore` исключает визуальные референсы из импорта и APK.

## Команды (PowerShell, из корня проекта)

Проверить окружение без сборки:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -CheckOnly
```

Собрать debug APK (сначала headless smoke test, затем экспорт):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1
```

Если Godot лежит в нестандартном месте:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -Godot 'C:\path\to\godot.exe'
```

Собрать, установить на единственное подключённое устройство/эмулятор и запустить:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -Install
```

Артефакт: `build/living-forest-debug.apk` (каталог `build/` игнорируется Git). Скрипт печатает размер и SHA-256; при отсутствии любого обязательного инструмента завершается с кодом 1 и списком блокеров. Правила версионирования и публикации APK в GitHub Release — `docs/RELEASES.md`.

## Ручные команды

```powershell
# Headless smoke test
<godot> --headless --path . --script res://tests/smoke_test.gd

# Debug APK
<godot> --headless --path . --export-debug "Android Debug" "build/living-forest-debug.apk"

# Установка и запуск на устройстве
adb install -r build/living-forest-debug.apk
adb shell monkey -p com.livingforest.app -c android.intent.category.LAUNCHER 1
```

Ожидаемый успешный smoke test печатает `SMOKE PASS: ...` и завершается с кодом 0.

## Локальный эмулятор и runtime-проверка

Запуск AVD (из корня проекта; переменные `.tools` подставляются вручную для эмулятора, скрипт сборки их подставляет сам):

```powershell
$env:ANDROID_USER_HOME = (Resolve-Path .tools\android-user-home).Path
$env:ANDROID_AVD_HOME = (Resolve-Path .tools\avd).Path
.\.tools\android-sdk\emulator\emulator.exe -avd living_forest_api34 -gpu host -no-snapshot
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -Install
```

`-Install` перезапускает adb после экспорта Godot (экспорт останавливает adb-сервер) и ждёт перехода устройства в `device` перед установкой. Безопасность подписи/установки не меняется.

На 2026-12-28 `-Install` прошёл (`Success`, `Launched com.livingforest.app on emulator-5554`); Gradle-сборка этапа 002 занимает ~84с. На эмуляторе штатный `mobile`/Vulkan не презентирует кадр (`QueuePresentKHR failed with error: 5`; проверены SwiftShader, lavapipe и host GPU) — это ограничение Vulkan-презентации эмулятора; UI этапов 001–002 проверен тем же APK с runtime-флагами `gl_compatibility`/`opengl3`:

```powershell
adb shell am start -n com.livingforest.app/com.godot.game.GodotApp --esa command_line_params "--rendering-method,gl_compatibility,--rendering-driver,opengl3"
```

Проверка уведомлений F07/F10 на эмуляторе (2026-12-28): `tools/test-android-notifications.ps1 -Action Full -TryRoot` → 22 PASS, 0 FAIL, 0 BLOCKED (alarm `RTC_WAKEUP FOCUS_END`, канал `focus_timer`, receiver `FocusAlarmReceiver`, grant/revoke POST_NOTIFICATIONS, denied-сессия подтверждена `state.json` через `run-as`; без `-TryRoot` канал будет BLOCKED). Фактическая доставка через 15+ минут, Doze/блокировка и Force Stop не ожидались — PARTIAL по `ACCEPTANCE_TESTS` F07; Force Stop теряет alarm, состояние доначисляется `reconcile` при следующем запуске. Проект и APK остаются на `mobile`/Vulkan; для окончательного подтверждения mobile/Vulkan нужен реальный Android-смартфон с Vulkan.

## Ограничения этапа 001

- Это минимальный портретный экран-заглушка и пустая диорама; таймер, лес, животные, UI-экраны и уведомления ещё не реализованы.
- `export_presets.cfg` не содержит release-подписи и ключей. Для личной сборки используется debug-подпись; release-ключ хранится только локально.
- Проверка на реальном Android-устройстве обязательна и не заменяется headless-тестом или эмулятором. На 2026-12-28 CheckOnly, smoke test, Gradle-сборка APK и установка/запуск на эмуляторе пройдены; UI проверен через `gl_compatibility` override из-за ограничения Vulkan-презентации эмулятора; запуск на реальном устройстве не проверялся — см. `reports/001-foundation.md` и `reports/002-focus.md`.
