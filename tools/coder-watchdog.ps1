# T-190: coder-loop watchdog wrapper (Windows). The logic is tools/coder_watchdog.luau + tests/Watchdog.luau.
# Every 2 min, for each lane with a heartbeat on this computer (.cache/heartbeat-<lane> in its clone): restart a dead or
# stale loop (max 3 an hour), kill a claude call stuck over 60 min, alert (coord/HUMAN.md line + toast) on the same
# failure 5 times in a row or the restart cap. No restarts while coord/STOP exists or the lane moved to another computer.
#
#   powershell -File tools\coder-watchdog.ps1 -Detach   (the launchers) starts it in its own minimized window, outside
#                                                       the caller's job object (WMI, like tools\rojo-ensure.ps1), then returns
#   powershell -File tools\coder-watchdog.ps1           runs it in this window (Ctrl+C or close the window to stop)
#   powershell -File tools\coder-watchdog.ps1 -Once -Dry   one tick that only prints what it would do
# Log: logs\coder-watchdog.log. One per clone: a second one exits while the first one's lock is fresh.
param(
    [switch]$Detach,
    [switch]$Once,
    [switch]$Dry
)
$repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $repo

if ($Detach) {
    $lock = Join-Path $repo ".cache\coder-watchdog.lock"
    if (Test-Path $lock) {
        $t = 0; [void][long]::TryParse((Get-Content $lock -Raw).Trim(), [ref]$t)
        if ([DateTimeOffset]::Now.ToUnixTimeSeconds() - $t -lt 270) { Write-Host "Coder watchdog already running."; exit 0 }
    }
    $script = Join-Path $repo "tools\coder-watchdog.ps1"
    $cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`""
    try {
        $startup = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]7 }  # SW_SHOWMINNOACTIVE
        $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine = $cmd; CurrentDirectory = $repo; ProcessStartupInformation = $startup
        }
        if ($res.ReturnValue -eq 0) { Write-Host "Started the coder watchdog (PID $($res.ProcessId), detached)."; exit 0 }
        Write-Host "Win32_Process.Create returned $($res.ReturnValue)."
    } catch {
        Write-Host "WMI start failed: $($_.Exception.Message)"
    }
    Start-Process powershell -WindowStyle Minimized -WorkingDirectory $repo -ArgumentList @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$script`""
    )
    Write-Host "Started the coder watchdog with Start-Process (fallback)."
    exit 0
}

$a = @()
if ($Dry) { $a += "--dry" }
if ($Once) {
    & lune run tools/coder_watchdog once @a
    exit $LASTEXITCODE
}
$host.UI.RawUI.WindowTitle = "Project NET - coder watchdog (leave open)"
# Keep the PC awake while it runs: loops it restarts don't run under a launcher that would do it.
Add-Type -Namespace Win32 -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
[void][Win32.Power]::SetThreadExecutionState([uint32]"0x80000001")  # ES_CONTINUOUS | ES_SYSTEM_REQUIRED
& lune run tools/coder_watchdog run @a
exit $LASTEXITCODE
