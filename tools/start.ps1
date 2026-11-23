# One-click launcher: updates the repo, starts Rojo, opens Studio, keeps the PC awake, runs the Coder loop.
# Started by "Start ProjectNET.bat" (double-click). Safe to run again: it skips anything already running.
Set-Location (Join-Path $PSScriptRoot "..")
$repo  = (Get-Location).Path
$place = Join-Path $env:USERPROFILE "Documents\ProjectNET.rbxl"

Write-Host "== Project NET launcher ==" -ForegroundColor Cyan

# 1. Latest code + scripts
git pull --rebase --autostash

# 2. Rojo server (port 34872) in its own minimized window
if (Get-NetTCPConnection -LocalPort 34872 -State Listen -ErrorAction SilentlyContinue) {
    Write-Host "Rojo already running."
} else {
    Write-Host "Starting Rojo..."
    Start-Process powershell -WindowStyle Minimized -ArgumentList @(
        "-NoExit", "-Command", "Set-Location '$repo'; `$host.UI.RawUI.WindowTitle = 'Rojo (leave open)'; rojo serve"
    )
}

# 3. Roblox Studio with the project place
if (Get-Process -Name "RobloxStudioBeta" -ErrorAction SilentlyContinue) {
    Write-Host "Studio already open."
} elseif (Test-Path $place) {
    Write-Host "Opening Studio..."
    Start-Process $place
} else {
    Write-Host "Place file not found at $place - open Studio yourself." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "ONE CLICK NEEDED: when Studio has loaded, click Rojo -> Connect (Plugins tab)." -ForegroundColor Yellow
Write-Host "The loop starts in 60 seconds (it works on non-Studio tasks if you're not connected yet)."
Start-Sleep -Seconds 60

# 4. Keep the PC awake while the loop runs (no power-setting changes; ends when this window closes).
#    Closing the laptop lid can still sleep it - keep the lid open.
Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[void][Win32.Power]::SetThreadExecutionState([uint32]"0x80000001")  # ES_CONTINUOUS | ES_SYSTEM_REQUIRED

# 5. The Coder loop (runs in this window). Ctrl+C to stop.
& (Join-Path $PSScriptRoot "coder-loop.ps1")
