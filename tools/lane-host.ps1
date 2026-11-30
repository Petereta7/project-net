# T-121: move a Coder lane between the human's computers (coord/hosts/<lane>, PROTOCOL.md "Files").
# Dot-sourced by tools\start.ps1 / tools\start-b.ps1 (launchers) and tools\coder-loop.ps1 (the loop). Run with the
# clone's root as the current directory. The rules (host parse, branch names, claim line, apply-when-clean) are
# tests\LaneHost.luau, called through `lune run tools/lane_host`; a failed call means "stay" / "do nothing".
#
# How the human uses it (also in coord/HUMAN.md):
#   - Start a lane's launcher on a computer: it writes coord/hosts/<lane> = that computer and pushes. The loop of
#     that lane on any other computer sees it within ~60 s, stops its claude, puts its WIP on branch
#     wip/<lane>-<computer> (pushed), releases the claim and exits. The new launcher waits for that hand-over
#     (up to 3 min), applies the WIP branch into its clean clone, then starts its loop.
#   - Without a launcher (phone / chat): edit coord/hosts/<lane> on github.com to the target COMPUTERNAME, or ask
#     the Architect to. The old loop leaves the same way; start the launcher on the target to pick up the WIP.

function Invoke-LaneHost([string[]]$LaneArgs) {
    $out = (& lune run tools/lane_host @LaneArgs 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { return "" }
    $lines = @($out -split "`r?`n" | Where-Object { $_ -ne "" })
    if ($lines.Count -eq 0) { return "" }
    return $lines[$lines.Count - 1].Trim()
}

function Get-LaneStamp { return (Get-Date -Format "yyyyMMdd-HHmm") }
function Get-LaneTime  { return "$(Get-Date -Format 'yyyy-MM-dd HH:mm') local" }

# R-118: may this clone write a one-line commit to main? After a fetch (a failed fetch = no), `lune run tools/lane_host
# preflight` decides: OK = on main with nothing unpushed. PUSH_WIP_FIRST = a clean wip/* branch (a hand-over whose push
# failed) or main with unpushed commits: push that work to a wip branch (3 tries) and only then `checkout main` +
# `reset --hard origin/main` (clean by the rule, so nothing is lost). STOP / a failed push = no: print it in red and
# write nothing to main. Returns $true only when the clone ends on main with nothing unpushed.
function Confirm-LaneMain([string]$Lane) {
    $me = $env:COMPUTERNAME
    git fetch -q origin 2>&1 | ForEach-Object { "$_" } | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Host "git fetch failed - not writing to main (no network?). Nothing was changed." -ForegroundColor Red
        return $false
    }
    $p = Invoke-LaneHost @("preflight")
    if ($p -eq "OK") { return $true }
    if ($p -notlike "PUSH_WIP_FIRST *") {
        $why = if ($p) { $p -replace '^STOP ', '' } else { "tools/lane_host preflight failed" }
        Write-Host "Not writing to main: $why. Fix the clone by hand ($(Get-Location)), then start again." -ForegroundColor Red
        return $false
    }
    $branch = $p.Split(" ")[1]
    $target = $branch
    if ($branch -notlike "wip/*") {
        $target = Invoke-LaneHost @("branch", $Lane, $me, (Get-LaneStamp))
        if (-not $target) { $target = "wip/$Lane-$me-$(Get-LaneStamp)" }
    }
    $pushed = $false
    for ($t = 1; $t -le 3 -and -not $pushed; $t++) {
        git push -q origin "HEAD:refs/heads/$target" 2>&1 | ForEach-Object { "$_" } | Out-Host
        $pushed = ($LASTEXITCODE -eq 0)
        if (-not $pushed -and $t -lt 3) { Start-Sleep -Seconds (5 * $t) }
    }
    if (-not $pushed) {
        Write-Host "Could not push the unpushed work on $branch to $target. Nothing was written to main; the work stays on $branch in $(Get-Location)." -ForegroundColor Red
        return $false
    }
    git checkout -q main 2>&1 | ForEach-Object { "$_" } | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Host "git checkout main failed - not writing to main." -ForegroundColor Red; return $false }
    git reset -q --hard origin/main 2>&1 | ForEach-Object { "$_" } | Out-Host   # that work is on origin/$target now
    Write-Host "Unpushed work from $branch is safe on $target (pushed). To bring it back: git diff main...origin/$target | git apply --3way" -ForegroundColor Yellow
    return ((Invoke-LaneHost @("preflight")) -eq "OK")
}

# R-118: one generated line (host file / claim release) to main, up to 3 tries. Call only after Confirm-LaneMain.
# Each try: pull (a fast-forward: nothing is unpushed) -> if origin already has the line, done -> $Write writes the
# line -> commit only $Path -> push -> fetch. Success only when nothing is left unpushed AND origin/main:$Path holds
# $Line. A failed try drops our commit with `reset --keep` (the human's uncommitted files stay), so the next try
# writes the line again on top of whatever origin has now: the line is never rebased, so it can't conflict.
function Push-LaneMain([string]$Path, [scriptblock]$Write, [string]$Line, [string]$Message) {
    $env:NET_LANE_LINE = $Line
    for ($t = 1; $t -le 3; $t++) {
        if ($t -gt 1) { Start-Sleep -Seconds (5 * ($t - 1)) }
        git pull -q --rebase --autostash origin main 2>&1 | ForEach-Object { "$_" } | Out-Host
        if ($LASTEXITCODE -ne 0) {
            $gitDir = (git rev-parse --git-dir 2>$null | Out-String).Trim()
            if ($gitDir -and ((Test-Path "$gitDir\rebase-merge") -or (Test-Path "$gitDir\rebase-apply"))) {
                git rebase --abort 2>&1 | ForEach-Object { "$_" } | Out-Host
            }
            continue
        }
        if ((Invoke-LaneHost @("verify-line", $Path)) -eq "VERIFIED") { return $true }
        & $Write
        git add -- $Path 2>&1 | ForEach-Object { "$_" } | Out-Host
        git commit -q -m $Message -- $Path 2>&1 | ForEach-Object { "$_" } | Out-Host
        if ($LASTEXITCODE -ne 0) { continue }
        $mine = (git rev-parse HEAD | Out-String).Trim()
        git push -q origin HEAD:main 2>&1 | ForEach-Object { "$_" } | Out-Host
        $pushOk = ($LASTEXITCODE -eq 0)
        git fetch -q origin 2>&1 | ForEach-Object { "$_" } | Out-Host
        if ($pushOk -and (Invoke-LaneHost @("verify-line", $Path)) -eq "VERIFIED") { return $true }
        if ((git rev-parse HEAD | Out-String).Trim() -eq $mine) {
            git reset -q --keep HEAD~1 2>&1 | ForEach-Object { "$_" } | Out-Host
        }
    }
    return $false
}

# Launcher step 1: coord/hosts/<lane> = this computer (commit only that file, push). Returns the computer the file
# named before ("" = any / this one), so the caller knows whether to wait for a hand-over. Decides from
# origin/main's file, never the working tree (R-118). Sets $script:LaneStop when the launcher must not start the
# loop: the clone can't safely write to main, or the move didn't reach origin (the other computer would keep the lane).
function Set-LaneHost([string]$Lane) {
    $script:LaneStop = $false
    $me = $env:COMPUTERNAME
    if (-not (Confirm-LaneMain $Lane)) { $script:LaneStop = $true; return "" }
    $before = Invoke-LaneHost @("origin-host", $Lane, $me)
    if (-not $before) {
        Write-Host "tools/lane_host origin-host failed - can't tell which computer runs lane $Lane." -ForegroundColor Red
        $script:LaneStop = $true
        return ""
    }
    $prev = if ($before -like "OTHER *") { $before.Substring(6).Trim() } else { "" }
    if ($before -eq "SAME") {
        Write-Host "coord/hosts/$Lane on origin already names $me."
        return ""
    }
    $script:LaneMovedBaseline = Invoke-LaneHost @("moved-count", $Lane, $me)
    $line = "$($me.ToUpper()) @ $(Get-LaneTime)"
    $file = Join-Path (Get-Location) "coord\hosts\$Lane"
    $write = {
        $dir = Split-Path $file
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir | Out-Null }
        [System.IO.File]::WriteAllText($file, "$line`n")
    }.GetNewClosure()
    if (Push-LaneMain "coord/hosts/$Lane" $write $line "human: Coder $Lane now runs on $me") {
        Write-Host "coord/hosts/$Lane = $me (pushed)$(if ($prev) { "; was $prev" })." -ForegroundColor Green
    } else {
        Write-Host "Could not push coord/hosts/$Lane - the other computer would keep running lane $Lane. Not starting the loop; start again when online." -ForegroundColor Red
        $script:LaneStop = $true
    }
    return $prev
}

# Launcher step 2: when the lane ran on another computer, wait (up to $MaxSeconds) for its loop's
# "Coder <lane> moved to <me>" line on origin/main, so its WIP branch is pushed before we look for it.
function Wait-LaneHandover([string]$Lane, [string]$Prev, [int]$MaxSeconds = 180) {
    if (-not $Prev) { return }
    $me = $env:COMPUTERNAME
    $base = 0; [void][int]::TryParse("$script:LaneMovedBaseline", [ref]$base)
    Write-Host "Waiting up to $MaxSeconds s for Coder $Lane on $Prev to hand over (it checks every 60 s)..."
    $deadline = (Get-Date).AddSeconds($MaxSeconds)
    while ((Get-Date) -lt $deadline) {
        git fetch -q origin 2>$null | Out-Null
        $n = 0; [void][int]::TryParse((Invoke-LaneHost @("moved-count", $Lane, $me)), [ref]$n)
        if ($n -gt $base) { Write-Host "$Prev handed Coder $Lane over." -ForegroundColor Green; return }
        Start-Sleep -Seconds 10
    }
    Write-Host "No hand-over from $Prev in $MaxSeconds s (is it off?). Starting anyway; if its loop is still running it leaves within a minute of seeing the host file." -ForegroundColor Yellow
}

# Launcher step 3: apply the newest origin/wip/<lane>-<other computer> into a clean clone (never twice; the branch
# is left for the human to delete).
function Import-LaneWip([string]$Lane) {
    $me = $env:COMPUTERNAME
    git fetch -q --prune origin 2>$null | Out-Null
    git pull -q --rebase --autostash origin main 2>&1 | ForEach-Object { "$_" } | Out-Host
    $pick = Invoke-LaneHost @("pick-apply", $Lane, $me)
    if ($pick -notlike "APPLY *") {
        if ($pick) { Write-Host "WIP: $($pick -replace '^NONE ', '')." }
        return
    }
    $parts = $pick.Split(" ")
    $ref = $parts[1]; $sha = $parts[2]
    $short = $ref -replace '^refs/remotes/', ''
    $patch = Join-Path $env:TEMP "project-net-wip-$Lane.patch"
    # --output, not a pipe: Windows PowerShell re-encodes text piped between native commands.
    git diff --binary "--output=$patch" "origin/main...$sha"
    if ($LASTEXITCODE -ne 0) { Write-Host "git diff of $short failed - not applied." -ForegroundColor Yellow; return }
    git apply --3way $patch 2>&1 | ForEach-Object { "$_" } | Out-Host
    $ok = ($LASTEXITCODE -eq 0)
    Remove-Item $patch -ErrorAction SilentlyContinue
    git reset -q 2>$null | Out-Null   # --3way stages what it applied; leave it as plain working-tree changes
    [void](Invoke-LaneHost @("mark-applied", $Lane, $sha))
    if ($ok) {
        Write-Host "Applied WIP from $short ($($sha.Substring(0, 7))):" -ForegroundColor Green
    } else {
        Write-Host "Applied WIP from $short with conflicts - the loop resolves them (or fix by hand):" -ForegroundColor Yellow
    }
    git status --short | Out-Host
    Write-Host "The branch $short stays on GitHub; delete it when you're done with it."
}

# Loop side: does origin/main's coord/hosts/<lane> name another computer? Returns its name, or "".
function Test-LaneMoved([string]$Lane) {
    git fetch -q origin 2>$null | Out-Null
    $r = Invoke-LaneHost @("check", $Lane, $env:COMPUTERNAME)
    if ($r -like "MOVE *") { return $r.Substring(5).Trim() }
    return ""
}

# Loop side, after claude is stopped: WIP (uncommitted + unpushed) -> a new branch wip/<lane>-<me>, pushed; back to a
# clean main; release the claim with the move line; push. Returns $true when the WIP is safe on origin (or none).
function Move-LaneAway([string]$Lane, [string]$Other) {
    $me = $env:COMPUTERNAME
    if (Test-Path ".git\index.lock") { Remove-Item ".git\index.lock" -Force -ErrorAction SilentlyContinue }
    if (Test-Path ".git\rebase-merge") { git rebase --abort 2>&1 | ForEach-Object { "$_" } | Out-Host }
    if (Test-Path ".git\rebase-apply") { git rebase --abort 2>&1 | ForEach-Object { "$_" } | Out-Host }
    if (Test-Path ".git\MERGE_HEAD")   { git merge --abort 2>&1 | ForEach-Object { "$_" } | Out-Host }
    git fetch -q origin 2>$null | Out-Null
    $dirty = [bool]((git status --porcelain | Out-String).Trim())
    $ahead = 0; [void][int]::TryParse((git rev-list --count origin/main..HEAD 2>$null | Out-String).Trim(), [ref]$ahead)
    $branch = ""
    if ($dirty -or $ahead -gt 0) {
        $branch = Invoke-LaneHost @("branch", $Lane, $me, (Get-LaneStamp))
        if (-not $branch) { $branch = "wip/$Lane-$me-$(Get-LaneStamp)" }
        git checkout -q -b $branch 2>&1 | ForEach-Object { "$_" } | Out-Host
        if ($dirty) {
            git add -A 2>&1 | ForEach-Object { "$_" } | Out-Host
            # R-119: never push a file that looks like a secret (the repo is public). lune failing = only tracked changes.
            $secrets = @(& lune run tools/lane_host secret-paths 2>$null | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
            if ($LASTEXITCODE -ne 0) {
                Write-Host "Could not check the new files for secrets - moving only changes to tracked files." -ForegroundColor Yellow
                git reset -q 2>&1 | ForEach-Object { "$_" } | Out-Host
                git add -u 2>&1 | ForEach-Object { "$_" } | Out-Host
            } else {
                foreach ($sp in $secrets) {
                    git reset -q -- $sp 2>&1 | ForEach-Object { "$_" } | Out-Host
                    Write-Host "not moved (looks like a secret): $sp" -ForegroundColor Yellow
                }
            }
            git commit -q -m "wip: Coder $Lane moved from $me to $Other (unfinished work)" 2>&1 | ForEach-Object { "$_" } | Out-Host
        }
        $pushed = $false
        for ($t = 1; $t -le 3 -and -not $pushed; $t++) {
            git push -q origin "${branch}:refs/heads/$branch" 2>&1 | ForEach-Object { "$_" } | Out-Host
            $pushed = ($LASTEXITCODE -eq 0)
            if (-not $pushed) { Start-Sleep -Seconds (5 * $t) }
        }
        if (-not $pushed) {
            Write-Host "Could not push $branch - the WIP stays on that local branch in $(Get-Location). Not resetting main." -ForegroundColor Red
            return $false
        }
        git checkout -q main 2>&1 | ForEach-Object { "$_" } | Out-Host
        git reset -q --hard origin/main 2>&1 | ForEach-Object { "$_" } | Out-Host   # the WIP is on $branch (pushed), so nothing is lost
        Write-Host "WIP pushed to $branch." -ForegroundColor Green
    }
    # R-118: the claim release goes to main only from main with nothing unpushed.
    if (-not (Confirm-LaneMain $Lane)) {
        Write-Host "Not writing the claim release; push coord/coder/CLAIMS-$Lane.md by hand once the clone is fixed." -ForegroundColor Red
        return $true   # the WIP (if any) is on origin; only the release line is missing
    }
    $line = Invoke-LaneHost @("move-line", $Lane, $Other, $(if ($branch) { $branch } else { "-" }), (Get-LaneTime))
    if (-not $line) { $line = "Coder $Lane moved to $Other ($(if ($branch) { "WIP on $branch" } else { 'no WIP' })) @ $(Get-LaneTime)" }
    $claims = Join-Path (Get-Location) "coord\coder\CLAIMS-$Lane.md"
    $append = {
        $sep = if ((Test-Path $claims) -and -not ((Get-Content $claims -Raw) -match "`n$")) { "`n" } else { "" }
        [System.IO.File]::AppendAllText($claims, "$sep$line`n", (New-Object System.Text.UTF8Encoding $false))
    }.GetNewClosure()
    if (-not (Push-LaneMain "coord/coder/CLAIMS-$Lane.md" $append $line "Coder $Lane moved to $Other (claim released)")) {
        Write-Host "Could not push the claim release; push coord/coder/CLAIMS-$Lane.md by hand." -ForegroundColor Yellow
    }
    return $true
}
