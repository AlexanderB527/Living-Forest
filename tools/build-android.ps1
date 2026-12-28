[CmdletBinding()]
param(
    [string]$Godot = '',
    [switch]$CheckOnly,
    [switch]$Install
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# Prefer a project-local toolchain under .tools without changing global configuration.
foreach ($local in @(
    @('appdata', 'APPDATA'),
    @('localappdata', 'LOCALAPPDATA'),
    @('jdk', 'JAVA_HOME'),
    @('android-sdk', 'ANDROID_HOME'),
    @('android-user-home', 'ANDROID_USER_HOME'),
    @('avd', 'ANDROID_AVD_HOME'),
    @('gradle', 'GRADLE_USER_HOME')
)) {
    $localDir = Join-Path $root ".tools\$($local[0])"
    if (Test-Path -LiteralPath $localDir -PathType Container) {
        Set-Item -Path "Env:$($local[1])" -Value $localDir
    }
}
if (Test-Path -LiteralPath (Join-Path $root '.tools\android-sdk') -PathType Container) {
    Set-Item -Path 'Env:ANDROID_SDK_ROOT' -Value (Join-Path $root '.tools\android-sdk')
}
$buildDir = Join-Path $root 'build'
$apkPath = Join-Path $buildDir 'living-forest-debug.apk'
$presetName = 'Android Debug'
$packageName = 'com.livingforest.app'

function Add-Blocker {
    param($List, [string]$Message)
    [void]$List.Add($Message)
    Write-Host "BLOCKER: $Message"
}

function Invoke-NativeCapture {
    param([string]$FilePath, [string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = @(& $FilePath @Arguments 2>&1 | ForEach-Object { $_.ToString() })
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ Output = $output; ExitCode = $code }
}

function Find-Godot {
    param([string]$Explicit, [string]$ProjectRoot)
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($Explicit) { [void]$candidates.Add($Explicit) }
    if ($env:GODOT) { [void]$candidates.Add($env:GODOT) }
    $localDir = Join-Path $ProjectRoot '.tools\godot'
    if (Test-Path -LiteralPath $localDir) {
        Get-ChildItem -LiteralPath $localDir -Filter '*.exe' -File -ErrorAction SilentlyContinue |
            Sort-Object @{ Expression = { $_.Name -notmatch '_console\.exe$' } } |
            ForEach-Object { [void]$candidates.Add($_.FullName) }
    }
    foreach ($name in @('godot', 'godot4')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) { [void]$candidates.Add($cmd.Source) }
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Find-JdkJava {
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($homeVar in @($env:JAVA_HOME, $env:JDK_HOME)) {
        if ($homeVar) { [void]$candidates.Add((Join-Path $homeVar 'bin\java.exe')) }
    }
    $javaCmd = Get-Command 'java' -ErrorAction SilentlyContinue
    if ($javaCmd) { [void]$candidates.Add($javaCmd.Source) }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Find-AndroidSdk {
    param([string]$ProjectRoot)
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($sdkVar in @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)) {
        if ($sdkVar) { [void]$candidates.Add($sdkVar) }
    }
    if ($env:LOCALAPPDATA) { [void]$candidates.Add((Join-Path $env:LOCALAPPDATA 'Android\Sdk')) }
    [void]$candidates.Add((Join-Path $ProjectRoot '.tools\android-sdk'))
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

$blockers = New-Object System.Collections.Generic.List[string]

Write-Host '== Living Forest — Android environment check =='
Write-Host "Project: $root"

$godotPath = Find-Godot -Explicit $Godot -ProjectRoot $root
$godotVersion = ''
if (-not $godotPath) {
    Add-Blocker $blockers "Godot editor binary not found (use -Godot <path>, GODOT env var, .tools\godot\*.exe, or PATH)."
} else {
    try {
        $versionResult = Invoke-NativeCapture -FilePath $godotPath -Arguments @('--version')
        if ($versionResult.ExitCode -ne 0) { throw "exit code $($versionResult.ExitCode)" }
        $godotVersion = ($versionResult.Output | Select-Object -First 1).Trim()
        if (-not $godotVersion) { throw 'empty version output' }
        Write-Host "Godot: $godotPath ($godotVersion)"
    } catch {
        Add-Blocker $blockers "Godot failed to run --version: $($_.Exception.Message)"
    }
}

$javaPath = Find-JdkJava
if (-not $javaPath) {
    Add-Blocker $blockers 'JDK not found (JAVA_HOME/JDK_HOME or java in PATH; OpenJDK 17 recommended).'
} else {
    try {
        $javaResult = Invoke-NativeCapture -FilePath $javaPath -Arguments @('--version')
        $javaVersion = ($javaResult.Output | Select-Object -First 1).Trim()
        if ($javaResult.ExitCode -ne 0 -or -not $javaVersion) { throw 'version check failed' }
        Write-Host "Java: $javaPath ($javaVersion)"
    } catch {
        Write-Host "Java: $javaPath (version check failed)"
    }
}

$sdkPath = Find-AndroidSdk -ProjectRoot $root
$adbPath = $null
$devices = @()
if (-not $sdkPath) {
    Add-Blocker $blockers 'Android SDK not found (ANDROID_HOME, ANDROID_SDK_ROOT, %LOCALAPPDATA%\Android\Sdk, or .tools\android-sdk).'
} else {
    Write-Host "Android SDK: $sdkPath"
    $adbCandidate = Join-Path $sdkPath 'platform-tools\adb.exe'
    if (Test-Path -LiteralPath $adbCandidate -PathType Leaf) {
        $adbPath = $adbCandidate
    } else {
        $adbCmd = Get-Command 'adb' -ErrorAction SilentlyContinue
        if ($adbCmd) { $adbPath = $adbCmd.Source }
    }
    if (-not $adbPath) {
        Add-Blocker $blockers 'adb not found in Android SDK platform-tools or PATH.'
    } else {
        $adbResult = Invoke-NativeCapture -FilePath $adbPath -Arguments @('version')
        $adbVersion = ($adbResult.Output | Select-Object -First 1).Trim()
        Write-Host "adb: $adbPath ($adbVersion)"
    }
    $buildToolsDir = Join-Path $sdkPath 'build-tools'
    if (Test-Path -LiteralPath $buildToolsDir -PathType Container) {
        $buildTools = @(Get-ChildItem -LiteralPath $buildToolsDir -Directory | Select-Object -ExpandProperty Name)
        if ($buildTools.Count -eq 0) {
            Add-Blocker $blockers 'Android SDK build-tools directory is empty.'
        } else {
            Write-Host "Build-tools: $($buildTools -join ', ')"
        }
    } else {
        Add-Blocker $blockers 'Android SDK build-tools not found.'
    }
    $platformsDir = Join-Path $sdkPath 'platforms'
    if (Test-Path -LiteralPath $platformsDir -PathType Container) {
        $platforms = @(Get-ChildItem -LiteralPath $platformsDir -Directory | Select-Object -ExpandProperty Name)
        Write-Host "Platforms: $(if ($platforms.Count -gt 0) { $platforms -join ', ' } else { '(none)' })"
    }
    if ($adbPath) {
        try {
            [void](Invoke-NativeCapture -FilePath $adbPath -Arguments @('start-server'))
            $devices = @()
            for ($attempt = 0; $attempt -lt 20; $attempt++) {
                $deviceResult = Invoke-NativeCapture -FilePath $adbPath -Arguments @('devices')
                $deviceLines = @($deviceResult.Output)
                $devices = @($deviceLines | ForEach-Object {
                    $line = $_.Trim()
                    if ($line -match '^(\S+)\s+device$') { $Matches[1] }
                })
                if ($devices.Count -gt 0) { break }
                if (-not ($deviceLines | Where-Object { $_.Trim() -match '\soffline$' })) { break }
                Start-Sleep -Milliseconds 500
            }
        } catch {
            Write-Host 'adb devices check failed.'
        }
        if ($devices.Count -gt 0) {
            Write-Host "Android devices online: $($devices -join ', ')"
        } else {
            Write-Host 'Android devices online: none (runtime verification unavailable).'
        }
    }
}

if ($godotVersion) {
    $templateVersion = $godotVersion -replace '\.official.*$', ''
    $templateDir = $null
    if ($env:APPDATA) {
        $templateDir = Join-Path $env:APPDATA "Godot\export_templates\$templateVersion"
    }
    $debugTemplate = if ($templateDir) { Join-Path $templateDir 'android_debug.apk' } else { '' }
    if ($debugTemplate -and (Test-Path -LiteralPath $debugTemplate -PathType Leaf)) {
        Write-Host "Android debug export template: $debugTemplate"
    } else {
        Add-Blocker $blockers "Android debug export template not found for $templateVersion in %APPDATA%\Godot\export_templates."
    }
}

if ($blockers.Count -gt 0) {
    Write-Host ''
    Write-Host "Environment check: BLOCKED ($($blockers.Count) blocker(s))."
    if ($CheckOnly) { exit 1 }
    Write-Host 'Fix the blockers above, or see docs/ANDROID_EXPORT.md.'
    exit 1
}

if ($CheckOnly) {
    Write-Host ''
    Write-Host 'Environment check: OK.'
    exit 0
}

Write-Host ''
Write-Host '== Headless smoke test =='
& $godotPath --headless --path $root --script res://tests/smoke_test.gd
if ($LASTEXITCODE -ne 0) {
    throw "Smoke test failed with exit code $LASTEXITCODE."
}

Write-Host ''
Write-Host '== Export Android debug APK =='
New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
if (Test-Path -LiteralPath $apkPath) {
    Remove-Item -LiteralPath $apkPath -Force
}
& $godotPath --headless --path $root --export-debug $presetName $apkPath
if ($LASTEXITCODE -ne 0) {
    throw "Godot export failed with exit code $LASTEXITCODE."
}
if (-not (Test-Path -LiteralPath $apkPath -PathType Leaf)) {
    throw "Export reported success but APK was not created: $apkPath"
}
$apk = Get-Item -LiteralPath $apkPath
if ($apk.Length -le 0) {
    throw "Exported APK is empty: $apkPath"
}
$sha256 = (Get-FileHash -LiteralPath $apkPath -Algorithm SHA256).Hash
Write-Host "APK: $apkPath"
Write-Host "APK size: $($apk.Length) bytes"
Write-Host "SHA-256: $sha256"

if ($Install) {
    if ($devices.Count -eq 0) {
        throw 'No online Android device/emulator for -Install.'
    }
    if ($devices.Count -gt 1) {
        throw "Multiple devices connected ($($devices -join ', ')). Disconnect extras or install manually with adb -s."
    }
    Write-Host ''
    Write-Host "== Install and launch on $($devices[0]) =="
    # Godot export stops adb; restart it and wait for the device to come back online.
    [void](Invoke-NativeCapture -FilePath $adbPath -Arguments @('start-server'))
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        $stateResult = Invoke-NativeCapture -FilePath $adbPath -Arguments @('-s', $devices[0], 'get-state')
        if (($stateResult.Output -join ' ').Trim() -eq 'device') { $ready = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) {
        throw "Android device $($devices[0]) is not online for -Install."
    }
    & $adbPath -s $devices[0] install -r $apkPath
    if ($LASTEXITCODE -ne 0) {
        throw "adb install failed with exit code $LASTEXITCODE."
    }
    & $adbPath -s $devices[0] shell monkey -p $packageName -c android.intent.category.LAUNCHER 1
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to launch $packageName with exit code $LASTEXITCODE."
    }
    Write-Host "Launched $packageName on $($devices[0])."
}
