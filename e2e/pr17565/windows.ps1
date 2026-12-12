# PR 17565 e2e, Windows controller: wheel input with deltas below WHEEL_DELTA (15 = 1/8 notch, as a
# high-resolution wheel reports) and standard 120 deltas, at 3 and at 1 lines per notch.
# The host (elsewhere) logs every wheel button it gets; this side logs when each case ran.
param([string]$Secret, [string]$Root, [string]$Out)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null
$lines = [IO.File]::ReadAllLines($Secret)
$hostIp, $hostPort = $lines[0].Split(':'); $hostPw = $lines[1]
Add-Content "$env:SystemRoot\System32\drivers\etc\hosts" "`n$hostIp wheel17565-host.test"
$hostAddr = "wheel17565-host.test:$hostPort"

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, int d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint p, IntPtr v, uint w);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint p, ref uint v, uint w);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  public static IntPtr Find(string part) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h)) return true;
      var sb = new System.Text.StringBuilder(512); GetWindowText(h, sb, 512);
      if (sb.ToString().Contains(part)) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
"@

function Log($m) { $t = (Get-Date).ToUniversalTime().ToString('HH:mm:ss.fff'); $l = "$t $m"; Write-Host $l; Add-Content "$Out\timeline.txt" $l }
function Shot($name) {
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
  $bmp.Save("$Out\$name.png"); $g.Dispose(); $bmp.Dispose()
}
function WriteLf($path, $text) { [IO.File]::WriteAllText($path, $text.Replace("`r`n", "`n")) }
function Lines() { [uint32]$v = 0; [W]::SystemParametersInfo(0x68, 0, [ref]$v, 0) | Out-Null; $v }
# n notches; hires sends each as 8 deltas of 15.
function Wheel($kind, $n) {
  $sign = [Math]::Sign($n)
  for ($i = 0; $i -lt [Math]::Abs($n); $i++) {
    if ($kind -eq 'hires') {
      for ($k = 0; $k -lt 8; $k++) { [W]::mouse_event(0x0800, 0, 0, 15 * $sign, [UIntPtr]::Zero); Start-Sleep -Milliseconds 12 }
    } else {
      [W]::mouse_event(0x0800, 0, 0, 120 * $sign, [UIntPtr]::Zero)
    }
    Start-Sleep -Milliseconds 150
  }
}

$cfg = "$env:APPDATA\RustDesk\config"
New-Item -ItemType Directory -Force $cfg | Out-Null
WriteLf "$cfg\RustDesk2.toml" "[options]`ncustom-rendezvous-server = '127.0.0.1:1'`nenable-lan-discovery = 'N'`n"
WriteLf "$cfg\RustDesk_local.toml" "[options]`nenable-check-update = 'N'`n"
$scale = [Windows.Forms.Screen]::PrimaryScreen.Bounds
Log "screen $($scale.Width)x$($scale.Height), lines per notch $(Lines)"

foreach ($lines in 3, 1) {
  [W]::SystemParametersInfo(0x69, [uint32]$lines, [IntPtr]::Zero, 2) | Out-Null
  foreach ($variant in 'base', 'pr') {
    $exe = "$Root\$variant\rustdesk.exe"
    $app = (Get-FileHash "$Root\$variant\data\app.so" -Algorithm MD5).Hash.Substring(0, 12)
    Log "== variant $variant lines $(Lines): app.so $app"
    $p = Start-Process $exe -ArgumentList '--connect', $hostAddr, '--password', $hostPw -PassThru -RedirectStandardOutput "$Out\main-$variant-$lines.out"
    $h = [IntPtr]::Zero
    for ($i = 0; $i -lt 60 -and $h -eq [IntPtr]::Zero; $i++) { Start-Sleep -Seconds 1; $h = [W]::Find('wheel17565-host') }
    Start-Sleep -Seconds 15
    [W]::ShowWindow($h, 9) | Out-Null
    [W]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [W]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [W]::SetForegroundWindow($h) | Out-Null
    $r = New-Object W+RECT; [W]::GetWindowRect($h, [ref]$r) | Out-Null
    [W]::SetCursorPos([int](($r.Left + $r.Right) / 2), [int](($r.Top + $r.Bottom) / 2) + 40) | Out-Null
    Start-Sleep -Seconds 2
    Shot "session-$variant-$lines"
    foreach ($c in @('hires', -1), @('hires', 1), @('hires', -3), @('std', -3), @('std', 3)) {
      Log "== case $variant-l$lines $($c[0]):$($c[1]) start"
      Wheel $c[0] $c[1]
      Start-Sleep -Seconds 3
      Log "== case $variant-l$lines $($c[0]):$($c[1]) end"
      Start-Sleep -Seconds 2
    }
    Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 6
  }
}
[W]::SystemParametersInfo(0x69, 3, [IntPtr]::Zero, 2) | Out-Null
Log "== done"
