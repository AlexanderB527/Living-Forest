param(
    [string]$Filter = "",
    [string]$Godot = ""
)
# Headless acceptance runner wrapper (tests/stage_002/test_*.gd).
# Local .tools/ environment is applied only to this process; global settings untouched.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

foreach ($pair in @(@("APPDATA", ".tools\appdata"), @("LOCALAPPDATA", ".tools\localappdata"))) {
    $path = Join-Path $root $pair[1]
    if (Test-Path $path) { Set-Item -Path ("Env:" + $pair[0]) -Value (Resolve-Path $path).Path }
}
if (-not $Godot) {
    $candidate = Get-ChildItem (Join-Path $root ".tools\godot") -Filter "Godot_v*_console.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $candidate) {
        $candidate = Get-ChildItem (Join-Path $root ".tools\godot") -Filter "Godot_v*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if (-not $candidate) { Write-Error "Godot not found in .tools/godot; pass -Godot <path>"; exit 1 }
    $Godot = $candidate.FullName
}
$argsList = @("--headless", "--path", $root, "--script", "res://tests/harness/test_runner.gd")
if ($Filter) { $argsList += @("--", $Filter) }
& $Godot @argsList
exit $LASTEXITCODE
