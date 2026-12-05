# Coder B / Coder C launcher (T-074, T-105; PROTOCOL.md "Two Coders" / "Third Coder").
# Started by "Start ProjectNET B.bat" (-Lane B) or "Start ProjectNET C.bat" (-Lane C).
# Makes / updates the lane's own clone ..\project-net-<lane> and runs that lane's Coder loop in it.
# Coders B and C never touch Studio or Rojo: this script does NOT start Rojo, the keepalive or Studio.
param(
    [ValidateSet("B", "C")][string]$Lane = "B",
    [string]$CloneDir = "",          # default: <parent of this repo>\project-net-<lane lower>
    [switch]$SetupOnly               # clone / update + rokit install, then exit (no loop)
)
$repoA = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$parent = Split-Path $repoA -Parent
$laneLower = $Lane.ToLower()
if (-not $CloneDir) { $CloneDir = Join-Path $parent "project-net-$laneLower" }
$host.UI.RawUI.WindowTitle = "Project NET - Coder $Lane (leave open)"
Write-Host "== Project NET - Coder $Lane launcher ==" -ForegroundColor Cyan

# The same identity Coder A's commits use (no global git config on this PC).
$GitName  = "Claude Coder"
$GitEmail = "noreply@anthropic.com"

if (-not (Test-Path (Join-Path $CloneDir ".git"))) {
    $remote = (git -C $repoA remote get-url origin | Out-String).Trim()
    if (-not $remote) { Write-Host "No origin remote in $repoA - cannot clone." -ForegroundColor Red; exit 1 }
    Write-Host "Cloning $remote -> $CloneDir"
    git clone --branch main $remote $CloneDir
    if ($LASTEXITCODE -ne 0) { Write-Host "git clone failed." -ForegroundColor Red; exit 1 }
}
git -C $CloneDir config user.name  $GitName
git -C $CloneDir config user.email $GitEmail

# .simhost (the sim VM, gitignored; allow_start comes with it): Coder C gets a copy of B's if it has none.
if ($Lane -eq "C") {
    $simB = Join-Path (Join-Path $parent "project-net-b") ".simhost"
    $simC = Join-Path $CloneDir ".simhost"
    if ((Test-Path $simB) -and -not (Test-Path $simC)) {
        Copy-Item $simB $simC
        Write-Host "Copied .simhost from project-net-b."
    }
}

Set-Location $CloneDir
git pull --rebase --autostash

# T-121: this computer now runs the lane (coord/hosts/<lane>); wait for the other computer's loop to hand over, then
# apply its WIP branch if this clone is clean.
. (Join-Path $CloneDir "tools\lane-host.ps1")
$prevHost = Set-LaneHost $Lane
if ($script:LaneStop) {   # R-118: never start the loop when the lane move did not safely reach origin/main
    Write-Host "Launcher stopped (see the red line above). Nothing was started." -ForegroundColor Red
    exit 1
}
Wait-LaneHandover $Lane $prevHost
Import-LaneWip $Lane
Write-Host "rokit install (tools for the checks)..."
rokit install 2>&1 | Out-Host   # tools are already trusted on this PC (rokit trust is per user)

if ($SetupOnly) { Write-Host "Setup done ($CloneDir)."; exit 0 }

# Keep the PC awake while the loop runs (same as start.ps1; ends when this window closes).
Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[void][Win32.Power]::SetThreadExecutionState([uint32]"0x80000001")  # ES_CONTINUOUS | ES_SYSTEM_REQUIRED

# T-190: the coder watchdog (one per computer, detached; restarts a dead / stuck loop of any lane started here).
& (Join-Path $PSScriptRoot "coder-watchdog.ps1") -Detach

# The loop from the lane's own clone: its own lock (coord\coder\loop-<lane>.lock), log (loop-<lane>.log) and window title.
& (Join-Path $CloneDir "tools\coder-loop.ps1") -Lane $Lane
