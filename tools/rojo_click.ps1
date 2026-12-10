# T-145 step 3: click the Rojo plugin's Connect button in Roblox Studio from the PC shell (the human asked for this:
# "physically click the reconnect button on my pc"). Studio MCP can't: its capture is viewport-only and its mouse input
# is Client-only. Clicks ONLY inside Studio's own window; a point outside it is refused. Never publishes, never types.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\rojo_click.ps1 -Capture [-Out <png>]
#       bring Studio to the front and save its window to a PNG (default .cache\rojo-studio.png); prints the window rect
#   ... -Click -X <x> -Y <y> [-Save]
#       left-click at (x, y) in that PNG's pixels (relative to the window's top-left); -Save remembers the point in
#       .cache\rojo-button.json
#   ... -Saved
#       click the remembered point (refused when the window size changed since it was saved: re-capture instead)
# The cursor goes back where it was after a click. Then re-check the sync stamp (tools/rojo_reconnect.md).
param(
    [switch]$Capture,
    [switch]$Click,
    [switch]$Saved,
    [switch]$Save,
    [int]$X = -1,
    [int]$Y = -1,
    [string]$Out = ""
)

$ErrorActionPreference = "Stop"
$repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$cache = Join-Path $repo ".cache"
New-Item -ItemType Directory -Force -Path $cache | Out-Null
$ButtonFile = Join-Path $cache "rojo-button.json"
if ($Out -eq "") { $Out = Join-Path $cache "rojo-studio.png" }

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class RojoClickNative {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
}
"@
[void][RojoClickNative]::SetProcessDPIAware()  # physical pixels, so the PNG and the click agree on a scaled display

function Get-StudioWindow {
    $procs = @(Get-Process -Name "RobloxStudioBeta" -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
    if ($procs.Count -eq 0) { throw "Roblox Studio is not running (no RobloxStudioBeta window)." }
    # T-274: two Studios can be open (the VFX bot keeps "vfx-compare" open). Only the game's window may be raised or
    # clicked: no fallback to "the first Studio", and never a vfx-compare window.
    $games = @($procs | Where-Object { $_.MainWindowTitle -match "ProjectNET|test spike" -and $_.MainWindowTitle -notmatch "vfx-compare" })
    if ($games.Count -eq 0) {
        $titles = ($procs | ForEach-Object { $_.MainWindowTitle }) -join " | "
        throw "refused: no ProjectNET Studio window (open: $titles). T-274: act only in ProjectNET."
    }
    if ($games.Count -gt 1) { throw "refused: several ProjectNET Studio windows are open; close the extra one first." }
    return $games[0]
}

function Show-Studio($p) {
    $h = $p.MainWindowHandle
    if ([RojoClickNative]::IsIconic($h)) { [void][RojoClickNative]::ShowWindow($h, 9) }  # SW_RESTORE
    $shell = New-Object -ComObject WScript.Shell
    [void]$shell.AppActivate($p.Id)
    [void][RojoClickNative]::SetForegroundWindow($h)
    Start-Sleep -Milliseconds 500
    $r = New-Object RojoClickNative+RECT
    [void][RojoClickNative]::GetWindowRect($h, [ref]$r)
    return $r
}

function Write-Rect($r) {
    Write-Host ("studio window: left {0} top {1} width {2} height {3}" -f $r.Left, $r.Top, ($r.Right - $r.Left), ($r.Bottom - $r.Top))
}

function Invoke-StudioClick([int]$rx, [int]$ry) {
    $p = Get-StudioWindow
    $r = Show-Studio $p
    $w = $r.Right - $r.Left
    $hgt = $r.Bottom - $r.Top
    if ($rx -lt 0 -or $ry -lt 0 -or $rx -ge $w -or $ry -ge $hgt) {
        throw "refused: ($rx, $ry) is outside Studio's window (${w}x${hgt})."
    }
    $pt = New-Object RojoClickNative+POINT
    $pt.X = $r.Left + $rx
    $pt.Y = $r.Top + $ry
    # The point must belong to Studio's own top-level window (not another window lying on top of it).
    $top = [RojoClickNative]::GetAncestor([RojoClickNative]::WindowFromPoint($pt), 2)  # GA_ROOT
    $owner = 0
    if ($top -ne [IntPtr]::Zero) {
        Add-Type -Namespace RojoClick2 -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);' -ErrorAction SilentlyContinue
        [void][RojoClick2.U]::GetWindowThreadProcessId($top, [ref]$owner)
    }
    if ($owner -ne $p.Id) {
        throw "refused: the point ($($pt.X), $($pt.Y)) is covered by a window outside Studio (owner PID $owner)."
    }
    $old = New-Object RojoClickNative+POINT
    [void][RojoClickNative]::GetCursorPos([ref]$old)
    [void][RojoClickNative]::SetCursorPos($pt.X, $pt.Y)
    Start-Sleep -Milliseconds 80
    [RojoClickNative]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)  # LEFTDOWN
    Start-Sleep -Milliseconds 60
    [RojoClickNative]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)  # LEFTUP
    Start-Sleep -Milliseconds 80
    [void][RojoClickNative]::SetCursorPos($old.X, $old.Y)
    Write-Host "clicked ($rx, $ry) in Studio's window = screen ($($pt.X), $($pt.Y)); cursor restored"
    return @{ w = $w; h = $hgt }
}

if ($Capture) {
    $p = Get-StudioWindow
    $r = Show-Studio $p
    $w = $r.Right - $r.Left
    $hgt = $r.Bottom - $r.Top
    $bmp = New-Object System.Drawing.Bitmap $w, $hgt
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, $bmp.Size)
    $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Rect $r
    Write-Host "saved $Out"
    exit 0
}

if ($Click) {
    if ($X -lt 0 -or $Y -lt 0) { throw "-Click needs -X and -Y (pixels in the captured PNG)." }
    $size = Invoke-StudioClick $X $Y
    if ($Save) {
        @{ x = $X; y = $Y; w = $size.w; h = $size.h; at = (Get-Date).ToString("s") } | ConvertTo-Json | Set-Content $ButtonFile
        Write-Host "saved the point to $ButtonFile"
    }
    exit 0
}

if ($Saved) {
    if (-not (Test-Path $ButtonFile)) { throw "no saved point ($ButtonFile): capture and click with -Save first." }
    $b = Get-Content $ButtonFile -Raw | ConvertFrom-Json
    $r = Show-Studio (Get-StudioWindow)
    if (($r.Right - $r.Left) -ne $b.w -or ($r.Bottom - $r.Top) -ne $b.h) {
        throw "refused: Studio's window is $($r.Right - $r.Left)x$($r.Bottom - $r.Top), the point was saved at $($b.w)x$($b.h); re-capture."
    }
    [void](Invoke-StudioClick $b.x $b.y)
    exit 0
}

Write-Host "usage: rojo_click.ps1 -Capture [-Out <png>] | -Click -X <x> -Y <y> [-Save] | -Saved"
exit 2
