# T-145: Windows wrapper for the Rojo serve watchdog (tools/rojo_watchdog.luau): keeps exactly one supervised
# `rojo serve` on port 34872 for this clone; never stops or restarts a Rojo that listens. Safe to run any time.
#
# Optional (the human's choice; the Coder never installs it): run it at every logon with Task Scheduler, from this clone:
#   schtasks /Create /SC ONLOGON /TN "ProjectNET Rojo watchdog" /TR "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"<clone>\tools\rojo_watchdog.ps1\""
$repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $repo
& lune run tools/rojo_watchdog
exit $LASTEXITCODE
