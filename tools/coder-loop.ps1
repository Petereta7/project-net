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
# T-190: the loop keeps a heartbeat file (.cache\heartbeat-<lane>, see tests\Watchdog.luau) for tools\coder-watchdog.ps1,
# which restarts a dead / stale loop and kills a stuck claude call. Dry runs write it only with -Beat <path>;
# -FakeClaude <s> (dry runs) stands in for claude with a job that sleeps that long, e.g. the stuck-call dry run:
#   powershell -File tools\coder-loop.ps1 -Lane C -DryRun -FakeClaude 600 -MaxIter 1 -Beat .cache\heartbeat-C
# T-240 part 2 (Lane Status): claude runs with `--output-format stream-json --verbose --session-id <uuid>`; every line is
# teed to logs\stream-<lane>-<yyyyMMdd-HHmmss>.jsonl (the newest $StreamKeep kept), NET_LANE=<lane> lets the lane-events
# hook (tools\githooks\lane-event.sh) write .cache\lane-events-<lane>.jsonl, and every $LiveEvery s `tools/lane_live`
# folds both into .cache\lane-<lane>.json (tests\LaneLive). LOOP_RESULT still comes from the result text (tools/iter_log).
# Dry runs: -FakeKind idle|long|hung|retry|usage|crash plays a tests\FakeStream scenario of -FakeClaude seconds through
# the same tee (files tagged <lane>-dry, so a dry run never touches the real lane's files), e.g. the hung-child dry run:
#   powershell -File tools\coder-loop.ps1 -Lane C -DryRun -FakeClaude 90 -FakeKind hung -MaxIter 1 -WaitScale 0.01
# T-174 part 2 (U1 idle gate, tests\IdleGate.luau): IDLE waits 2 -> 4 -> 8 -> 15 min ($IdleSteps; reset by WORKED / error /
# wake). Each iteration start marks origin/main as the lane's last-seen sha (.cache\idlegate-<lane>); every $PollEvery s of an
# idle wait `lune run tools/idle_gate poll` (git fetch + diff + a red-main check, 0 tokens) wakes the lane at once when a
# watched coord file changed or main's head check run failed. A STATE-only commit never wakes it. Dry runs use the gate only
# with -GateArgs, e.g. against a scratch clone:  -DryRun -GateArgs "--repo C:	mp\clone --state C:	mp\gate-C --no-red"
param(
    [ValidateSet("A", "B", "C")][string]$Lane = "A",
    [string]$PromptFile = "tools\coder-prompt.md",
    [int]$MaxIter = 500,
    [string]$Log = "",                # default: coord\coder\loop.log (A) / loop-b.log (B) / loop-c.log (C)
    [double]$WaitScale = 1,   # multiplies every wait (dry runs only)
    [switch]$DryRun,          # no claude call, no lock: a missing prompt -> error, otherwise IDLE
    [switch]$NoHostWatch,     # T-121: don't watch coord/hosts/<lane> (dry runs never watch)
    [string]$Beat = "",       # T-190: heartbeat file (default .cache\heartbeat-<lane>; dry runs: none unless given)
    [int]$FakeClaude = 0,     # T-190: dry runs only: a fake claude call that lasts this many seconds
    [ValidateSet("idle", "long", "hung", "retry", "usage", "crash")][string]$FakeKind = "idle",   # T-240: its scenario
    [string]$GateArgs = ""    # T-174: extra tools/idle_gate options; a dry run uses the gate only when this is set
)
Set-Location (Join-Path $PSScriptRoot "..")
. (Join-Path $PSScriptRoot "lane-host.ps1")
$HostEvery      = 60                   # T-121: seconds between coord/hosts/<lane> checks
$script:NextHostCheck = [datetime]::MinValue
$script:MovedTo = ""

$WorkSleep      = 20
$IdleSteps      = @(120, 240, 480, 900)  # T-174: the wait after the 1st / 2nd / 3rd / 4th+ IDLE in a row (tests\IdleGate STEPS)
$ErrorSleepMin  = 120                  # error backoff: 120 -> 240 -> 480 -> 900 max, reset by WORKED / IDLE
$ErrorSleepMax  = 900
$PollEvery      = 20                   # during an idle wait: run the idle gate this often (tests\IdleGate PollEvery)
$LiveEvery      = 15                   # T-240: seconds between tools/lane_live folds while claude runs
$StreamKeep     = 300                  # T-240: stream files kept per lane
$UseGate        = (-not $DryRun) -or [bool]$GateArgs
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

# T-190: heartbeat for the watchdog (format in tests\Watchdog.luau). $state "" = touch only (keeps the last state and
# its fields); unforced writes are throttled to one per 30 s.
if (-not $Beat -and -not $DryRun) { $Beat = ".cache\heartbeat-$Lane" }
if (-not $DryRun) { $FakeClaude = 0 }
$Tag = if ($DryRun) { "$Lane-dry" } else { $Lane }   # T-240: names the stream / live / events files
$script:BeatFields = [ordered]@{ state = "start" }
$script:NextBeat = [datetime]::MinValue
$script:FailSig = ""
$script:FailRun = 0
function Get-Unix { return [DateTimeOffset]::Now.ToUnixTimeSeconds() }
function Write-Beat([string]$state, [hashtable]$fields = @{}, [bool]$force = $true) {
    if (-not $Beat) { return }
    if (-not $force -and (Get-Date) -lt $script:NextBeat) { return }
    $script:NextBeat = (Get-Date).AddSeconds(30)
    if ($state) {
        $script:BeatFields = [ordered]@{ state = $state }
        foreach ($k in $fields.Keys) { $script:BeatFields[$k] = $fields[$k] }
    }
    $lines = @("lane=$Lane", "pid=$PID", "dir=$((Get-Location).Path)", "time=$(Get-Unix)")
    foreach ($k in $script:BeatFields.Keys) { $lines += "$k=$($script:BeatFields[$k])" }
    if ($script:FailSig) { $lines += "failSig=$($script:FailSig)"; $lines += "failRun=$($script:FailRun)" }
    try {
        $dir = Split-Path $Beat -Parent
        if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        Set-Content -Path $Beat -Value ($lines -join "`n") -Encoding ASCII
    } catch { }
}

# T-190: the same failure signature in a row (tools\coder_watchdog sig); reset by any iteration that ends normally.
function Update-Failure([string]$out) {
    $tmp = Join-Path $env:TEMP "project-net-fail-$Lane-$PID.txt"
    $sig = ""
    try {
        [IO.File]::WriteAllText($tmp, $out)   # UTF-8 without a BOM
        $sig = (& lune run tools/coder_watchdog sig $tmp 2>$null | Out-String).Trim()
    } catch { }
    Remove-Item $tmp -ErrorAction SilentlyContinue
    if (-not $sig) { $sig = "unknown (signature tool failed)" }
    $sig = ($sig -replace "[`r`n=]", " ")
    if ($sig -eq $script:FailSig) { $script:FailRun++ } else { $script:FailSig = $sig; $script:FailRun = 1 }
}
function Reset-Failure { $script:FailSig = ""; $script:FailRun = 0 }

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

# T-240: tools/lane_live (the live lane file); its one-line answer, "" when lune itself failed. Observe only.
function Invoke-Live([string[]]$argv) {
    try { return (& lune run tools/lane_live @argv 2>$null | Out-String).Trim() } catch { return "" }
}

# Runs claude in a background job so the host watcher can stop it. T-240: its stream-json goes line by line to
# $stream (UTF-8, no BOM); the job itself returns nothing. Returns $true when the call ended, or $null when it was
# stopped because the lane moved.
function Invoke-Claude([string]$prompt, [string]$stream, [string]$sessionId) {
    $pidFile = Join-Path $env:TEMP "project-net-claude-$Lane-$PID.pid"
    Remove-Item $pidFile -ErrorAction SilentlyContinue
    $dir = Split-Path $stream -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [void](Invoke-Live @("start", $Tag, $script:IterId, ($stream -replace "\\", "/"), $sessionId))
    $job = Start-Job -ScriptBlock {
        param($dir, $p, $pf, $fake, $kind, $stream, $sid, $tag)
        Set-Location $dir
        Set-Content $pf $PID
        $env:NET_LANE = $tag                              # T-240: the lane-events hook writes only when this is set
        $env:CLAUDE_CODE_EMIT_SESSION_STATE_EVENTS = "1"  # T-240: session_state_changed lines in the stream
        $utf8 = New-Object System.Text.UTF8Encoding $false
        try { [Console]::OutputEncoding = $utf8 } catch { }   # decode claude's UTF-8 stdout (a job may have no console)
        $w = New-Object System.IO.StreamWriter ((Join-Path $dir $stream), $true, $utf8)
        $w.AutoFlush = $true
        try {
            if ($fake -gt 0) {
                # T-190 / T-240 dry runs: a scripted stream (tests\FakeStream) through the same tee
                & lune run tools/fake_claude $kind $fake $sid 2>&1 | ForEach-Object { $w.WriteLine("$_") }
            } else {
                & claude -p $p --permission-mode auto --max-turns 250 --output-format stream-json --verbose --session-id $sid 2>&1 |
                    ForEach-Object { $w.WriteLine("$_") }
            }
        } finally { $w.Dispose() }
    } -ArgumentList (Get-Location).Path, $prompt, $pidFile, $FakeClaude, $FakeKind, $stream, $sessionId, $Tag
    $claudeStart = Get-Unix
    $jobPid = 0
    $nextLive = (Get-Date).AddSeconds($LiveEvery)
    $runFields = @{ claudeStart = $claudeStart; stream = $stream; session = $sessionId }
    Write-Beat "run" $runFields
    while ($job.State -eq "Running" -or $job.State -eq "NotStarted") {
        if ($jobPid -eq 0 -and (Test-Path $pidFile)) {
            [void][int]::TryParse((Get-Content $pidFile -Raw -ErrorAction SilentlyContinue).Trim(), [ref]$jobPid)
            if ($jobPid -gt 0) { $runFields.jobPid = $jobPid; Write-Beat "run" $runFields }
        } else {
            Write-Beat "" @{} $false
        }
        if ((Get-Date) -ge $nextLive) {
            $nextLive = (Get-Date).AddSeconds($LiveEvery)
            [void](Invoke-Live @("update", $Tag))
        }
        if (Test-Path "coord\STOP") { break }
        if (Test-HostMove $false) {
            $jobPid = 0
            if (Test-Path $pidFile) { [void][int]::TryParse((Get-Content $pidFile -Raw).Trim(), [ref]$jobPid) }
            if ($jobPid -gt 0) { taskkill /PID $jobPid /T /F 2>&1 | Out-Null }   # the job's host + claude + its children
            Stop-Job $job -ErrorAction SilentlyContinue
            Remove-Job $job -Force -ErrorAction SilentlyContinue
            Remove-Item $pidFile -ErrorAction SilentlyContinue
            Write-Log "-> stopped claude (lane moved to $($script:MovedTo))"
            [void](Invoke-Live @("update", $Tag, "--final"))
            return $null
        }
        Wait-Job $job -Timeout 5 | Out-Null
    }
    $jobErr = (Receive-Job $job -Wait -ErrorAction SilentlyContinue 2>&1 | Out-String).Trim()
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Remove-Item $pidFile -ErrorAction SilentlyContinue
    if ($jobErr) { Add-Content $stream $jobErr }   # e.g. 'claude' not found: lands in the stream as a stderr line
    $live = Invoke-Live @("update", $Tag, "--final")
    if ($live) { Write-Host "-> $live" }
    return $true
}

# T-125: logs the iteration to logs/iterations-<lane>.jsonl and returns the text to log and scan for LOOP_RESULT
# (claude's result text, via tools/iter_log). T-240: it reads the stream file; if the tool fails or prints nothing, the
# stream file's last 40 lines are used (the raw output, as before).
function Get-IterResult([string]$stream, [long]$start, [string]$headBefore) {
    $end = [DateTimeOffset]::Now.ToUnixTimeSeconds()
    $headAfter = (git rev-parse --short HEAD 2>$null | Out-String).Trim()
    try {
        $text = (& lune run tools/iter_log record $Tag ($stream -replace "\\", "/") $start $end "$headBefore" "$headAfter" 2>$null | Out-String).Trim()
    } catch { $text = "" }
    if ($text) { return $text }
    return (Get-Content $stream -Tail 40 -ErrorAction SilentlyContinue | Out-String)
}

# T-174: runs tools/idle_gate <cmd> for this lane; returns its one-line answer ("" when lune itself failed).
function Invoke-Gate([string]$cmd) {
    $extra = @()
    if ($GateArgs) { $extra = $GateArgs -split " " | Where-Object { $_ } }
    try { return (& lune run tools/idle_gate $cmd $Lane @extra 2>$null | Out-String).Trim() } catch { return "" }
}

# Sleeps $seconds (scaled). Returns early on coord\STOP or a lane move, or (when $gate) when the idle gate says wake;
# $script:Woken tells the caller which.
function Wait-Loop([string]$why, [double]$seconds, [bool]$gate) {
    $script:Woken = $false
    $total = [math]::Max(0, $seconds * $WaitScale)
    Write-Log "-> wait $([math]::Round($seconds)) s ($why)$(if ($WaitScale -ne 1) { " x$WaitScale" })"
    $deadline = (Get-Date).AddSeconds($total)
    Write-Beat "sleep" @{ until = (Get-Unix) + [long][math]::Ceiling($total) }
    $nextPoll = (Get-Date).AddSeconds($PollEvery * $WaitScale)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path "coord\STOP") { return }
        if (Test-HostMove $false) { return }
        if ($gate -and $UseGate -and (Get-Date) -ge $nextPoll) {
            $nextPoll = (Get-Date).AddSeconds($PollEvery * $WaitScale)
            $answer = Invoke-Gate "poll"
            if ($answer -like "wake *") {
                Write-Log "-> $answer - skipping the rest of the wait"
                $script:Woken = $true
                return
            }
        }
        Write-Beat "" @{} $false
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
Write-Beat "start"

$errorStreak = 0
$idleStreak = 0
try {
for ($i = 1; $i -le $MaxIter; $i++) {
    $host.UI.RawUI.WindowTitle = $Title   # claude renames the window; put the name back every iteration
    if (Test-Path "coord\STOP") { Write-Host "coord\STOP found - exiting."; exit 0 }
    if (Test-HostMove $true) { Exit-Moved }
    Write-Log "=== iteration $i  (lane $Lane)  $(Get-Date) ==="
    $iterStart = [DateTimeOffset]::Now.ToUnixTimeSeconds()
    if ($UseGate) { $marked = Invoke-Gate "mark"; if ($marked -notlike "marked *") { Write-Log "-> idle gate: $marked" } }

    Write-Beat "start"
    # T-240: this iteration's id, stream file and session id
    $script:IterId = Get-Date -Format "yyyyMMdd-HHmmss"
    $stream = "logs\stream-$Tag-$($script:IterId).jsonl"
    $sessionId = [guid]::NewGuid().ToString()
    if (-not (Test-Path $PromptFile)) {
        $out = "prompt file not found: $PromptFile"
    } elseif ($DryRun -and $FakeClaude -gt 0) {
        $ended = Invoke-Claude "fake" $stream $sessionId
        if ($null -eq $ended) { Exit-Moved }
        $out = Get-IterResult $stream $iterStart ""
    } elseif ($DryRun) {
        $out = "dry run (lane $Lane)`n$LaneHeader`nLOOP_RESULT: IDLE"
    } else {
        [void](Invoke-Live @("prune", $Tag, "$StreamKeep"))
        $Prompt = "$LaneHeader`n`n" + (Get-Content $PromptFile -Raw)
        $headBefore = (git rev-parse --short HEAD 2>$null | Out-String).Trim()
        $ended = Invoke-Claude $Prompt $stream $sessionId
        if ($null -eq $ended) { Exit-Moved }
        $out = Get-IterResult $stream $iterStart $headBefore
    }
    Add-Content $Log $out
    $m = [regex]::Matches($out, "LOOP_RESULT: [A-Z]+")
    $result = if ($m.Count -gt 0) { $m[$m.Count - 1].Value } else { "" }
    if ($result) { Write-Host "-> $result" } else { Write-Host "-> no LOOP_RESULT (error or usage limit?)" }

    if (-not $result -and $out -match "max[ _]turns") {
        Write-Host "-> hit the turn limit; continuing the same task next iteration"
        $errorStreak = 0
        $idleStreak = 0
        Reset-Failure
        Wait-Loop "turn limit" $WorkSleep $false
        continue
    }
    if     ($result -like "*STOP*")   { exit 0 }
    elseif ($result -like "*WORKED*") { $errorStreak = 0; $idleStreak = 0; Reset-Failure; Wait-Loop "worked" $WorkSleep $false }
    elseif ($result -like "*IDLE*") {
        $errorStreak = 0
        Reset-Failure
        $idleStreak++
        $wait = $IdleSteps[[math]::Min($idleStreak, $IdleSteps.Count) - 1]
        Wait-Loop "idle #$idleStreak" $wait $true
        if ($script:Woken) { $idleStreak = 0 }
    }
    else {
        $idleStreak = 0
        Get-Content $Log -Tail 5
        Update-Failure $out
        if ($script:FailRun -gt 1) { Write-Host "-> same failure $($script:FailRun) times in a row: $($script:FailSig)" }
        $wait = [math]::Min($ErrorSleepMax, $ErrorSleepMin * [math]::Pow(2, $errorStreak))
        $errorStreak++
        Wait-Loop "error #$errorStreak, backoff" $wait $false
    }
}
} finally {
    Write-Beat "exit"
    if (-not $DryRun) { Remove-Item $Lock -ErrorAction SilentlyContinue }
}
