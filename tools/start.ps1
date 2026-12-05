# One-click launcher: updates the repo, starts Rojo, opens Studio, keeps the PC awake, runs the Coder loop.
# Started by "Start ProjectNET.bat" (double-click). Safe to run again: it keeps a healthy Rojo (so Studio stays
# connected) and does not start a second Coder loop.
Set-Location (Join-Path $PSScriptRoot "..")
$repo = (Get-Location).Path
$RojoUrl = "http://127.0.0.1:34872/api/rojo"  # first call the Rojo 7.7 Studio plugin makes when connecting.
# 127.0.0.1, not localhost: Windows PowerShell tries ::1 first and times out, Rojo listens on IPv4 only.
$LockFile = Join-Path $repo "coord\coder\loop.lock"

Write-Host "== Project NET launcher ==" -ForegroundColor Cyan

# 1. Latest code + scripts
git pull --rebase --autostash

# 1b. T-121: this computer now runs lane A (coord/hosts/A); wait for the other computer's A loop to hand over, then
#     apply its WIP branch if this clone is clean.
. (Join-Path $PSScriptRoot "lane-host.ps1")
$prevHost = Set-LaneHost "A"
if ($script:LaneStop) {   # R-118: never start the loop when the lane move did not safely reach origin/main
    Write-Host "Launcher stopped (see the red line above). Nothing was started." -ForegroundColor Red
    exit 1
}
Wait-LaneHandover "A" $prevHost
Import-LaneWip "A"

# 2. Rojo server (port 34872) in its own minimized window.
#    A Rojo that answers is kept: restarting it drops Studio's connection and the plugin does not reconnect by itself.
function Test-Rojo {
    try {
        $r = Invoke-WebRequest -Uri $RojoUrl -UseBasicParsing -TimeoutSec 2
        return $r.StatusCode -eq 200
    } catch {
        return $false
    }
}
#    Rojo runs under tools\rojo-keepalive.ps1 (T-050): restarted on exit, output logged to logs\rojo.log.
#    The keepalive adopts (watches, never restarts) a Rojo that already answers.
$KeepaliveLock = Join-Path $repo "logs\rojo-keepalive.lock"
function Test-Keepalive {
    if (-not (Test-Path $KeepaliveLock)) { return $false }
    $kPid = 0
    [void][int]::TryParse((Get-Content $KeepaliveLock -Raw).Trim(), [ref]$kPid)
    $p = Get-Process -Id $kPid -ErrorAction SilentlyContinue
    return [bool]($p -and $p.Name -in @("powershell", "pwsh"))
}
if (Test-Rojo) {
    Write-Host "Rojo already running - keeping it (Studio stays connected)." -ForegroundColor Green
} elseif (-not (Test-Keepalive)) {
    # Only when nothing supervises Rojo: a rojo.exe that doesn't answer would hold the port.
    $stale = Get-Process -Name "rojo" -ErrorAction SilentlyContinue
    if ($stale) {
        Write-Host "Stopping stale Rojo process(es) that don't answer: $($stale.Id -join ', ')"
        $stale | Stop-Process -Force
        Start-Sleep -Seconds 2
    }
}
& (Join-Path $PSScriptRoot "rojo-ensure.ps1")

# Another Coder loop already running? Then this window only checked Rojo.
if (Test-Path $LockFile) {
    $lockPid = 0
    [void][int]::TryParse((Get-Content $LockFile -Raw).Trim(), [ref]$lockPid)
    $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
    if ($proc -and $proc.Name -in @("powershell", "pwsh")) {
        Write-Host "Another Coder loop is already running (PID $lockPid) - not starting a second one." -ForegroundColor Yellow
        exit 0
    }
}

# 3. Roblox Studio with the project place. OneDrive often backs up Documents, so look there first.
$candidates = @(
    (Join-Path ([Environment]::GetFolderPath('MyDocuments')) "ProjectNET.rbxl"),
    (Join-Path $env:USERPROFILE "Documents\ProjectNET.rbxl")
) | Select-Object -Unique
$place = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (Get-Process -Name "RobloxStudioBeta" -ErrorAction SilentlyContinue) {
    Write-Host "Studio already open."
} elseif ($place) {
    Write-Host "Opening Studio ($place)..."
    Start-Process $place
} else {
    Write-Host "Place file not found at: $($candidates -join ' or ') - open Studio yourself." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "ONE CLICK NEEDED (only if Studio isn't connected yet): when Studio has loaded, click Rojo -> Connect (Plugins tab)." -ForegroundColor Yellow
Write-Host "The loop starts in 60 seconds (it works on non-Studio tasks if you're not connected yet)."
Start-Sleep -Seconds 60

# 4. Keep the PC awake while the loop runs (no power-setting changes; ends when this window closes).
#    Closing the laptop lid can still sleep it - keep the lid open.
Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[void][Win32.Power]::SetThreadExecutionState([uint32]"0x80000001")  # ES_CONTINUOUS | ES_SYSTEM_REQUIRED

# 4b. T-190: the coder watchdog (one per computer, detached; restarts a dead / stuck loop of any lane started here).
& (Join-Path $PSScriptRoot "coder-watchdog.ps1") -Detach

# 5. The Coder loop (runs in this window). Ctrl+C to stop.
& (Join-Path $PSScriptRoot "coder-loop.ps1") -Lane A   # Coder B: "Start ProjectNET B.bat" (tools\start-b.ps1)
