# Makes sure the Rojo keepalive (tools\rojo-keepalive.ps1) is running, detached in its own minimized window.
# Used by start.ps1 and by the Coder when Rojo doesn't answer. Never stops or restarts any Rojo process.
#
# Detached means outside the caller's process tree: the process is created through WMI (Win32_Process.Create), so
# it is not in the caller's Windows job object. A Claude Code iteration shell IS in a job object, and anything it
# starts with Start-Process can be killed when the iteration ends - that is what dropped Studio's Rojo connection
# (WebSocket err 56) on 2026-11-25.
param(
    [int]$Port = 34872,
    [string]$LogDir = "",
    [string]$LockFile = ""
)

$repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ($LogDir -eq "") { $LogDir = Join-Path $repo "logs" }
if ($LockFile -eq "") { $LockFile = Join-Path $LogDir "rojo-keepalive.lock" }
$RojoUrl = "http://127.0.0.1:$Port/api/rojo"

function Test-Rojo {
    try {
        $r = Invoke-WebRequest -Uri $RojoUrl -UseBasicParsing -TimeoutSec 2
        return $r.StatusCode -eq 200
    } catch {
        return $false
    }
}

function Get-KeepalivePid {
    if (-not (Test-Path $LockFile)) { return 0 }
    $lockPid = 0
    [void][int]::TryParse((Get-Content $LockFile -Raw).Trim(), [ref]$lockPid)
    $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
    if ($proc -and $proc.Name -in @("powershell", "pwsh")) { return $lockPid }
    return 0
}

$existing = Get-KeepalivePid
if ($existing -ne 0) {
    Write-Host "Rojo keepalive already running (PID $existing)."
} else {
    $script = Join-Path $repo "tools\rojo-keepalive.ps1"
    $cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -NoExit -File `"$script`" -Port $Port -LogDir `"$LogDir`" -LockFile `"$LockFile`""
    $started = $false
    try {
        $startup = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]7 }  # SW_SHOWMINNOACTIVE
        $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine               = $cmd
            CurrentDirectory          = $repo
            ProcessStartupInformation = $startup
        }
        if ($res.ReturnValue -eq 0) {
            Write-Host "Started Rojo keepalive (PID $($res.ProcessId), detached)."
            $started = $true
        } else {
            Write-Host "Win32_Process.Create returned $($res.ReturnValue)."
        }
    } catch {
        Write-Host "WMI start failed: $($_.Exception.Message)"
    }
    if (-not $started) {
        # Fallback: a normal detached window. Fine from the launcher window, which is not in a job object.
        Start-Process powershell -WindowStyle Minimized -WorkingDirectory $repo -ArgumentList @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-NoExit", "-File", "`"$script`"",
            "-Port", "$Port", "-LogDir", "`"$LogDir`"", "-LockFile", "`"$LockFile`""
        )
        Write-Host "Started Rojo keepalive with Start-Process (fallback)."
    }
}

# Wait up to 10 s for Rojo to answer.
for ($i = 0; $i -lt 20; $i++) {
    if (Test-Rojo) {
        Write-Host "Rojo answers on port $Port."
        exit 0
    }
    Start-Sleep -Milliseconds 500
}
Write-Host "Rojo does not answer on port $Port yet - see $LogDir\rojo.log." -ForegroundColor Red
exit 1
