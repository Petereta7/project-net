# Runs Claude Code (the Coder) in a loop on Windows PowerShell.
# Usage (from repo root):  powershell -ExecutionPolicy Bypass -File tools\coder-loop.ps1
# Stop with Ctrl+C, or create the file coord\STOP.
#
# Dry run (tests the waits without calling claude or taking the lock), e.g. a forced error that backs off:
#   powershell -File tools\coder-loop.ps1 -DryRun -PromptFile nope.md -MaxIter 3 -WaitScale 0.05 -Log $env:TEMP\loop-dry.log
# Lanes (PROTOCOL.md "Two Coders" / "Third Coder"): -Lane A (default, Studio + Rojo), -Lane B or -Lane C
# (no Studio, no Rojo; each with its own lock / log / title).
param(
    [ValidateSet("A", "B", "C")][string]$Lane = "A",
    [string]$PromptFile = "tools\coder-prompt.md",
    [int]$MaxIter = 500,
    [string]$Log = "",                # default: coord\coder\loop.log (A) / loop-b.log (B) / loop-c.log (C)
    [double]$WaitScale = 1,   # multiplies every wait (dry runs only)
    [switch]$DryRun           # no claude call, no lock: a missing prompt -> error, otherwise IDLE
)
Set-Location (Join-Path $PSScriptRoot "..")

$WorkSleep      = 20
$IdleSleep      = 120
$ErrorSleepMin  = 120                  # error backoff: 120 -> 240 -> 480 -> 900 max, reset by WORKED / IDLE
$ErrorSleepMax  = 900
$PollEvery      = 20                   # during an idle wait: git fetch this often, wake early on a new Architect commit
if ($Lane -eq "B" -or $Lane -eq "C") {
    # B and C: the same no-Studio rules; C also stays out of the bot-brain files (PROTOCOL.md "Third Coder").
    $l = $Lane.ToLower()
    $Lock  = "coord\coder\loop-$l.lock"      # gitignored; holds the PID of the running loop
    $Title = "Project NET - Coder $Lane (leave open)"
    if (-not $Log) { $Log = "coord\coder\loop-$l.log" }
    $LaneHeader = "You are Coder ${Lane}: lane $Lane only (see coord/PROTOCOL.md 'Two Coders'); never call any mcp__Roblox_Studio tool; " +
        "never run rojo serve / tools\rojo-ensure.ps1 / the keepalive; leave Studio checks as owed (lane A). " +
        "Claim your task in coord/coder/CLAIMS.md as 'claimed by $Lane'; STATUS entries end the heading with '(Coder $Lane)'."
    if ($Lane -eq "C") {
        $LaneHeader += " Lane C rules: coord/PROTOCOL.md 'Third Coder'. Stay out of BotBrain / BotTeam / BotDriver / MatchSim " +
            "(and BotService's planner calls, tests/MatchSim) unless the task says so; if a lane C task needs a change there, ask in " +
            "coord/coder/QUESTIONS.md or leave a hook and note it for Coder B. Empty lane: take lane B's next item only if B hasn't " +
            "claimed it and it needs no Studio; never an [A] item."
    }
} else {
    $Lock  = "coord\coder\loop.lock"
    $Title = "Project NET - Coder loop (leave open)"
    if (-not $Log) { $Log = "coord\coder\loop.log" }
    $LaneHeader = "You are Coder A: lane A, plus every owed Studio check and X-### request (see coord/PROTOCOL.md 'Two Coders'). " +
        "Claim your task in coord/coder/CLAIMS.md as 'claimed by A'; STATUS entries end the heading with '(Coder A)'."
}

function Write-Log([string]$line) { Write-Host $line; Add-Content $Log $line }

# Unix time of the newest Architect commit on origin/main (0 if none / fetch failed).
function Get-ArchitectTime {
    git fetch -q origin 2>$null | Out-Null
    $t = (git log -1 --format=%ct --grep="^architect" origin/main 2>$null | Out-String).Trim()
    $n = 0; [void][long]::TryParse($t, [ref]$n); return $n
}

# Sleeps $seconds (scaled). Returns early on coord\STOP, or (when $wakeOnArchitect) when an Architect commit newer
# than $since lands on origin/main.
function Wait-Loop([string]$why, [double]$seconds, [bool]$wakeOnArchitect, [long]$since) {
    $total = [math]::Max(0, $seconds * $WaitScale)
    Write-Log "-> wait $([math]::Round($seconds)) s ($why)$(if ($WaitScale -ne 1) { " x$WaitScale" })"
    $deadline = (Get-Date).AddSeconds($total)
    $nextPoll = (Get-Date).AddSeconds($PollEvery * $WaitScale)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path "coord\STOP") { return }
        if ($wakeOnArchitect -and -not $DryRun -and (Get-Date) -ge $nextPoll) {
            $nextPoll = (Get-Date).AddSeconds($PollEvery * $WaitScale)
            if ((Get-ArchitectTime) -gt $since) { Write-Log "-> new Architect commit - skipping the rest of the wait"; return }
        }
        Start-Sleep -Milliseconds ([math]::Min(1000, [math]::Max(10, ($deadline - (Get-Date)).TotalMilliseconds)))
    }
}

# One Coder loop only: two loops would work on the same task and fight over commits.
if (-not $DryRun) {
    if (Test-Path $Lock) {
        $lockPid = 0
        [void][int]::TryParse((Get-Content $Lock -Raw).Trim(), [ref]$lockPid)
        $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
        if ($proc -and $proc.Id -ne $PID -and $proc.Name -in @("powershell", "pwsh")) {
            Write-Host "Another Coder loop is already running (PID $lockPid) - not starting a second one."
            exit 0
        }
    }
    Set-Content $Lock $PID
}

$errorStreak = 0
try {
for ($i = 1; $i -le $MaxIter; $i++) {
    $host.UI.RawUI.WindowTitle = $Title   # claude renames the window; put the name back every iteration
    if (Test-Path "coord\STOP") { Write-Host "coord\STOP found - exiting."; exit 0 }
    Write-Log "=== iteration $i  (lane $Lane)  $(Get-Date) ==="
    $iterStart = [DateTimeOffset]::Now.ToUnixTimeSeconds()

    if (-not (Test-Path $PromptFile)) {
        $out = "prompt file not found: $PromptFile"
    } elseif ($DryRun) {
        $out = "dry run (lane $Lane)`n$LaneHeader`nLOOP_RESULT: IDLE"
    } else {
        $Prompt = "$LaneHeader`n`n" + (Get-Content $PromptFile -Raw)
        $out = (& claude -p $Prompt --permission-mode auto --max-turns 250 2>&1 | Out-String)
    }
    Add-Content $Log $out
    $m = [regex]::Matches($out, "LOOP_RESULT: [A-Z]+")
    $result = if ($m.Count -gt 0) { $m[$m.Count - 1].Value } else { "" }
    if ($result) { Write-Host "-> $result" } else { Write-Host "-> no LOOP_RESULT (error or usage limit?)" }

    if (-not $result -and $out -match "max turns") {
        Write-Host "-> hit the turn limit; continuing the same task next iteration"
        $errorStreak = 0
        Wait-Loop "turn limit" $WorkSleep $false 0
        continue
    }
    if     ($result -like "*STOP*")   { exit 0 }
    elseif ($result -like "*WORKED*") { $errorStreak = 0; Wait-Loop "worked" $WorkSleep $false 0 }
    elseif ($result -like "*IDLE*")   { $errorStreak = 0; Wait-Loop "idle" $IdleSleep $true $iterStart }
    else {
        Get-Content $Log -Tail 5
        $wait = [math]::Min($ErrorSleepMax, $ErrorSleepMin * [math]::Pow(2, $errorStreak))
        $errorStreak++
        Wait-Loop "error #$errorStreak, backoff" $wait $false 0
    }
}
} finally {
    if (-not $DryRun) { Remove-Item $Lock -ErrorAction SilentlyContinue }
}
