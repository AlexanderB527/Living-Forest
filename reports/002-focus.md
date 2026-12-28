# Отчёт по этапу 002 — Focus Engine

Дата: 2026-12-28
Статус этапа: **gate пройден с оговоркой по доставке уведомлений** — доменное ядро, атомарное хранилище, UI фокуса/отмены/отдыха, Android lifecycle и plugin v2 уведомлений реализованы и проверены. Headless-приёмка: 17 PASS, 0 FAIL, 2 BLOCKED (Android-only проверки заменены отдельным Android-прогоном); Android-проверка на эмуляторе: 22 PASS, 0 FAIL, 0 BLOCKED. Фактическая доставка уведомления через 15+ минут и поведение в Doze/при блокировке не ожидались (PARTIAL, см. ниже); реальное Android-устройство не проверялось.

## Что реализовано

- **Доменное ядро (`src/core/**`)**: `FocusSession`, `ForestState`, `ForestTree`, `FocusCategory`, `RestTimer`, `AppSettings`, `SaveState` (валидация инвариантов), `RewardPolicy` R01@1, `TimePolicy`, `FocusFsm`, `TreePlacement`, `Clock`/`SystemClock`, `LFValidation`.
  - FSM `idle/focusing/completed/cancelled/resting/rest_finished`; дедлайн имеет приоритет над отменой; ручной отдых без награды; повторный запуск/завершение идемпотентны.
  - RewardPolicy R01@1: 1 дерево / 25 успешных минут, перенос остатка (`15+10`, `40+10`, `25`, `50`, `24:59`), отмена остаток и лес не меняет.
  - TimePolicy: на одной загрузке авторитетны монотонные часы (скачки UTC не дают досрочной награды/продления); после reboot/unknown boot — UTC deadline; `wall < start` после reboot → `cancelled/clock_anomaly` без награды; после reboot `CONTINUE` делает reanchor на новый mono/boot; успешное завершение пишет `end_utc_ms=deadline_utc_ms`, `successful_ms=planned_ms`.
- **Хранилище и репозиторий (`src/data/**`)**: `StateCodec` (JSON-конверт schema v1 + MD5 checksum канонического state), `SaveStore` (temp+flush+close, `.bak` уже после первой успешной записи, ротация main→.bak, quarantine `.corrupt-*`, восстановление из backup), `ForestRepository` (атомарные коммиты session+reward+remainder+trees+history, rollback при ошибке записи, идемпотентность по `session_id`, `begin_session`, `update_session_anchor`, `commit_completed`, `commit_cancelled`, rest/settings).
- **Контроллер (`src/controllers/focus_controller.gd`)**: `FocusController.new(clock, repository, bridge=null)`, `reconcile`, `get_state_name`, `get_snapshot`, `start_focus`, `cancel_focus`, `dismiss`, `start_rest`, `stop_rest`, `update_settings`, `get_settings`, `get_history`, `get_categories`; сигналы `state_changed`, `session_started/completed/cancelled`, `rest_changed`, `notification_warning`. Уведомления — best-effort, ошибка/отказ разрешения сессию не блокируют.
- **UI и lifecycle (`src/presentation/**`)**: `LFApp` (композиция, `SystemClock`/`AndroidClock`, lifecycle PAUSED/RESUMED/WM_CLOSE/WM_BACK → reconcile/перепланирование, опрос снапшота раз в 0.2с без тика таймера по кадрам), главный экран с пресетами 15/25/50/90 и видами сосна/дуб/берёза без замков, экран фокуса (MM:SS, прогресс, растущий саженец, подтверждение отмены, увядание), экран завершения с ручной кнопкой отдыха, экран отдыха, заглушки Лес/Статистика/Настройки; safe area, кнопки ≥96 px (48dp), тёмно-зелёная палитра; pause/skip/звук/погода/камера-контролы отсутствуют.
- **Android adapter и plugin v2**: `AndroidBridge` (no-op при отсутствии синглтона `LivingForestAndroid`, F10-безопасность), `AndroidClock` (elapsedRealtime/boot_id через плагин), Kotlin-плагин `src/android/plugin/**` (`LivingForestAndroid`, `FocusAlarmReceiver`, манифест с `POST_NOTIFICATIONS`/`SCHEDULE_EXACT_ALARM`/receiver `exported=false`, канал `focus_timer`, иконка `ic_stat_leaf`), AAR в `addons/LivingForestAndroid/bin/{debug,release}`.
- **Gradle-сборка**: `android/build/**` из официального `android_source.zip` (4.4.1.stable, лёгкие файлы отслеживаются; тяжёлые `libs/`, `build/`, `assets/`, `.gradle/` игнорируются), `org.gradle.daemon=false` (иначе CLI-экспорт зависает), `export_presets.cfg`: `gradle_build/use_gradle_build=true`, `permissions/post_notifications=true`; `project.godot`: `[editor_plugins] enabled=...LivingForestAndroid/plugin.cfg`.
- **Локальный тулчейн (D:)**: добавлены NDK `23.2.8568313`, CMake `3.10.2.4988404`, `android_source.zip` извлечён в export templates; Gradle 8.2 + AGP 8.2.0 + Kotlin 1.9.20 + `org.godotengine:godot:4.4.1.stable` закэшированы в `.tools/gradle` (глобальный `~/.gradle` не используется); `tools/build-android.ps1` прокидывает `GRADLE_USER_HOME`, `ANDROID_AVD_HOME`.
- **Тесты**: `tests/unit/**` (dev-1), `tests/dev_ui/**` (dev-2, 101 проверка UI flow), `tests/harness/**` + `tests/stage_002/**` + `tools/test-acceptance.ps1` (tester), `tools/test-android-notifications.ps1` (Android F07/F10), `tests/smoke_test.gd` обновлён под Gradle+уведомления.

## Ключевые API (канонические)

- `FocusController.new(clock, repository, bridge=null)`; `get_state_name()`; `get_snapshot()`; `start_focus(species, duration_ms, category_id="")`; `cancel_focus()`; `dismiss()`; `start_rest(duration_ms=-1)`; `stop_rest()`; `reconcile()`; `update_settings(patch)`.
- `RewardPolicy.apply(remainder_ms, completed_planned_ms, version="R01@1")` → `{ok, error, reward_count, new_remainder_ms, version}`.
- `ForestTree.make_id` → `tree:<session_id>:<ordinal>`.
- `SaveStore(state_path)` / `ForestRepository.new(store)`; `SaveState.validate(state)`; `StateCodec.encode/decode`.
- `AndroidBridge` методы: `is_available`, `get_elapsed_realtime_ms`, `get_boot_id`, `has_notification_permission`, `request_notification_permission`, `can_schedule_exact`, `schedule_focus_end`, `cancel_focus_end`.

## Тесты и результаты

| Проверка | Команда | Результат |
|---|---|---|
| Unit-тесты ядра | Godot `--headless --path . --script res://tests/unit/run_core_tests.gd` | **PASS**: UNIT PASS: 905 checks на момент завершения 002 (после этапа 004/005 выросло до 163 920; harness 002 не сломан) |
| Headless acceptance F01–F11 | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-acceptance.ps1` | **17 PASS, 0 FAIL, 2 BLOCKED** (F07-android/F10-android помечены BLOCKED в headless-наборе и закрыты Android-прогоном ниже); exit 2 |
| UI flow | Godot `--headless --path . --script res://tests/dev_ui/test_ui_flow.gd` | **101 PASS** |
| Smoke test | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` | **SMOKE PASS** (обновлённая проверка Gradle+POST_NOTIFICATIONS) |
| CheckOnly | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1 -CheckOnly` | **OK**, exit 0 |
| Сборка debug APK (Gradle+plugin v2) | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1` | **PASS**, exit 0 (~84с с Gradle); APK 165 025 610 байт, SHA-256 `AA0442DFA956985FB0BACB5AE9A596F3CAF85598782BAE77A4DB6492E1C73947`; apksigner v2 OK; в APK: `POST_NOTIFICATIONS`+`SCHEDULE_EXACT_ALARM`, receiver `com.livingforest.plugin.FocusAlarmReceiver` (exported=false), plugin metadata v2, `focus_timer` |
| Android F07/F10 (эмулятор) | `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\test-android-notifications.ps1 -Action Full -TryRoot` | **22 PASS, 0 FAIL, 0 BLOCKED**, exit 0; см. детали ниже |
| Реальное устройство | — | **НЕ ПРОВЕРЕНО**: устройство не подключено; на эмуляторе Vulkan-кадр чёрный (T10), UI проверялся с runtime-флагами `gl_compatibility`/`opengl3` |

Android-прогон (эмулятор `living_forest_api34`, API 34, host GPU; runtime-флаги OpenGL override только для отображения, APK остаётся mobile/Vulkan):
- `pm grant POST_NOTIFICATIONS` → старт сессии 25 мин тапом по CTA → в `dumpsys alarm`: `RTC_WAKEUP ... tag=*walarm*:com.livingforest.plugin.action.FOCUS_END` (ALARM запланирован; на API 34 exact alarm не выдан по умолчанию → UI показывает предупреждение «Уведомление может прийти с задержкой: точные будильники недоступны»).
- `dumpsys notification`: канал `focus_timer` (importance=4, имя «Завершение фокуса»); receiver `FocusAlarmReceiver`; logcat без FATAL/ANR/Godot SCRIPT ERROR.
- `pm revoke POST_NOTIFICATIONS` → `pm clear` → холодный запуск → старт сессии: сессия стартует (в `state.json` через `run-as`: `active_session.status="focusing"`), UI показывает предупреждение «Уведомление о завершении не покажется: нет разрешения. Таймер работает», процесс жив, краша нет; затем `pm grant` восстанавливает разрешение.
- **PARTIAL**: фактическая доставка уведомления через 15+ минут, поведение при блокировке экрана/Doze и после Force Stop не ожидались; Force Stop системно теряет alarm, состояние доначисляется `reconcile` при следующем запуске (не обещается доставка после Force Stop). Скриншоты/логи: `build/android-notify-*.png`, `build/android-notify-check.log`, `reports/tests-stage002.md`.

## Файлы и дифф

Новые/изменённые в этапе 002 (рабочее дерево, без коммитов):
- Ядро/данные/контроллер: `src/core/**`, `src/data/**`, `src/controllers/focus_controller.gd`.
- UI/Android: `src/presentation/app.gd`, `home_screen.gd`, `focus_screen.gd`, `complete_screen.gd`, `rest_screen.gd`, `stub_screen.gd`, `ui_style.gd`, `safe_area.gd`, `sapling_growth.gd`, `main.tscn`; `src/android/android_bridge.gd`, `android_clock.gd`, `src/android/plugin/**`.
- Сборка: `project.godot` (`[editor_plugins]`), `export_presets.cfg` (Gradle, `post_notifications`), `.gitignore`, `android/build/**` (лёгкие файлы; тяжёлые каталоги игнорируются), `addons/LivingForestAndroid/**`, `tools/build-android.ps1` (GRADLE_USER_HOME/ANDROID_AVD_HOME), `tools/test-android-notifications.ps1`, `tools/test-acceptance.ps1`, `tests/smoke_test.gd`.
- Тесты: `tests/unit/**`, `tests/dev_ui/**`, `tests/harness/**`, `tests/stage_002/**`, `reports/tests-stage002.md`.
- Документы: `docs/STAGE_002_CONTRACTS.md`, `docs/DECISIONS.md` (T11–T14), `docs/ANDROID_EXPORT.md`, `reports/team-ledger.md`, `CHANGELOG.md`.

## Решения и отклонения

- R01/R05 остаются рабочими допущениями (1 дерево/25 мин, перенос остатка, пресеты 15/5, 25/5, 50/10, 90/20); вынесены в `RewardPolicy` R01@1 и `AppSettings`.
- Хранилище — атомарный JSON с `.bak` после первой записи и checksum; `flush` Godot без `fsync` (потеря последнего коммита при отключении питания ограничена `.bak`, документированный риск).
- API ядра принят по фактической реализации, синхронизирован в `docs/STAGE_002_CONTRACTS.md` §12; ранний черновик API не используется.
- Включена Gradle-сборка с Android plugin v2 (D10: Kotlin только для системных функций) — это потребовало NDK/CMake/Gradle; всё локально в `.tools`, глобальные настройки не менялись; `android/build/libs` восстанавливается из `android_source.zip` (инструкция `src/android/plugin/README.md`).
- `SCHEDULE_EXACT_ALARM` — special access на API 34; `USE_EXACT_ALARM` не используется; при отсутствии exact — `setAndAllowWhileIdle` (неточный, может задержаться в Doze); POST_NOTIFICATIONS запрашивается runtime и не блокирует сессию.
- На эмуляторе для проверки UI/уведомлений используется OpenGL override; штатный mobile/Vulkan на эмуляторе даёт `QueuePresentKHR failed with error: 5` (T10); реальное устройство с Vulkan не проверялось.

## Что не проверено и почему

- Фактическая доставка уведомления по истечении 15/25 минут, Doze/блокировка/Force Stop — не ожидались (требует длительного прогона/реального устройства); Force Stop честно не обещается.
- Реальное Android-устройство и mobile/Vulkan — устройство не подключено.
- Производительность/батарея P01/P02, экспорт/импорт D02/D03 — этапы 007/последующие.

## Готовность следующего шага

Этап 002 принят с оговоркой PARTIAL по фактической доставке уведомлений. Переход к этапу 003 (визуальный baseline) уже идёт (dev-2), этап 004/005 logic и этап 006 logic реализуются dev-1; финальная визуализация леса/животных и экраны статистики будут интегрироваться следующими шагами.
