# Runs Claude Code (the Coder) in a loop on Windows PowerShell.
# Usage (from repo root):  powershell -ExecutionPolicy Bypass -File tools\coder-loop.ps1
# Stop with Ctrl+C, or create the file coord\STOP.
#
# Dry run (tests the waits without calling claude or taking the lock), e.g. a forced error that backs off:
#   powershell -File tools\coder-loop.ps1 -DryRun -PromptFile nope.md -MaxIter 3 -WaitScale 0.05 -Log $env:TEMP\loop-dry.log
# Lanes (PROTOCOL.md "Two Coders" / "Third Coder"): -Lane A (default, Studio + Rojo), -Lane B or -Lane C
# (no Studio, no Rojo; each with its own lock / log / title).
# T-121: every 60 s (and at each iteration start) the loop reads origin/main:coord/hosts/<lane>. If it names another
# computer, it stops claude, pushes its WIP to wip/<lane>-<this computer>, releases the claim and exits
# (tools\lane-host.ps1). -NoHostWatch turns that off.
param(
    [ValidateSet("A", "B", "C")][string]$Lane = "A",
    [string]$PromptFile = "tools\coder-prompt.md",
    [int]$MaxIter = 500,
    [string]$Log = "",                # default: coord\coder\loop.log (A) / loop-b.log (B) / loop-c.log (C)
    [double]$WaitScale = 1,   # multiplies every wait (dry runs only)
    [switch]$DryRun,          # no claude call, no lock: a missing prompt -> error, otherwise IDLE
    [switch]$NoHostWatch      # T-121: don't watch coord/hosts/<lane> (dry runs never watch)
)
Set-Location (Join-Path $PSScriptRoot "..")
. (Join-Path $PSScriptRoot "lane-host.ps1")
$HostEvery      = 60                   # T-121: seconds between coord/hosts/<lane> checks
$script:NextHostCheck = [datetime]::MinValue
$script:MovedTo = ""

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
        "Claim your task in coord/coder/CLAIMS-$Lane.md as 'claimed by $Lane'; report in coord/coder/STATUS-$Lane.md (in the code commit), headings end with '(Coder $Lane)'."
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
        "Claim your task in coord/coder/CLAIMS-A.md as 'claimed by A'; report in coord/coder/STATUS-A.md (in the code commit), headings end with '(Coder A)'."
}

function Write-Log([string]$line) { Write-Host $line; Add-Content $Log $line }

# T-121: true when origin/main's coord/hosts/<lane> names another computer (sets $script:MovedTo). Checks at most
# every $HostEvery s unless $force.
function Test-HostMove([bool]$force) {
    if ($DryRun -or $NoHostWatch) { return $false }
    if ($script:MovedTo) { return $true }
    if (-not $force -and (Get-Date) -lt $script:NextHostCheck) { return $false }
    $script:NextHostCheck = (Get-Date).AddSeconds($HostEvery)
    $other = Test-LaneMoved $Lane
    if ($other) { $script:MovedTo = $other; Write-Log "-> coord/hosts/$Lane names $other - this lane is moving there" }
    return [bool]$other
}

# T-121: hand the lane over (WIP branch, claim release) and exit the loop.
function Exit-Moved {
    $ok = Move-LaneAway $Lane $script:MovedTo
    Write-Log "Coder $Lane moved to $($script:MovedTo).$(if (-not $ok) { ' (WIP push failed - see above)' }) This window can be closed."
    exit 0
}

# Runs claude in a background job so the host watcher can stop it. Returns its output, or $null when it was stopped
# because the lane moved.
function Invoke-Claude([string]$prompt) {
    $pidFile = Join-Path $env:TEMP "project-net-claude-$Lane-$PID.pid"
    Remove-Item $pidFile -ErrorAction SilentlyContinue
    $job = Start-Job -ScriptBlock {
        param($dir, $p, $pf)
        Set-Location $dir
        Set-Content $pf $PID
        & claude -p $p --permission-mode auto --max-turns 250 --output-format json 2>&1 | Out-String   # T-125: JSON (metrics)
    } -ArgumentList (Get-Location).Path, $prompt, $pidFile
    while ($job.State -eq "Running" -or $job.State -eq "NotStarted") {
        if (Test-Path "coord\STOP") { break }
        if (Test-HostMove $false) {
            $jobPid = 0
            if (Test-Path $pidFile) { [void][int]::TryParse((Get-Content $pidFile -Raw).Trim(), [ref]$jobPid) }
            if ($jobPid -gt 0) { taskkill /PID $jobPid /T /F 2>&1 | Out-Null }   # the job's host + claude + its children
            Stop-Job $job -ErrorAction SilentlyContinue
            Remove-Job $job -Force -ErrorAction SilentlyContinue
            Remove-Item $pidFile -ErrorAction SilentlyContinue
            Write-Log "-> stopped claude (lane moved to $($script:MovedTo))"
            return $null
        }
        Wait-Job $job -Timeout 5 | Out-Null
    }
    $out = (Receive-Job $job -Wait -ErrorAction SilentlyContinue | Out-String)
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Remove-Item $pidFile -ErrorAction SilentlyContinue
    return $out
}

# T-125: logs the iteration to logs/iterations-<lane>.jsonl and returns the text to log and scan for LOOP_RESULT
# (claude's `.result`, via tools/iter_log). If the tool fails or prints nothing, the raw output is used, as before.
function Get-IterResult([string]$raw, [long]$start, [string]$headBefore) {
    $end = [DateTimeOffset]::Now.ToUnixTimeSeconds()
    $headAfter = (git rev-parse --short HEAD 2>$null | Out-String).Trim()
    $tmp = Join-Path $env:TEMP "project-net-iter-$Lane-$PID.txt"
    try {
        Set-Content -Path $tmp -Value $raw -Encoding UTF8 -NoNewline
        $text = (& lune run tools/iter_log record $Lane $tmp $start $end "$headBefore" "$headAfter" 2>$null | Out-String).Trim()
    } catch { $text = "" }
    Remove-Item $tmp -ErrorAction SilentlyContinue
    if ($text) { return $text } else { return $raw }
}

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
        if (Test-HostMove $false) { return }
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
    if (Test-HostMove $true) { Exit-Moved }
    Write-Log "=== iteration $i  (lane $Lane)  $(Get-Date) ==="
    $iterStart = [DateTimeOffset]::Now.ToUnixTimeSeconds()

    if (-not (Test-Path $PromptFile)) {
        $out = "prompt file not found: $PromptFile"
    } elseif ($DryRun) {
        $out = "dry run (lane $Lane)`n$LaneHeader`nLOOP_RESULT: IDLE"
    } else {
        $Prompt = "$LaneHeader`n`n" + (Get-Content $PromptFile -Raw)
        $headBefore = (git rev-parse --short HEAD 2>$null | Out-String).Trim()
        $raw = Invoke-Claude $Prompt
        if ($null -eq $raw) { Exit-Moved }
        $out = Get-IterResult $raw $iterStart $headBefore
    }
    Add-Content $Log $out
    $m = [regex]::Matches($out, "LOOP_RESULT: [A-Z]+")
    $result = if ($m.Count -gt 0) { $m[$m.Count - 1].Value } else { "" }
    if ($result) { Write-Host "-> $result" } else { Write-Host "-> no LOOP_RESULT (error or usage limit?)" }

    if (-not $result -and $out -match "max[ _]turns") {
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
