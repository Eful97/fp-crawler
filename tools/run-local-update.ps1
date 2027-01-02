# Local residential FP catalog update.
# Called by Task Scheduler (or manually). Expects:
#   tools/local.env            -> TMDB_API_KEY=... (and optional overrides)
#   .venv\                     -> Python env with the project installed
#   tools\node_modules         -> playwright-core
#
# The Cloudflare cookie is obtained at runtime by a VISIBLE Chromium window
# (about one minute), then all chart downloads use fast curl_cffi HTTP.

param([switch]$NoPublish, [switch]$SkipCookie)
$ErrorActionPreference = "Stop"
$tools = $PSScriptRoot
$repo = Split-Path -Parent $tools
Set-Location $repo

# Prevent overlapping manual click / scheduled runs in the same logon session.
$runMutex = New-Object System.Threading.Mutex($false, "FP-Crawler-Local-Update")
if (-not $runMutex.WaitOne(0)) {
  Write-Host "Un aggiornamento FP e' gia' in corso in questa sessione: attendi che finisca."
  exit 0
}

$logDir = Join-Path $tools "logs"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$logFile = Join-Path $logDir ("run-" + (Get-Date).ToString("yyyyMMdd-HHmmss") + ".log")
Start-Transcript -Path $logFile -Append | Out-Null

$updateExit = 0
try {
  Write-Host "== fp-crawler local update $(Get-Date -Format o) =="

  # 1) Local secrets / overrides (KEY=VALUE, no quotes needed).
  $envFile = Join-Path $tools "local.env"
  if (Test-Path $envFile) {
    foreach ($raw in Get-Content $envFile) {
      $line = $raw.Trim()
      if (-not $line -or $line.StartsWith("#")) { continue }
      $idx = $line.IndexOf("=")
      if ($idx -lt 1) { continue }
      $name = $line.Substring(0, $idx).Trim()
      $value = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
      Set-Item -Path ("Env:" + $name) -Value $value
    }
  }
  if (-not $env:TMDB_API_KEY -and -not $env:TMDB_ACCESS_TOKEN) {
    throw "TMDB_API_KEY mancante in tools/local.env"
  }

  # 2) Fresh Cloudflare clearance from the real headed browser, unless a
  #    previous step left a valid cookie and -SkipCookie was requested.
  $cfPath = Join-Path $tools ".cf-clearance.json"
  if ($SkipCookie -and (Test-Path $cfPath)) {
    Write-Host "== reusing existing cf_clearance (-SkipCookie) =="
  } else {
    Write-Host "== obtaining cf_clearance (browser window) =="
    node (Join-Path $tools "get-cf-clearance.mjs")
    if ($LASTEXITCODE -ne 0) { throw "Cookie solver failed ($LASTEXITCODE)" }
  }
  $cf = Get-Content $cfPath -Raw | ConvertFrom-Json
  $env:FLIXPATROL_CF_CLEARANCE = $cf.value
  $env:FLIXPATROL_USER_AGENT = $cf.ua
  $env:FLIXPATROL_TRANSPORT = "http"
  # Cookie is supplied explicitly: never launch the Scrapling solver here
  # (its browser extras are not installed in the local venv).
  $env:FLIXPATROL_SOLVE_CF = "0"
  $env:PYTHONUTF8 = "1"
  $env:PYTHONUNBUFFERED = "1"

  # 3) Update catalogs. The upstream script retains previous valid files and
  #    checkpoints every region; a non-zero exit still allows partial commits.
  Write-Host "== updating catalogs =="
  $python = Join-Path $repo ".venv\Scripts\python.exe"
  if (-not (Test-Path $python)) { throw "Python venv missing: run tools\setup-local.ps1" }
  & $python (Join-Path $repo "scripts\update_catalogs.py")
  $updateExit = $LASTEXITCODE
  Write-Host "update_catalogs exit code: $updateExit"

  # 3b) Self-heal pass: Cloudflare answers a few scattered requests with 429.
  #     The checkpoint makes a second pass fetch ONLY pending regions (old
  #     valid files are retained meanwhile). One retry is enough in practice.
  $reportPath = Join-Path $repo "exports\update\report.json"
  if (Test-Path $reportPath) {
    $report = Get-Content $reportPath -Raw | ConvertFrom-Json
    $pending = @($report.pending_regions)
    if ($pending.Count -gt 0) {
      Write-Host "== $($pending.Count) pending region(s): cooling down 75s, then retrying only those =="
      Start-Sleep -Seconds 75
      & $python (Join-Path $repo "scripts\update_catalogs.py")
      $retryExit = $LASTEXITCODE
      Write-Host "retry update_catalogs exit code: $retryExit"
      if ($retryExit -ne 0) { $updateExit = $retryExit }
    }
  }

  # 4) Publish whatever valid catalogs changed (partial success is intentional).
  if ($NoPublish) {
    Write-Host "== -NoPublish: catalogs updated on disk, commit/push skipped =="
  } else {
    Write-Host "== publishing catalogs =="
    git add -- catalogs
    git diff --cached --quiet
    if ($LASTEXITCODE -ne 0) {
      git -c user.name="Eful97" -c user.email="139616961+Eful97@users.noreply.github.com" commit -m "chore: update FP catalogs (local residential run)" | Out-Host
      git pull --rebase origin main | Out-Host
      git push origin main | Out-Host
      Write-Host "Catalogs committed and pushed."
    } else {
      Write-Host "No catalog changes to publish."
    }
  }
}
catch {
  Write-Host ("RUN ERROR: " + $_.Exception.Message)
  $updateExit = 1
}
finally {
  Stop-Transcript | Out-Null
}

exit $updateExit
