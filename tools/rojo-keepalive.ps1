# Supervised Rojo (T-050). The ONLY way Rojo should be started for Studio.
# Runs `rojo serve` on one port in a loop: when Rojo exits, the time, exit code and last 40 output lines go to
# logs\rojo.log, then it starts again after 2 s. All Rojo output is teed to logs\rojo.log (rotated at 1 MB -> rojo.log.1).
# If a Rojo that this script didn't start already answers on the port (e.g. one from an older launcher), it is
# kept and watched; a new one is started only when the port stops answering. Never restarts a healthy Rojo.
# Single instance per lock file: a second copy exits at once.
# Start it detached with tools\rojo-ensure.ps1 (start.ps1 does), not from a shell that will close.
param(
    [int]$Port = 34872,
    [string]$LogDir = "",
    [string]$LockFile = ""
)

Set-Location (Join-Path $PSScriptRoot "..")
$repo = (Get-Location).Path
if ($LogDir -eq "") { $LogDir = Join-Path $repo "logs" }
if ($LockFile -eq "") { $LockFile = Join-Path $LogDir "rojo-keepalive.lock" }
$LogFile = Join-Path $LogDir "rojo.log"
$RojoUrl = "http://127.0.0.1:$Port/api/rojo"
$MaxLogBytes = 1MB
$TailLines = 40
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

try { $host.UI.RawUI.WindowTitle = "Rojo keepalive :$Port (leave open)" } catch { }

# --- single instance -------------------------------------------------------------------------------------------
if (Test-Path $LockFile) {
    $lockPid = 0
    [void][int]::TryParse((Get-Content $LockFile -Raw).Trim(), [ref]$lockPid)
    $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
    if ($lockPid -ne $PID -and $proc -and $proc.Name -in @("powershell", "pwsh")) {
        Write-Host "Rojo keepalive already running (PID $lockPid) - exiting."
        exit 0
    }
}
Set-Content -Path $LockFile -Value $PID

# --- logging ---------------------------------------------------------------------------------------------------
function Write-Log([string]$line) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -ge $MaxLogBytes) {
            Move-Item -Force $LogFile "$LogFile.1"
        }
        Add-Content -Path $LogFile -Value $line
    } catch {
        # Logging must never stop the supervisor.
    }
}

function Stamp { (Get-Date).ToString("yyyy-MM-dd HH:mm:ss") }

function Test-Rojo {
    try {
        $r = Invoke-WebRequest -Uri $RojoUrl -UseBasicParsing -TimeoutSec 2
        return $r.StatusCode -eq 200
    } catch {
        return $false
    }
}

Write-Log "=== $(Stamp) keepalive PID $PID started (port $Port)"

# --- supervise -------------------------------------------------------------------------------------------------
try {
    $watching = $false
    $justExited = $false
    while ($true) {
        # Right after our own Rojo exited, restart at once (the probe can take up to 2 s on Windows).
        if ((-not $justExited) -and (Test-Rojo)) {
            if (-not $watching) {
                Write-Log "=== $(Stamp) a Rojo already answers on port $Port - keeping it, watching"
                Write-Host "A Rojo already answers on port $Port - keeping it, watching."
                $watching = $true
            }
            Start-Sleep -Seconds 2
            continue
        }
        if ($watching) {
            Write-Log "=== $(Stamp) the watched Rojo stopped answering"
            $watching = $false
        }

        $justExited = $false
        Write-Log "=== $(Stamp) starting rojo serve --port $Port"
        $tail = New-Object System.Collections.Generic.Queue[string]
        & rojo serve --port $Port 2>&1 | ForEach-Object {
            $line = "$_" -replace "\x1b\[[0-9;]*m", ""  # drop ANSI colours
            Write-Host $line
            Write-Log $line
            $tail.Enqueue($line)
            while ($tail.Count -gt $TailLines) { [void]$tail.Dequeue() }
        }
        $code = $LASTEXITCODE
        # R-028: Rojo 7.7.1's change processor panics (exit 1) when a watched file is replaced by a rename
        # (rojo-rbx/rojo#1338, fix PR #1319 unmerged). Put the panic reason on one greppable line.
        $details = $tail | Where-Object { $_ -match "Details:|in file src" }
        if ($tail | Where-Object { $_ -match "Rojo crashed!" }) {
            Write-Log "=== $(Stamp) ROJO PANIC (exit $code): $(($details | ForEach-Object { $_ -replace '^\[ERROR rojo\] ', '' }) -join ' ')"
        }
        Write-Log "=== $(Stamp) rojo exited, exit code $code; last $($tail.Count) output lines:"
        foreach ($l in $tail) { Write-Log "    | $l" }
        Write-Host "Rojo exited (code $code) - restarting in 2 s. See $LogFile."
        Start-Sleep -Seconds 2
        $justExited = $true
        continue
    }
} finally {
    Write-Log "=== $(Stamp) keepalive PID $PID stopping"
    $held = 0
    if (Test-Path $LockFile) { [void][int]::TryParse((Get-Content $LockFile -Raw).Trim(), [ref]$held) }
    if ($held -eq $PID) { Remove-Item $LockFile -ErrorAction SilentlyContinue }
}
