# Coder B launcher (T-074, PROTOCOL.md "Two Coders"). Started by "Start ProjectNET B.bat".
# Makes / updates the second clone ..\project-net-b and runs the lane-B Coder loop in it.
# Coder B never touches Studio or Rojo: this script does NOT start Rojo, the keepalive or Studio.
param(
    [string]$CloneDir = "",          # default: <parent of this repo>\project-net-b
    [switch]$SetupOnly               # clone / update + rokit install, then exit (no loop)
)
$repoA = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $CloneDir) { $CloneDir = Join-Path (Split-Path $repoA -Parent) "project-net-b" }
$host.UI.RawUI.WindowTitle = "Project NET - Coder B (leave open)"
Write-Host "== Project NET - Coder B launcher ==" -ForegroundColor Cyan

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

Set-Location $CloneDir
git pull --rebase --autostash
Write-Host "rokit install (tools for the checks)..."
rokit install 2>&1 | Out-Host   # tools are already trusted on this PC (rokit trust is per user)

if ($SetupOnly) { Write-Host "Setup done ($CloneDir)."; exit 0 }

# Keep the PC awake while the loop runs (same as start.ps1; ends when this window closes).
Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[void][Win32.Power]::SetThreadExecutionState([uint32]"0x80000001")  # ES_CONTINUOUS | ES_SYSTEM_REQUIRED

# The loop from B's own clone: its own lock (coord\coder\loop-b.lock), log (coord\coder\loop-b.log) and window title.
& (Join-Path $CloneDir "tools\coder-loop.ps1") -Lane B
