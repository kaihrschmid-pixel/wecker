# Richtet den Wecker unter Windows ein: Autostart bei der Anmeldung und Aufwecken aus dem Energiesparmodus.
# Aufruf in PowerShell:  powershell -ExecutionPolicy Bypass -File install-windows.ps1 -Aufwachen 06:24
param([string]$Aufwachen = "06:24")
$ErrorActionPreference = "Stop"

$pyw = (Get-Command pythonw.exe -ErrorAction SilentlyContinue).Source
if (-not $pyw) { throw "Python nicht gefunden. Installiere es von python.org und setze beim Installieren den Haken bei 'Add python.exe to PATH'." }
$py = Join-Path (Split-Path $pyw) "python.exe"
& $py -m pip install --user --quiet segno

$script = Join-Path $PSScriptRoot "wecker.py"

# 1) Wecker bei jeder Anmeldung unsichtbar im Hintergrund starten
$a = New-ScheduledTaskAction -Execute $pyw -Argument "`"$script`"" -WorkingDirectory $PSScriptRoot
$t = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0 `
     -RestartCount 99 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName "Wecker" -Action $a -Trigger $t -Settings $s -Force | Out-Null

# 2) Rechner jeden Morgen aus dem Energiesparmodus holen
$wa = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/c exit"
$wt = New-ScheduledTaskTrigger -Daily -At $Aufwachen
$ws = New-ScheduledTaskSettingsSet -WakeToRun -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName "Wecker aufwecken" -Action $wa -Trigger $wt -Settings $ws -Force | Out-Null

Start-ScheduledTask -TaskName "Wecker"
$cfg = Join-Path $env:APPDATA "Wecker"
if (-not (Test-Path "$cfg\config.json")) { Copy-Item (Join-Path $PSScriptRoot "..\config.example.json") "$cfg\config.json" }
Write-Host "Fertig. Weckzeit einstellen in: $cfg\config.json"
Write-Host "Probe-Alarm: python `"$script`" --test --autoend 60"
