# Registers (or updates) the daily residential fp-crawler task for the CURRENT
# user. It runs only when the user is logged on, because the Cloudflare step
# needs a visible browser window. Re-runnable: -Force replaces the task.

$ErrorActionPreference = "Stop"
$tools = $PSScriptRoot
$wrapper = Join-Path $tools "run-local-update.ps1"
if (-not (Test-Path $wrapper)) { throw "Wrapper non trovato: $wrapper" }

$taskName = "FP-Crawler Local Catalog Update"

$action = New-ScheduledTaskAction `
  -Execute "powershell.exe" `
  -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$wrapper`"" `
  -WorkingDirectory (Split-Path -Parent $tools)

# 20:45 ora locale (Roma): le chart giornaliere FP sono pronte dal mattino.
$trigger = New-ScheduledTaskTrigger -Daily -At "20:45"

$settings = New-ScheduledTaskSettingsSet `
  -StartWhenAvailable `
  -DontStopOnIdleEnd `
  -AllowStartIfOnBatteries `
  -DontStopIfGoingOnBatteries `
  -ExecutionTimeLimit (New-TimeSpan -Minutes 75) `
  -MultipleInstances IgnoreNew `
  -RestartCount 1 `
  -RestartInterval (New-TimeSpan -Minutes 20)

Register-ScheduledTask `
  -TaskName $taskName `
  -Action $action `
  -Trigger $trigger `
  -Settings $settings `
  -Description "Aggiorna i cataloghi FlixPatrol via IP residenziale con cookie Cloudflare e pubblica sul fork Eful97/fp-crawler." `
  -Force | Out-Null

Write-Host "Attivita' registrata: $taskName (ogni giorno 20:45, recupero alla prima occasione)."
Get-ScheduledTask -TaskName $taskName | Select-Object TaskName, State | Format-List
