# Отчёт по этапу 001 — Foundation

Дата: 2026-12-28
Статус этапа: **сборка и запуск на эмуляторе проверены, есть оговорка по Vulkan в эмуляторе** — локальный тулчейн установлен в `.tools/` (диск D:), `-CheckOnly` возвращает OK, headless smoke test печатает `SMOKE PASS`, debug APK собран и подписан, установлен и запущен на локальном Android-эмуляторе (`emulator-5554`), UI отрисован и снят на скриншоте. Штатный рендер `mobile`/Vulkan в эмуляторе даёт чёрный кадр из-за ошибки презентации эмулятора (`QueuePresentKHR failed with error: 5`); UI проверен на том же APK с runtime-флагом `gl_compatibility`/`opengl3`. Проверка на реальном Android-устройстве не выполнялась. Этап 002 не начинался.

## Что реализовано

- Минимальный Godot 4 проект `project.godot`: портретный viewport 720×1280, ориентация portrait, stretch `canvas_items`/`expand`, рендерер `mobile`, главная сцена `res://src/presentation/main.tscn`, включён `rendering/textures/vram_compression/import_etc2_astc=true` (обязательное требование Android-экспорта Godot 4.4).
- Простой портретный экран Foundation (`src/presentation/main.tscn`, `foundation_screen.gd`): заголовок «Living Forest», подпись этапа и маркированная заглушка «Пустая диорама». Интерактивные элементы Таймера/леса/статистики намеренно не реализованы.
- Пустая диорама-заглушка (`src/forest/diorama.tscn`, `diorama_placeholder.gd`): orthographic Camera3D с фиксированным изометрическим ракурсом, направленный свет, Environment, пустой `DioramaRoot` и временная плита-основание. Это временная заглушка этапа 001, не визуальный baseline этапа 003.
- Структура модулей: `src/core`, `src/controllers`, `src/data`, `src/presentation`, `src/forest/{vegetation,wildlife}`, `src/android`, `src/README.md`.
- Android export preset `Android Debug` (`export_presets.cfg`): package `com.livingforest.app`, версия `0.1.0` (1), архитектуры `arm64-v8a` и `x86_64`, prebuilt template (Gradle выключен), без разрешений, портрет, safe-area-совместимый режим без immersive.
- Оригинальная простая SVG-иконка `assets/icon.svg` (создана для проекта, не из референсов).
- Команды `tools/build-android.ps1`: локальный тулчейн из `.tools/` подключается автоматически для дочерних процессов без изменения глобальных настроек; `-CheckOnly` проверяет окружение без сборки, затем headless smoke test, экспорт debug APK, опциональная установка/запуск на одном устройстве (`-Install`), вывод размера и SHA-256 APK. Скрипт ничего не устанавливает глобально. `-Install` перезапускает adb после экспорта (Godot останавливает adb-сервер) и ждёт перехода устройства в `device` перед установкой; `-CheckOnly` пережидает кратковременный `offline` после старта adb.
- Headless smoke test `tests/smoke_test.gd`: проверяет настройки портрета/рендерера, наличие и параметры export preset, загрузку и инстанцирование главной сцены, наличие диорамы, камеры, `DioramaRoot` и заголовка UI.
- Локальный тулчейн в `.tools/` (игнорируется Git, все пути на диске D:):
  - Godot `4.4.1-stable` (`4.4.1.stable.official.49a5bc7b6`) и export templates `4.4.1.stable` (`android_debug.apk`, `version.txt`; полный `.tpz` сохранён в `.tools/downloads/`);
  - Eclipse Temurin JDK `17.0.21.1+2` (Windows x64);
  - Android SDK: cmdline-tools 24.0 (Android CLI `1.1.17205650` в `.tools/android-user-home`), `platform-tools` 37.0.3 / adb 1.0.41, `build-tools` 34.0.0, `platforms;android-34`, `emulator` 37.3.10, `system-images;android-34;default;x86_64` (ревизия 4.0.0);
  - локальный AVD `living_forest_api34` в `.tools/avd` (создан с `ANDROID_AVD_HOME`, без записи в профиль пользователя; WHPX доступен);
  - лицензии: `android-sdk-license` (для SDK и system image) принят с согласия пользователя (файл `.tools/android-sdk/licenses/android-sdk-license`); Android SDK Preview License Agreement для emulator 37.3.10 принято с согласия пользователя через вопрос в сессии (новый Android CLI показывает Terms при первом запуске и не создаёт отдельный файл preview-лицензии); тексты Godot MIT/COPYRIGHT и Android SDK Terms — `.tools/licenses/`; лицензии JDK — `.tools/jdk/legal/`;
  - локальный debug keystore, созданный Godot: `.tools/appdata/Godot/keystores/debug.keystore`; локальные кэши Godot/Android — `.tools/appdata`, `.tools/localappdata`, `.tools/android-user-home`.
- Документация сборки: `docs/ANDROID_EXPORT.md`.
- `.gitignore` исключает `.godot/`, `build/`, локальные инструменты `.tools/*` (кроме существующего `.keep`), ключи `*.keystore`/`*.jks`, локальные логи.
- `references/.gdignore` исключает исходные визуальные ориентиры из импорта Godot и содержимого APK; сгенерированные Godot sidecar-файлы `references/*.import` удалены.

## Файлы и дифф

Рабочее дерево относительно базового коммита `b578764` (только исходная спецификация). Коммит не создавался.

Новые файлы этапа 001:
- `.gitignore`
- `project.godot` (включает `rendering/textures/vram_compression/import_etc2_astc=true`)
- `export_presets.cfg`
- `assets/icon.svg`
- `src/README.md`
- `src/presentation/main.tscn`
- `src/presentation/foundation_screen.gd`
- `src/forest/diorama.tscn`
- `src/forest/diorama_placeholder.gd`
- `tests/smoke_test.gd`
- `tools/build-android.ps1` (автоподключение `.tools/`, выбор console-сборки Godot, корректное чтение версий Java/adb, перезапуск adb и ожидание устройства после экспорта)
- `docs/ANDROID_EXPORT.md`
- `reports/001-foundation.md`
- `CHANGELOG.md`
- `references/.gdignore`
- `src/core/.gitkeep`, `src/controllers/.gitkeep`, `src/data/.gitkeep`, `src/android/.gitkeep`, `src/forest/vegetation/.gitkeep`, `src/forest/wildlife/.gitkeep`

Изменённые файлы:
- `docs/DECISIONS.md` — добавлены технические решения этапа 001 (T01–T10; продуктовые D01–D11 не менялись).
- `README.md` — добавлены ссылки на сборку и отчёт.

Локальные артефакты вне Git: `.tools/` (тулчейн, лицензии, AVD), `.godot/` (кэш импорта), `build/living-forest-debug.apk`, диагностические скриншоты `build/runtime-opengl.png` и др.

## Проверка инструментов и версии

| Компонент | Результат |
|---|---|
| Git-репозиторий | ветка `master`, базовый коммит `b578764`; новых коммитов нет |
| Godot | `D:\Living-Forest\.tools\godot\Godot_v4.4.1-stable_win64_console.exe` — `4.4.1.stable.official.49a5bc7b6` |
| Export templates | `D:\Living-Forest\.tools\appdata\Godot\export_templates\4.4.1.stable\android_debug.apk` (version.txt `4.4.1.stable`) |
| JDK | `D:\Living-Forest\.tools\jdk\bin\java.exe` — `openjdk version "17.0.21.1" 2026-11-17` (Eclipse Temurin) |
| Android SDK | `D:\Living-Forest\.tools\android-sdk` |
| cmdline-tools / CLI | cmdline-tools 24.0; Android CLI `1.1.17205650` (`--no-metrics`, `ANDROID_USER_HOME=.tools/android-user-home`) |
| adb / platform-tools | `D:\Living-Forest\.tools\android-sdk\platform-tools\adb.exe` — Android Debug Bridge 1.0.41, version 37.0.3-16887417 |
| build-tools | `34.0.0` |
| platforms | `android-34` |
| emulator / system image | `emulator` 37.3.10; `system-images;android-34;default;x86_64` 4.0.0 (`.tools/android-sdk/emulator`, `.tools/android-sdk/system-images/...`) |
| AVD | `living_forest_api34` в `.tools/avd` (WHPX: `accel-check` — installed and usable) |
| Устройство/эмулятор | `emulator-5554` онлайн (`emulator-5554 device`), Android 14 (API 34); реальное устройство не подключено |

Проверка официальных источников и контрольных сумм (до распаковки):
- Godot `Godot_v4.4.1-stable_win64.exe.zip` — SHA-512 `266978b8…d0563` и `Godot_v4.4.1-stable_export_templates.tpz` — SHA-512 `8f461c7d…5e441` из официального `SHA512-SUMS.txt` релиза `godot-builds/4.4.1-stable`; совпали.
- Temurin `OpenJDK17U-jdk_x64_windows_hotspot_17.0.21.1_2.zip` — SHA-256 `eafba094…8c87` из официального API `api.adoptium.net`; совпал.
- Android `commandlinetools-win-17093898_latest.zip` — SHA-1 `967ec3b3…a1ce` из официального `https://dl.google.com/android/repository/repository2-3.xml`; совпал.
- Emulator и system image установлены Android CLI из официального репозитория Google; для emulator принят `android-sdk-preview-license` с согласия пользователя (вопрос в сессии), system image использует `android-sdk-license`.
- Лицензии: Godot — MIT (`LICENSE.txt`, третий компонент — `COPYRIGHT.txt`); Eclipse Temurin — GPLv2+CE; Android SDK — Android Software Development Kit License Agreement (принято через инструмент только с разрешения пользователя в сессии); Android SDK Preview License Agreement — принято для emulator с согласия пользователя через вопрос в сессии.
- Новый Android CLI 24.0 скачивает bootstrap в `ANDROID_USER_HOME`; он перенаправлен в `.tools/android-user-home`. Первый пробный запуск до перенаправления создал частичный `.android/bin/android-cli.part` вне проекта — файл и пустой каталог удалены; первый неудачный экспорт создал `%LOCALAPPDATA%\Godot\editor_doc_cache-4.4.res` — также удалён, дальнейшие запуски идут с локальными `APPDATA`/`LOCALAPPDATA`. Глобальные переменные среды, PATH и реестр не изменялись; `%APPDATA%\Godot` и `%LOCALAPPDATA%\Godot` отсутствуют.

## Тесты и результаты

| Проверка | Команда | Результат |
|---|---|---|
| Инвентаризация окружения | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -CheckOnly` | **OK**, exit code 0; Godot 4.4.1-stable, Java 17.0.21.1, adb 37.0.3, build-tools 34.0.0, platforms android-34, шаблон найден; `Android devices online: emulator-5554` |
| Headless smoke test | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` (этап smoke) | **PASS**, exit code 0; `SMOKE PASS: Living Forest foundation project loaded and main scene is valid.` |
| Сборка debug APK | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` | **PASS**, exit code 0; `build/living-forest-debug.apk` создан и подписан |
| Проверка подписи APK | `apksigner.bat verify --verbose build\living-forest-debug.apk` | **OK**, v1/v2/v3 verifies; signer CN=Godot, OU=Godot Engine |
| Состав APK | `tar -tf build\living-forest-debug.apk` (поиск `references/`) | ссылки и референсы не входят (0 совпадений) |
| Установка и запуск на эмуляторе | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -Install` (после доработки ожидания adb) | **PASS**, exit code 0; `Performing Streamed Install` → `Success`; `Events injected: 1`; `Launched com.livingforest.app on emulator-5554.` |
| Штатный запуск mobile/Vulkan на эмуляторе | `adb shell monkey -p com.livingforest.app ...` (обычный запуск) | Активность `com.livingforest.app/com.godot.game.GodotApp` на переднем плане, процесс жив, но кадр чёрный; в logcat: `Vulkan 1.3.0 - Forward Mobile ...` и `QueuePresentKHR failed with error: 5` (также воспроизведено на SwiftShader/SwiftShader-window/lavapipe/GTX 1050 Ti host GPU) — ограничение Vulkan-презентации эмулятора |
| Проверка UI на эмуляторе (обход бага Vulkan эмулятора) | `adb shell am start -n com.livingforest.app/com.godot.game.GodotApp --esa command_line_params "--rendering-method,gl_compatibility,--rendering-driver,opengl3"` | **PASS**; logcat: `renderingDevice: opengl3 (CommandLine)`, `renderer: gl_compatibility (CommandLine)`, `OpenGL ES 3.1 ... NVIDIA GeForce GTX 1050 Ti`; процесс жив, `Displayed com.livingforest.app`; скриншот `build/runtime-opengl.png` показывает «Living Forest», «Фундамент · этап 001», зелёную плиту диорамы, «Пустая диорама» и футер «Таймер, лес и статистика — этапы 002–006». Проект и APK не менялись (mobile/Vulkan) |
| Установка/запуск на реальном Android-устройстве | — | **НЕ ПРОВЕРЕНО**: реальное устройство не подключено |

Итоговый APK:
- путь: `D:\Living-Forest\build\living-forest-debug.apk`
- размер: `54 481 772` байта
- SHA-256: `390E285C9175A1F4A54C7F0AD0930C07C1DDCC4D6190420CF40F539E94E00DCD`
- примечание: SHA-256 debug APK меняется при пересборке из-за подписи/метаданных; указано значение последней успешной сборки.

## Решения и отклонения

- Выбран минимальный стек D10: Godot 4 + GDScript, без Kotlin-плагина и без Gradle на этапе 001 (prebuilt debug template). Переход на Gradle/Android build template потребуется только при добавлении системного Android adapter на этапе 002.
- Зафиксирован совместимый локальный тулчейн: Godot 4.4.1-stable (патч-релиз ветки 4.4, соответствует `config/features=("4.4", "Mobile")` и требованиям документации Godot 4.4), Temurin JDK 17, Android build-tools 34.0.0 / platform android-34 / cmdline-tools 24.0, emulator 37.3.10 / system image android-34 x86_64 / AVD в `.tools/avd`. Всё на диске D:, глобальные установки не менялись. NDK/CMake не устанавливались: для prebuilt-экспорта они не нужны.
- `rendering/textures/vram_compression/import_etc2_astc=true` добавлен в `project.godot`: без него Godot 4.4.1 возвращает пустую ошибку конфигурации Android-экспорта (`has_valid_project_configuration`).
- `tools/build-android.ps1` автоматически подключает `.tools/{appdata,localappdata,jdk,android-sdk,android-user-home,avd}` к среде дочерних процессов; предпочитает `*_console.exe`; использует helper для безопасного захвата версий/устройств adb без ложных NativeCommandError; перезапускает adb после экспорта Godot и ждёт готовности устройства перед `-Install`. Глобальная конфигурация не меняется.
- `references/.gdignore` добавлен, чтобы визуальные референсы не импортировались Godot и не попадали в APK (исходный экспорт включал их как ресурсы).
- На эмуляторе штатный mobile/Vulkan не презентирует кадр (`QueuePresentKHR failed with error: 5`) на всех опробованных бэкендах (SwiftShader, lavapipe, host GPU NVIDIA GTX 1050 Ti) — это ограничение/баг Vulkan-презентации Android-эмулятора, не падение приложения. UI этапа 001 проверен тем же APK через runtime-флаг `--rendering-method gl_compatibility --rendering-driver opengl3`; проект и APK остаются на `mobile`/Vulkan. Для окончательного подтверждения mobile/Vulkan нужен реальный Android-смартфон с Vulkan.
- Визуальный экран — намеренная заглушка (допускается R08 как промежуточный этап); стилистика, деревья, животные, звук, погода и свободная камера не реализовывались.
- Уведомления, интернет, wake lock и другие разрешения не запрашиваются; системные функции Android отложены до этапа 002.
- `reports/` и `tests/` исключены из содержимого APK фильтром экспорта; `references/` исключён через `.gdignore`.
- Пакет `com.livingforest.app` зафиксирован как стабильный идентификатор; его смена позже создаст новое приложение для Android.
- Debug keystore создан Godot локально в `.tools/appdata/Godot/keystores/debug.keystore`; в репозиторий не добавляется.

## Что не проверено и почему

- Запуск штатного `mobile`/Vulkan-рендера на реальном Android-устройстве — реальное устройство не подключено; на эмуляторе Vulkan-презентация даёт чёрный кадр (`QueuePresentKHR failed with error: 5`), поэтому UI проверен через `gl_compatibility`/`opengl3` override. Это единственная оставшаяся оговорка runtime-проверки.
- Визуальное качество диорамы и экрана на реальном портретном дисплее — этап 001 не является визуальным baseline; проверка на устройстве будет после его подключения/этапа 003.
- Gradle/Android build template, NDK и CMake не проверялись: они не входят в prebuilt-экспорт этапа 001 и потребуются только при системном Android adapter этапа 002.

## Готовность следующего шага

Блокер среды и сборки снят: локальный тулчейн в `.tools/` готов, `-CheckOnly` OK, smoke test PASS, debug APK собран, подписан, установлен и запущен на эмуляторе; UI этапа 001 отрисован и подтверждён скриншотом. Открытой оговоркой остаётся проверка штатного mobile/Vulkan на реальном устройстве (на эмуляторе Vulkan-презентация не работает).

1. При наличии реального Android-устройства: подключить его и выполнить `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -Install`, зафиксировать результат.
2. Этап 002 (Focus Engine) в текущем запуске не начинался; для перехода нужен явный старт этапа 002 по плану.
