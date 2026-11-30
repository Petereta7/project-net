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

# pull --rebase + push, up to 3 tries. Returns $true on success.
function Push-LaneMain {
    for ($t = 1; $t -le 3; $t++) {
        git pull -q --rebase --autostash origin main 2>&1 | ForEach-Object { "$_" } | Out-Host
        git push -q origin HEAD:main 2>&1 | ForEach-Object { "$_" } | Out-Host
        if ($LASTEXITCODE -eq 0) { return $true }
        Start-Sleep -Seconds (5 * $t)
    }
    return $false
}

# Launcher step 1: coord/hosts/<lane> = this computer (commit only that file, push). Returns the computer the file
# named before ("" = any / this one), so the caller knows whether to wait for a hand-over.
function Set-LaneHost([string]$Lane) {
    $me = $env:COMPUTERNAME
    git fetch -q origin 2>$null | Out-Null
    $before = Invoke-LaneHost @("local", $Lane, $me)
    $prev = if ($before -like "OTHER *") { $before.Substring(6).Trim() } else { "" }
    if ($before -eq "SAME") {
        Write-Host "coord/hosts/$Lane already names $me."
        return ""
    }
    $script:LaneMovedBaseline = Invoke-LaneHost @("moved-count", $Lane, $me)
    $dir = "coord\hosts"
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir | Out-Null }
    [System.IO.File]::WriteAllText((Join-Path (Get-Location) "$dir\$Lane"), "$me @ $(Get-LaneTime)`n")
    git add -- "coord/hosts/$Lane"
    git commit -q -m "human: Coder $Lane now runs on $me" -- "coord/hosts/$Lane" 2>&1 | ForEach-Object { "$_" } | Out-Host
    if (Push-LaneMain) {
        Write-Host "coord/hosts/$Lane = $me (pushed)$(if ($prev) { "; was $prev" })." -ForegroundColor Green
    } else {
        Write-Host "Could not push coord/hosts/$Lane - the other computer's loop won't see the move yet." -ForegroundColor Yellow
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
    } else {
        git pull -q --rebase origin main 2>&1 | ForEach-Object { "$_" } | Out-Host
    }
    $line = Invoke-LaneHost @("move-line", $Lane, $Other, $(if ($branch) { $branch } else { "-" }), (Get-LaneTime))
    if (-not $line) { $line = "Coder $Lane moved to $Other ($(if ($branch) { "WIP on $branch" } else { 'no WIP' })) @ $(Get-LaneTime)" }
    $claims = Join-Path (Get-Location) "coord\coder\CLAIMS.md"
    $sep = if ((Test-Path $claims) -and -not ((Get-Content $claims -Raw) -match "`n$")) { "`n" } else { "" }
    [System.IO.File]::AppendAllText($claims, "$sep$line`n", (New-Object System.Text.UTF8Encoding $false))
    git add -- "coord/coder/CLAIMS.md"
    git commit -q -m "Coder $Lane moved to $Other (claim released)" -- "coord/coder/CLAIMS.md" 2>&1 | ForEach-Object { "$_" } | Out-Host
    if (-not (Push-LaneMain)) { Write-Host "Could not push the claim release; push coord/coder/CLAIMS.md by hand." -ForegroundColor Yellow }
    return $true
}
