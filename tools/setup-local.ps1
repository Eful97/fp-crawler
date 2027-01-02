# One-off local setup for the residential fp-crawler runner.
# Safe to re-run: creates the Python venv, installs the package and the
# Node cookie helper dependencies. Does NOT print or copy secrets.

$ErrorActionPreference = "Stop"
$tools = $PSScriptRoot
$repo = Split-Path -Parent $tools
Set-Location $repo

$pyLauncher = Get-Command py -ErrorAction SilentlyContinue
if (-not $pyLauncher) { throw "Python 3.11+ (py launcher) not found." }

Write-Host "== Python venv =="
if (-not (Test-Path ".venv\Scripts\python.exe")) {
  py -3.13 -m venv .venv
}
& .\.venv\Scripts\python.exe -m pip install --quiet --upgrade pip
& .\.venv\Scripts\python.exe -m pip install --quiet -e .

Write-Host "== Node helper dependencies =="
Set-Location $tools
$env:PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1"
npm install --no-audit --no-fund

Write-Host "== local.env =="
if (-not (Test-Path (Join-Path $tools "local.env"))) {
  $pictEnv = "C:\Users\lucaf\Desktop\Pictorium\.env.local"
  $key = $null
  if (Test-Path $pictEnv) {
    $match = Select-String -Path $pictEnv -Pattern "^\s*PICTORIUM_TMDB_KEY\s*=\s*(.+)\s*$" | Select-Object -First 1
    if ($match) { $key = $match.Matches[0].Groups[1].Value.Trim().Trim('"').Trim("'") }
  }
  if (-not $key) {
    Write-Host "Aggiungi manualmente TMDB_API_KEY=... in tools\local.env"
  } else {
    Set-Content -Path (Join-Path $tools "local.env") -Value ("TMDB_API_KEY=" + $key) -Encoding ascii
    Write-Host "tools/local.env creato con la TMDB key di Pictorium."
  }
}

Write-Host "Setup completato. Prova: powershell -ExecutionPolicy Bypass -File tools\run-local-update.ps1"
