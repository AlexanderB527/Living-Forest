# LivingForestAndroid — Android adapter (Stage 002)

Best-effort focus-end notification + elapsedRealtime/boot_id for Android API 34.
The game also works without this plugin: `src/android/android_bridge.gd` returns
`unavailable` and the focus timer still completes via `TimePolicy`/`reconcile()`.

## Enabled in Stage 002 (Gradle build + plugin v2)

Applied project-locally (no global installs; `.tools/*` is Git-ignored):
- `android/build/**` — Godot 4.4.1 Android build template extracted from
  `.tools/appdata/Godot/export_templates/4.4.1.stable/android_source.zip`, plus
  `android/.build_version` (`4.4.1.stable`) and `android/build/.gdignore`.
  `android/build/gradle.properties` sets `org.gradle.daemon=false` so Godot's blocking
  Gradle invocation exits immediately after the build instead of waiting on a daemon.
- `addons/LivingForestAndroid/**` — v2 export plugin (`plugin.cfg`, `export_plugin.gd`) and the
  built AARs (`bin/debug/LivingForestAndroid-debug.aar`, `bin/release/LivingForestAndroid-release.aar`).
- `project.godot` — `[editor_plugins] enabled=PackedStringArray("res://addons/LivingForestAndroid/plugin.cfg")`.
- `export_presets.cfg` — `gradle_build/use_gradle_build=true`, `permissions/post_notifications=true`.
- `.gitignore` — `android/build/{build,libs,assets,.gradle}/`, `src/android/plugin/build/`, `src/android/plugin/.gradle/` (template text files and AARs under `addons/` stay tracked).

Verified APK manifest: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, receiver
`com.livingforest.plugin.FocusAlarmReceiver`, plugin metadata
`org.godotengine.plugin.v2.LivingForestAndroid` → `com.livingforest.plugin.LivingForestAndroid`,
drawable `ic_stat_leaf`, package `com.livingforest.app` 0.1.0.

## Source layout

| File | Purpose |
|---|---|
| `LivingForestAndroid.kt` | Godot 4 plugin v2 singleton `LivingForestAndroid` exposing `getElapsedRealtimeMs`, `getBootId`, `hasNotificationPermission`, `requestNotificationPermission`, `canScheduleExact`, `scheduleFocusEnd`, `cancelFocusEnd`, and Stage 007 SAF methods `pickExportFile` / `pickImportFile` (exact Kotlin names, camelCase; GDScript wrapper `src/android/android_bridge.gd`). |
| `FocusAlarmReceiver.kt` | `AlarmManager` receiver → `NotificationManager` channel `focus_timer` (high importance), small icon `ic_stat_leaf`, launch `PendingIntent` (`FLAG_IMMUTABLE`, auto-cancel, stable id from session id). |
| `src/main/AndroidManifest.xml` | `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, non-exported receiver, v2 plugin metadata. |
| `src/main/res/drawable/ic_stat_leaf.xml` | Original monochrome notification icon. |
| `export_scripts_template/` | `plugin.cfg` + `export_plugin.gd` (EditorExportPlugin) that registers the AARs. |

Behaviour:
- API 33+: runtime `POST_NOTIFICATIONS` is requested from the Activity; denial (`no_permission`) never blocks a session.
- API 31+: `canScheduleExactAlarms()` → `setExactAndAllowWhileIdle` (`scheduled_exact`), otherwise `setAndAllowWhileIdle` (`scheduled_inexact`). No `USE_EXACT_ALARM`.
- Channel + notification are created in the receiver without starting GDScript.
- Stage 007 SAF: `pickExportFile` uses `ACTION_CREATE_DOCUMENT` (MIME `application/json`, writes the chosen URI) and `pickImportFile` uses `ACTION_OPEN_DOCUMENT` (reads with a 32 MB limit); both block on a latch while the UI thread shows the picker and deliver the result through `onMainActivityResult`. Errors: `unavailable`, `cancelled`, `file_too_large`, `io_error`. No storage permissions (`READ/WRITE_EXTERNAL_STORAGE`, `MANAGE_EXTERNAL_STORAGE`) are declared or required.
- Force Stop drops alarms (OS behaviour, cannot be promised); state is reconciled on next start/resume.
- Lifecycle: `src/presentation/app.gd` calls `controller.reconcile()` on `NOTIFICATION_APPLICATION_PAUSED/RESUMED` and `WM_CLOSE_REQUEST`, re-schedules on resume, requests permission once per session on `no_permission`.

## Rebuilding the plugin AAR (optional — prebuilt AARs are in addons/)

```powershell
$env:JAVA_HOME='D:\Living-Forest\.tools\jdk'
$env:ANDROID_HOME='D:\Living-Forest\.tools\android-sdk'
$env:GRADLE_USER_HOME='D:\Living-Forest\.tools\gradle'
Set-Location src\android\plugin
.\gradlew.bat --no-daemon assemble
Copy-Item build\outputs\aar\LivingForestAndroid-debug.aar ..\..\..\addons\LivingForestAndroid\bin\debug\ -Force
Copy-Item build\outputs\aar\LivingForestAndroid-release.aar ..\..\..\addons\LivingForestAndroid\bin\release\ -Force
```

Dependencies (already in `.tools/` or downloaded project-locally into `.tools/gradle`):
JDK 17, Android SDK platform 34 / build-tools 34.0.0, Gradle 8.2 (wrapper), AGP 8.2.0,
Kotlin Gradle plugin 1.9.20, `org.godotengine:godot:4.4.1.stable` and transitive AndroidX
artifacts (Google Maven + Maven Central). NDK 23.2.8568313 / CMake 3.10.2.4988404 are present
in `.tools/android-sdk` as required by the Godot Android build template.

## Export and verification

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1
adb shell dumpsys alarm | Select-String -Pattern 'livingforest|FOCUS_END'
adb shell dumpsys notification --noredact | Select-String -Pattern 'livingforest|focus_timer'
adb logcat -d | Select-String -Pattern 'LivingForestAndroid|FocusAlarmReceiver'
```

Checks: grant/deny `POST_NOTIFICATIONS` (F10), schedule with/without exact-alarm access (F07),
kill/restart and Force Stop (F08, documented limitation), no crash without permission.

Clean checkout (the template text files are tracked, only the ~200 MB native AARs are not):
1. Restore `android/build/libs/` from the local Godot export template (no global installs):
   ```powershell
   Add-Type -AssemblyName System.IO.Compression.FileSystem
   $zip = [System.IO.Compression.ZipFile]::OpenRead("$PWD\.tools\appdata\Godot\export_templates\4.4.1.stable\android_source.zip")
   foreach ($e in $zip.Entries) {
       if ($e.FullName -like 'libs/*' -and $e.Length -gt 0) {
           $dest = Join-Path 'android\build' ($e.FullName -replace '/', '\')
           New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
           [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
       }
   }
   $zip.Dispose()
   ```
2. Create the project-local Gradle cache directory (the build script only sets `GRADLE_USER_HOME` when it exists):
   `New-Item -ItemType Directory -Force .tools\gradle | Out-Null`
3. Run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\build-android.ps1`.
(`android/build/gradle.properties` already contains `org.gradle.daemon=false`, which is required so
Godot's blocking Gradle export exits instead of waiting for a daemon.)
