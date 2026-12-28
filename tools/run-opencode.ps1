param(
  [Parameter(Mandatory=$true)][string]$Model,
  [string]$Task = 'tasks/001-foundation.md',
  [switch]$AllowOpenAI
)
$ErrorActionPreference = 'Stop'
if ($Model -notmatch '^[a-zA-Z0-9._-]+/[a-zA-Z0-9._:/-]+(#[-a-zA-Z0-9._]+)?$' -or $Model -eq 'PROVIDER/MODEL') { throw 'Specify an exact provider/model ID.' }
if ($Model -match '^(openai|openai-codex|codex)/' -and -not $AllowOpenAI) { throw 'OpenAI can consume Plus or API budget. Explicit approval required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$taskFile = (Resolve-Path (Join-Path $root $Task)).Path
if (-not $taskFile.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetExtension($taskFile) -ne '.md') { throw 'Task must be a Markdown file inside project.' }
$prompt = Get-Content -LiteralPath $taskFile -Raw -Encoding UTF8
$logDir = Join-Path $root 'reports'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir ('opencode-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8) + '.log')
Push-Location $root
try {
  & opencode run --pure --dir $root --model $Model --format json $prompt 2>&1 | Tee-Object -FilePath $log
  $code = $LASTEXITCODE
  Write-Host "Exit: $code; log: $log"
  if ($code -ne 0) { throw "OpenCode failed with exit code $code. Inspect log; do not retry using a different paid model automatically." }
} finally { Pop-Location }
