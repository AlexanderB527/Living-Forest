param(
    [ValidateSet("Full", "Check", "Grant", "Revoke")]
    [string]$Action = "Full",
    [string]$Apk = "build\living-forest-debug.apk",
    [string]$Serial = "",
    [int]$WaitSeconds = 10,
    [int]$TapStartX = 0,
    [int]$TapStartY = 0,
    [switch]$SkipInstall,
    [switch]$LeaveRevoked,
    [switch]$TryRoot
)
# Headless-ish Android device check for Stage 002 F07/F10 (notifications).
# Verifies: device online, APK install, OpenGL-override launch, POST_NOTIFICATIONS
# grant/revoke behavior, app stays alive without FATAL when permission is revoked,
# alarm scheduled after starting a session, notification channel and manifest receiver.
# Does NOT wait for a 15/25-minute timer. Logs to build/android-notify-check.log.
# Exit codes: 0 = all PASS, 1 = any FAIL, 2 = no FAIL but BLOCKED.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$pkg = "com.livingforest.app"
$activity = "$pkg/com.godot.game.GodotApp"
$perm = "android.permission.POST_NOTIFICATIONS"
$logPath = Join-Path $root "build\android-notify-check.log"
$buildDir = Join-Path $root "build"
if (-not (Test-Path -LiteralPath $buildDir)) { New-Item -ItemType Directory -Path $buildDir | Out-Null }
Set-Content -LiteralPath $logPath -Value ("=== Living Forest Android notification check ===" + [Environment]::NewLine + ("time={0} action={1} apk={2} serial={3}" -f (Get-Date -Format "s"), $Action, $Apk, $Serial)) -Encoding UTF8

$script:results = @()
$script:lastAdbExit = 0
$script:serial = $Serial
$script:adb = $null

function Write-Log([string]$text) {
    for ($try = 0; $try -lt 10; $try++) {
        try {
            [System.IO.File]::AppendAllText($logPath, $text + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
            break
        } catch {
            if ($try -eq 9) { throw }
            Start-Sleep -Milliseconds 150
        }
    }
    Write-Host $text
}

function Add-Result([string]$id, [string]$status, [string]$detail) {
    $script:results += [pscustomobject]@{ Id = $id; Status = $status; Detail = $detail }
    Write-Log ("{0} | {1} | {2}" -f $status, $id, $detail)
}

function Invoke-AdbRaw([string[]]$AdbArgs) {
    # Native stderr must not become a terminating error under ErrorActionPreference=Stop.
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = @(& $script:adb @AdbArgs 2>&1 | ForEach-Object { "$_" })
        $script:lastAdbExit = $LASTEXITCODE
        return $out
    } finally {
        $ErrorActionPreference = $old
    }
}

function Invoke-Adb([string[]]$AdbArgs) {
    return Invoke-AdbRaw (@("-s", $script:serial) + $AdbArgs)
}

function Finish-Check {
    $pass = @($script:results | Where-Object { $_.Status -eq "PASS" }).Count
    $fail = @($script:results | Where-Object { $_.Status -eq "FAIL" }).Count
    $blocked = @($script:results | Where-Object { $_.Status -eq "BLOCKED" }).Count
    Write-Log ("SUMMARY: {0} PASS, {1} FAIL, {2} BLOCKED, {3} TOTAL" -f $pass, $fail, $blocked, $script:results.Count)
    Write-Log ("LOG: {0}" -f $logPath)
    if ($fail -gt 0) { exit 1 }
    if ($blocked -gt 0) { exit 2 }
    exit 0
}

function Find-Adb {
    $candidate = Join-Path $root ".tools\android-sdk\platform-tools\adb.exe"
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    $cmd = Get-Command "adb" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Resolve-Device {
    $null = Invoke-AdbRaw @("start-server")
    $devLines = @(Invoke-AdbRaw @("devices"))
    foreach ($line in $devLines) { Write-Log ("adb devices: " + $line) }
    $online = @()
    foreach ($line in $devLines) {
        if ($line.Trim() -match "^(\S+)\s+device$") { $online += $Matches[1] }
    }
    if ($script:serial -ne "") {
        if ($online -contains $script:serial) { return $true }
        Write-Log ("Requested serial '{0}' is not online." -f $script:serial)
        return $false
    }
    if ($online.Count -eq 0) { return $false }
    $script:serial = $online[0]
    if ($online.Count -gt 1) { Write-Log ("Multiple devices online ({0}); using first." -f ($online -join ", ")) }
    Write-Log ("Using device: {0}" -f $script:serial)
    return $true
}

function Invoke-Shell([string]$cmd) {
    return @(Invoke-Adb @("shell", $cmd))
}

function Test-PackageInstalled {
    $path = @(Invoke-Shell ("pm path " + $pkg))
    return (@($path | Where-Object { $_ -match "^package:" }).Count -gt 0)
}

function Get-PermissionState {
    $dump = @(Invoke-Shell ("dumpsys package " + $pkg))
    foreach ($line in $dump) {
        if ($line -match "POST_NOTIFICATIONS:\s+granted=(true|false)") {
            if ($Matches[1] -eq "true") { return "granted" }
            return "denied"
        }
    }
    return "unknown"
}

function Set-Permission([string]$mode) {
    $arg = if ($mode -eq "grant") { "grant" } else { "revoke" }
    $out = @(Invoke-Shell ("pm " + $arg + " " + $pkg + " " + $perm))
    foreach ($line in $out) { if ($line.Trim() -ne "") { Write-Log ("pm {0}: {1}" -f $arg, $line) } }
    return ($script:lastAdbExit -eq 0)
}

function Get-Pid {
    $out = @(Invoke-Shell ("pidof " + $pkg))
    foreach ($line in $out) {
        $t = $line.Trim()
        if ($t -match "^\d+(\s+\d+)*$") { return ($t -split "\s+")[0] }
    }
    return ""
}

function Get-FocusLines {
    $win = @(Invoke-Shell 'dumpsys window' | Where-Object { $_ -match 'mCurrentFocus|mFocusedApp' })
    $act = @(Invoke-Shell 'dumpsys activity activities' | Where-Object { $_ -match 'topResumedActivity|mResumedActivity' })
    return @($win + $act | Where-Object { $_.Trim() -ne "" })
}

function Test-AppFocused {
    $lines = @(Get-FocusLines)
    foreach ($l in $lines) { if ($l -match [regex]::Escape($pkg)) { return $true } }
    return $false
}

function Wait-AppReady {
    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline) {
        $lines = @(Invoke-Adb @("logcat", "-d", "-v", "brief"))
        foreach ($l in $lines) {
            if ($l -match "OnGodotMainLoopStarted") { return $true }
        }
        Start-Sleep -Milliseconds 750
    }
    return $false
}

function Start-App {
    $out = @(Invoke-Adb @("shell", "am", "start", "-n", $activity, "--esa", "command_line_params", "--rendering-method,gl_compatibility,--rendering-driver,opengl3"))
    foreach ($line in $out) { if ($line.Trim() -ne "") { Write-Log ("am start: " + $line.Trim()) } }
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 750
        if ((Get-Pid) -ne "" -and (Test-AppFocused)) { break }
    }
    $ready = Wait-AppReady
    Write-Log ("Godot main loop ready: " + $ready)
    if ($ready) { Start-Sleep -Seconds 2 }
}

function Save-Screenshot([string]$name) {
    $remote = "/sdcard/lf_" + $name + ".png"
    $local = Join-Path $buildDir ("android-notify-" + $name + ".png")
    $null = Invoke-Shell ("screencap -p " + $remote)
    $pull = @(Invoke-AdbRaw @("-s", $script:serial, "pull", $remote, $local))
    foreach ($line in $pull) { Write-Log ("screenshot: " + $line) }
    $null = Invoke-Shell ("rm -f " + $remote)
    if (Test-Path -LiteralPath $local) { Write-Log ("Screenshot saved: " + $local) }
}

function Get-LogcatTail {
    $lines = @(Invoke-Adb @("logcat", "-d", "-v", "brief"))
    return @($lines)
}

function Test-LogcatCrash([string]$label) {
    $lines = @(Get-LogcatTail)
    $bad = @()
    $scriptErrors = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match "FATAL EXCEPTION|Process: $([regex]::Escape($pkg)), PID|E AndroidRuntime|ANR in $([regex]::Escape($pkg))|$([regex]::Escape($pkg)).*has died") {
            $bad += $l
        }
        if ($l -match "SCRIPT ERROR|ERROR: .*res://") {
            $scriptErrors += $l
        }
    }
    $badLog = Join-Path $buildDir ("android-notify-logcat-" + $label + ".txt")
    Set-Content -LiteralPath $badLog -Value ($lines -join [Environment]::NewLine) -Encoding UTF8
    Write-Log ("Logcat saved: " + $badLog)
    if ($bad.Count -eq 0) {
        Add-Result ("F07/F10-logcat-" + $label) "PASS" "no FATAL EXCEPTION / AndroidRuntime crash for $pkg"
    } else {
        Add-Result ("F07/F10-logcat-" + $label) "FAIL" ("crash markers: " + (($bad | Select-Object -First 3) -join " || "))
    }
    if ($scriptErrors.Count -eq 0) {
        Add-Result ("F07/F10-godot-" + $label) "PASS" "no Godot SCRIPT ERROR in logcat"
    } else {
        Add-Result ("F07/F10-godot-" + $label) "FAIL" ("SCRIPT ERROR: " + (($scriptErrors | Select-Object -First 3) -join " || "))
    }
}

function Get-AlarmEvidence {
    return @(Invoke-Shell "dumpsys alarm | grep -i livingforest" | Where-Object { $_.Trim() -ne "" })
}

function Get-NotificationLines {
    # Only real evidence about our channel/record; plain "livingforest" also matches
    # the unrelated system "AppSettings: com.livingforest.app" line.
    $lines = @(Invoke-Shell "dumpsys notification --noredact | grep -i -E 'focus_timer|FocusAlarmReceiver'" | Where-Object { $_.Trim() -ne "" -and $_ -match 'focus_timer|FocusAlarmReceiver' })
    if ($lines.Count -gt 0) { return @($lines) }
    # Channel definitions live in /data/system/notification_policy.xml (root only on emulator).
    $uidLines = @(Invoke-Shell "id -u")
    $uid = ($uidLines -join "").Trim()
    if ($uid -eq "0") {
        $xml = @(Invoke-Shell "grep -o focus_timer /data/system/notification_policy.xml 2>/dev/null | head -1" | Where-Object { $_.Trim() -ne "" })
        if ($xml.Count -gt 0) { return @("notification_policy.xml: focus_timer channel defined (root read)") }
    }
    return @()
}

function Get-ReceiverEvidence {
    $raw = @(Invoke-Shell ("dumpsys package " + $pkg))
    $recv = @()
    foreach ($l in $raw) {
        if ($l -match "(?i)FocusAlarmReceiver|com\.livingforest\.plugin\.[A-Za-z0-9_]*Receiver") { $recv += $l.Trim() }
    }
    # The scheduled alarm's PendingIntent also proves the receiver component exists.
    if ($recv.Count -eq 0) {
        foreach ($l in @(Get-AlarmEvidence)) {
            if ($l -match "(?i)FocusAlarmReceiver|com\.livingforest\.plugin") { $recv += ("alarm: " + $l.Trim()) }
        }
    }
    return @($recv)
}

function Enable-RootIfRequested {
    if (-not $TryRoot) { return }
    $uid = (@(Invoke-Shell "id -u") -join "").Trim()
    if ($uid -eq "0") { Write-Log "adb is already root."; return }
    $out = @(Invoke-AdbRaw @("-s", $script:serial, "root"))
    foreach ($line in $out) { if ($line.Trim() -ne "") { Write-Log ("adb root: " + $line.Trim()) } }
    Start-Sleep -Seconds 2
    $null = Invoke-AdbRaw @("-s", $script:serial, "wait-for-device")
    $uid2 = (@(Invoke-Shell "id -u") -join "").Trim()
    Write-Log ("adb uid after -TryRoot: " + $uid2)
}

function Get-ScreenSize {
    $out = @(Invoke-Shell "wm size")
    $w = 0; $h = 0
    foreach ($line in $out) {
        if ($line -match "(\d+)x(\d+)") { $w = [int]$Matches[1]; $h = [int]$Matches[2] }
    }
    return @($w, $h)
}

function Invoke-TapStart {
    $size = @(Get-ScreenSize)
    $w = [int]$size[0]; $h = [int]$size[1]
    if ($w -le 0 -or $h -le 0) {
        Write-Log "wm size failed; cannot tap start."
        return $false
    }
    $x = if ($TapStartX -gt 0) { $TapStartX } else { [int]($w / 2) }
    $ys = @()
    if ($TapStartY -gt 0) { $ys += $TapStartY } else { $ys += [int]($h * 0.84); $ys += [int]($h * 0.8625); $ys += [int]($h * 0.885) }
    foreach ($y in $ys) {
        Write-Log ("Trying start tap at {0},{1} (screen {2}x{3})" -f $x, $y, $w, $h)
        $null = Invoke-Shell ("input tap " + $x + " " + $y)
        Start-Sleep -Milliseconds 2000
        $alarm = @(Get-AlarmEvidence)
        if ($alarm.Count -gt 0) {
            Write-Log ("Alarm found after tap at {0},{1}" -f $x, $y)
            return $true
        }
    }
    return $false
}

function Invoke-TapStartOnce {
    $size = @(Get-ScreenSize)
    $w = [int]$size[0]; $h = [int]$size[1]
    if ($w -le 0 -or $h -le 0) {
        Write-Log "wm size failed; cannot tap start."
        return $false
    }
    $x = if ($TapStartX -gt 0) { $TapStartX } else { [int]($w / 2) }
    $y = if ($TapStartY -gt 0) { $TapStartY } else { [int]($h * 0.84) }
    Write-Log ("Single start tap at {0},{1} (screen {2}x{3}); no alarm expected without POST_NOTIFICATIONS" -f $x, $y, $w, $h)
    $null = Invoke-Shell ("input tap " + $x + " " + $y)
    Start-Sleep -Milliseconds 2500
    return $true
}

function Get-ActiveSessionEvidence {
    # Debug APK is debuggable: read state.json via run-as (Godot user:// = files/).
    $candidates = @(
        "run-as $pkg cat files/living_forest/state.json",
        "run-as $pkg cat /data/user/0/$pkg/files/living_forest/state.json"
    )
    foreach ($cmd in $candidates) {
        $out = @(Invoke-Shell $cmd)
        $text = ($out -join "`n").Trim()
        if ($text -match '"active_session"\s*:\s*\{[^}]*"status"\s*:\s*"focusing"') {
            $evidence = Join-Path $buildDir "android-notify-state-denied.json"
            Set-Content -LiteralPath $evidence -Value $text -Encoding UTF8
            Write-Log ("State evidence saved: " + $evidence)
            return $true
        }
    }
    return $false
}

function Test-SessionAlarmAndChannel([string]$label) {
    $started = Invoke-TapStart
    Save-Screenshot ($label + "-session")
    $alarm = @(Get-AlarmEvidence)
    if ($alarm.Count -gt 0) {
        Add-Result ("F07-alarm-" + $label) "PASS" (($alarm | Select-Object -First 3) -join " || ")
    } elseif (-not $started) {
        Add-Result ("F07-alarm-" + $label) "BLOCKED" "alarm not found: start tap may have missed (use -TapStartX/-TapStartY; see screenshot build/android-notify-$label-session.png)"
    } else {
        Add-Result ("F07-alarm-" + $label) "FAIL" "session start tapped but no alarm entry for livingforest in dumpsys alarm"
    }
    $notif = @(Get-NotificationLines)
    $evidence = Join-Path $buildDir ("android-notify-dump-" + $label + ".txt")
    Set-Content -LiteralPath $evidence -Value ($notif -join [Environment]::NewLine) -Encoding UTF8
    if ($notif.Count -gt 0) {
        Add-Result ("F07-channel-" + $label) "PASS" (($notif | Select-Object -First 3) -join " || ")
    } elseif (-not $started) {
        Add-Result ("F07-channel-" + $label) "BLOCKED" "session not started (tap missed); channel not created yet"
    } else {
        Add-Result ("F07-channel-" + $label) "BLOCKED" "alarm scheduled, but channel 'focus_timer' definition is not visible in dumpsys notification (no posted notification yet) and notification_policy.xml needs root; rerun with -TryRoot to verify via policy xml"
    }
}

function Test-Receiver {
    $recv = @(Get-ReceiverEvidence)
    $raw = @(Invoke-Shell ("dumpsys package " + $pkg) | Where-Object { $_ -match '(?i)receiver|livingforest' })
    $dumpFile = Join-Path $buildDir "android-notify-dump-receiver.txt"
    Set-Content -LiteralPath $dumpFile -Value ($raw -join [Environment]::NewLine) -Encoding UTF8
    if ($recv.Count -gt 0) {
        Add-Result "F07-receiver" "PASS" (($recv | Select-Object -First 3) -join " || ")
    } else {
        Add-Result "F07-receiver" "FAIL" "no notification receiver declared in dumpsys package (see $dumpFile)"
    }
}

try {
    $script:adb = Find-Adb
    if (-not $script:adb) {
        Add-Result "device" "BLOCKED" "adb not found in .tools/android-sdk/platform-tools or PATH"
        Finish-Check
    }
    Write-Log ("adb: " + $script:adb)

    if (-not (Resolve-Device)) {
        Add-Result "device" "BLOCKED" "no online Android device/emulator (adb devices empty or requested serial offline)"
        Finish-Check
    }
    Add-Result "device" "PASS" ("online: " + $script:serial)
    Enable-RootIfRequested

    $apkPath = if ([System.IO.Path]::IsPathRooted($Apk)) { $Apk } else { Join-Path $root $Apk }
    if (-not $SkipInstall) {
        if (-not (Test-Path -LiteralPath $apkPath -PathType Leaf)) {
            Add-Result "install" "BLOCKED" ("APK not found: " + $apkPath)
            Finish-Check
        }
        Write-Log ("Installing APK: " + $apkPath)
        $inst = @(Invoke-AdbRaw @("-s", $script:serial, "install", "-r", $apkPath))
        foreach ($line in $inst) { if ($line.Trim() -ne "") { Write-Log ("adb install: " + $line.Trim()) } }
        if ($script:lastAdbExit -eq 0 -and (($inst -join " ") -match "Success")) {
            Add-Result "install" "PASS" "APK installed (adb install -r)"
        } else {
            Add-Result "install" "FAIL" ("adb install failed: " + (($inst | Select-Object -First 5) -join " || "))
            Finish-Check
        }
    }

    if (-not (Test-PackageInstalled)) {
        Add-Result "package" "FAIL" ("$pkg is not installed on $($script:serial)")
        Finish-Check
    }

    if ($Action -eq "Grant" -or $Action -eq "Revoke") {
        $mode = if ($Action -eq "Grant") { "grant" } else { "revoke" }
        $ok = Set-Permission $mode
        $state = Get-PermissionState
        $expected = if ($mode -eq "grant") { "granted" } else { "denied" }
        if ($ok -and $state -eq $expected) {
            Add-Result ("permission-" + $mode) "PASS" ("POST_NOTIFICATIONS state=" + $state)
        } else {
            Add-Result ("permission-" + $mode) "FAIL" ("pm $mode ok=$ok state=$state expected=$expected")
        }
        Finish-Check
    }

    if ($Action -eq "Check") {
        $state = Get-PermissionState
        Add-Result "permission-state" "PASS" ("POST_NOTIFICATIONS state=" + $state)
        $appPid = Get-Pid
        if ($appPid -ne "") { Add-Result "pid" "PASS" ("pid=" + $appPid) } else { Add-Result "pid" "FAIL" "app process not running" }
        $focus = @(Get-FocusLines)
        $focused = Test-AppFocused
        if ($focused) { Add-Result "activity" "PASS" (($focus | Select-Object -First 2) -join " || ") } else { Add-Result "activity" "FAIL" "app is not the focused activity" }
        $alarm = @(Get-AlarmEvidence)
        if ($alarm.Count -gt 0) { Add-Result "F07-alarm" "PASS" (($alarm | Select-Object -First 3) -join " || ") } else { Add-Result "F07-alarm" "BLOCKED" "no livingforest alarm scheduled right now" }
        $notif = @(Get-NotificationLines)
        if ($notif.Count -gt 0) { Add-Result "F07-channel" "PASS" (($notif | Select-Object -First 3) -join " || ") } else { Add-Result "F07-channel" "BLOCKED" "channel focus_timer not visible without posted notification/root (use -TryRoot or Full)" }
        Test-Receiver
        Finish-Check
    }

    # --- Full check: F10/F07 on device/emulator -------------------------------------------
    # Start from clean app data so the home screen is shown and no stale session is resumed.
    $clearOut = @(Invoke-Shell ("pm clear " + $pkg))
    Write-Log ("pm clear (reset app data/permissions): " + (($clearOut | Where-Object { $_.Trim() -ne "" }) -join " "))
    $initial = Get-PermissionState
    Write-Log ("Initial POST_NOTIFICATIONS state: " + $initial)

    if ($initial -eq "unknown") {
        Add-Result "permission" "BLOCKED" "POST_NOTIFICATIONS not reported by dumpsys package (Android < 13 or permission not declared)"
    } else {
        if ($initial -ne "granted") { $null = Set-Permission "grant" }
        $state = Get-PermissionState
        if ($state -eq "granted") { Add-Result "permission-grant" "PASS" "POST_NOTIFICATIONS granted" } else { Add-Result "permission-grant" "FAIL" ("expected granted, got " + $state) }
    }

    # 1) Launch with OpenGL override, verify UI process/activity, start session, check alarm/channel.
    $null = Invoke-Adb @("logcat", "-c")
    Start-App
    $appPid = Get-Pid
    if ($appPid -ne "") { Add-Result "F07-pid" "PASS" ("pid=" + $appPid + " (opengl override launch)") } else { Add-Result "F07-pid" "FAIL" "app process not running after launch" }
    $focusLines = @(Get-FocusLines)
    if (Test-AppFocused) { Add-Result "F07-activity" "PASS" (($focusLines | Select-Object -First 2) -join " || ") } else { Add-Result "F07-activity" "FAIL" "app activity is not focused after launch (OpenGL override)" }
    Save-Screenshot "home"
    Test-LogcatCrash "launch"
    Test-SessionAlarmAndChannel "granted"
    Test-Receiver
    $pid2 = Get-Pid
    if ($pid2 -ne "") { Add-Result "F07-pid-after-start" "PASS" ("pid=" + $pid2) } else { Add-Result "F07-pid-after-start" "FAIL" "app process died after starting session" }
    Test-LogcatCrash "granted-session"

    # 2) Revoke POST_NOTIFICATIONS, cold restart, start a session: must not crash.
    if ($initial -ne "unknown") {
        $ok = Set-Permission "revoke"
        $state = Get-PermissionState
        if ($ok -and $state -eq "denied") { Add-Result "permission-revoke" "PASS" "POST_NOTIFICATIONS revoked (denied)" } else { Add-Result "permission-revoke" "FAIL" ("revoke ok=$ok state=$state") }

        $clearOut2 = @(Invoke-Shell ("pm clear " + $pkg))
        $clearOk = (($clearOut2 -join " ") -match "Success")
        $stateAfterClear = Get-PermissionState
        if ($stateAfterClear -eq "granted") { $null = Set-Permission "revoke"; $stateAfterClear = Get-PermissionState }
        if ($clearOk) { Add-Result "F10-clean-state" "PASS" ("pm clear Success; POST_NOTIFICATIONS=" + $stateAfterClear) } else { Add-Result "F10-clean-state" "FAIL" ("pm clear failed: " + (($clearOut2 | Select-Object -First 2) -join " ")) }
        $null = Invoke-Shell ("am force-stop " + $pkg)
        Start-Sleep -Seconds 1
        $null = Invoke-Adb @("logcat", "-c")
        Start-App
        $pid3 = Get-Pid
        if ($pid3 -ne "") { Add-Result "F10-pid-denied" "PASS" ("pid=" + $pid3 + " (launch with permission denied)") } else { Add-Result "F10-pid-denied" "FAIL" "app process not running after launch with permission revoked" }
        $focusLines2 = @(Get-FocusLines)
        if (Test-AppFocused) { Add-Result "F10-activity-denied" "PASS" (($focusLines2 | Select-Object -First 2) -join " || ") } else { Add-Result "F10-activity-denied" "FAIL" "app activity not focused with permission revoked" }
        $startedDenied = Invoke-TapStartOnce
        Save-Screenshot "denied-session"
        $pid4 = Get-Pid
        $deniedFocused = Test-AppFocused
        $deniedFocusLines = @(Get-FocusLines)
        if ($pid4 -ne "" -and $pid4 -eq $pid3) { Add-Result "F10-alive-after-start-denied" "PASS" ("pid=" + $pid4 + " unchanged; single start tap=" + $startedDenied) } elseif ($pid4 -ne "") { Add-Result "F10-alive-after-start-denied" "PASS" ("pid=" + $pid4 + "; single start tap=" + $startedDenied) } else { Add-Result "F10-alive-after-start-denied" "FAIL" "app process died after start tap with permission revoked" }
        $sessionConfirmed = Get-ActiveSessionEvidence
        if ($startedDenied -and $pid4 -ne "" -and ($sessionConfirmed -or $deniedFocused)) {
            if ($sessionConfirmed) {
                Add-Result "F10-denied-session-start" "PASS" "single tap at 0.84*h; app alive; state.json active_session.status=focusing via run-as (permission dialog may own focus); no alarm expected without POST_NOTIFICATIONS; evidence: build/android-notify-state-denied.json, screenshot build/android-notify-denied-session.png"
            } else {
                Add-Result "F10-denied-session-start" "PASS" "single tap at 0.84*h; app alive and focused; no alarm expected without POST_NOTIFICATIONS; evidence: screenshot build/android-notify-denied-session.png (run-as state.json not readable)"
            }
        } elseif (-not $startedDenied) {
            Add-Result "F10-denied-session-start" "BLOCKED" "wm size failed; use -TapStartX/-TapStartY (screenshot build/android-notify-denied-session.png)"
        } elseif ($pid4 -eq "") {
            Add-Result "F10-denied-session-start" "FAIL" "app process died after single start tap with permission revoked"
        } else {
            Add-Result "F10-denied-session-start" "BLOCKED" ("focus moved (e.g. permission dialog) and state.json not readable via run-as; focus=" + (($deniedFocusLines | Select-Object -First 2) -join " || ") + "; see screenshot build/android-notify-denied-session.png")
        }
        Test-LogcatCrash "denied"

        if (-not $LeaveRevoked) {
            $null = Set-Permission "grant"
            $restored = Get-PermissionState
            if ($restored -eq "granted") { Add-Result "permission-restore" "PASS" "POST_NOTIFICATIONS restored to granted" } else { Add-Result "permission-restore" "FAIL" ("restore expected granted, got " + $restored) }
        } else {
            Write-Log "Leaving POST_NOTIFICATIONS revoked (-LeaveRevoked)."
        }
    }

    Finish-Check
} catch {
    Write-Log ("EXCEPTION: " + $_.Exception.Message)
    Add-Result "script" "FAIL" ("unhandled exception: " + $_.Exception.Message)
    Finish-Check
}
