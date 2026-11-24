# Runs Claude Code (the Coder) in a loop on Windows PowerShell.
# Usage (from repo root):  powershell -ExecutionPolicy Bypass -File tools\coder-loop.ps1
# Stop with Ctrl+C, or create the file coord\STOP.
Set-Location (Join-Path $PSScriptRoot "..")

$WorkSleep  = 20
$IdleSleep  = 600
$ErrorSleep = 1800
$MaxIter    = 500
$Log        = "coord\coder\loop.log"
$Prompt     = Get-Content "tools\coder-prompt.md" -Raw
$Lock       = "coord\coder\loop.lock"   # gitignored; holds the PID of the running loop
$Title      = "Project NET - Coder loop (leave open)"

# One Coder loop only: two loops would work on the same task and fight over commits.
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

try {
for ($i = 1; $i -le $MaxIter; $i++) {
    $host.UI.RawUI.WindowTitle = $Title   # claude renames the window; put the name back every iteration
    if (Test-Path "coord\STOP") { Write-Host "coord\STOP found - exiting."; exit 0 }
    $header = "=== iteration $i  $(Get-Date) ==="
    Write-Host $header; Add-Content $Log $header

    $out = (& claude -p $Prompt --permission-mode auto --max-turns 250 2>&1 | Out-String)
    Add-Content $Log $out
    $m = [regex]::Matches($out, "LOOP_RESULT: [A-Z]+")
    $result = if ($m.Count -gt 0) { $m[$m.Count - 1].Value } else { "" }
    if ($result) { Write-Host "-> $result" } else { Write-Host "-> no LOOP_RESULT (error or usage limit?)" }

    if (-not $result -and $out -match "max turns") {
        Write-Host "-> hit the turn limit; continuing the same task next iteration"
        Start-Sleep -Seconds $WorkSleep
        continue
    }
    if     ($result -like "*STOP*")   { exit 0 }
    elseif ($result -like "*WORKED*") { Start-Sleep -Seconds $WorkSleep }
    elseif ($result -like "*IDLE*")   { Start-Sleep -Seconds $IdleSleep }
    else   { Get-Content $Log -Tail 5; Start-Sleep -Seconds $ErrorSleep }
}
} finally {
    Remove-Item $Lock -ErrorAction SilentlyContinue
}
