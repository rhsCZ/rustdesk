param([string]$Part)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$out = "$PWD\out"; New-Item -ItemType Directory -Force $out | Out-Null; $env:OUT = $out
$sysRoot = 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk'
$env:RD_PW = 'Rd' + [guid]::NewGuid().ToString('N').Substring(0, 16)
Write-Output "::add-mask::$env:RD_PW"
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Configure([string]$approve, [string]$twofa) {
  foreach ($cfg in "$sysRoot\config", "$env:APPDATA\RustDesk\config") {
    New-Item -ItemType Directory -Force $cfg | Out-Null
    [IO.File]::WriteAllText("$cfg\RustDesk.toml", "password = '$env:RD_PW'`n", $utf8)
    $o = "[options]`ndirect-server = 'Y'`ncustom-rendezvous-server = '127.0.0.1'`nverification-method = 'use-permanent-password'`napprove-mode = '$approve'`nenable-lan-discovery = 'N'`nenable-camera = 'Y'`nenable-terminal = 'Y'`nenable-file-transfer = 'Y'`nenable-tunnel = 'Y'`n"
    if ($twofa) { $o += "2fa = '$twofa'`n" }
    [IO.File]::WriteAllText("$cfg\RustDesk2.toml", $o, $utf8)
  }
}
function WaitPort { $d = (Get-Date).AddSeconds(120); while ((Get-Date) -lt $d -and -not (Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue)) { Start-Sleep 1 }; Start-Sleep 5 }
function Reconfigure([string]$approve, [string]$twofa) {
  Stop-Service RustDesk; Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
  Configure $approve $twofa; Start-Service RustDesk; WaitPort
}
Configure 'password' ''
if ($Part -eq 'portable') {
  $ErrorActionPreference = 'Continue'
  Start-Process "$PWD\native\rustdesk.exe" -ArgumentList '--server'; WaitPort
  "=== $Part, $((Get-CimInstance Win32_OperatingSystem).Caption), not installed, librustdesk $((Get-FileHash "$PWD\native\librustdesk.dll").Hash.Substring(0,12))"
  python e2e\t\cases.py "exits()" "exit_codes(10)" "half('leave')" "half('kill')" "loss(5)" "reconnect(1)" "flood_close()" "flood_close()" "flood_close()" "background()" "wedge('kill')" "wedge('leave')" "interrupt()" "ctrlc()" 2>&1 | Tee-Object "$out\term.txt"
  Get-ChildItem "$env:APPDATA\RustDesk\log" -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName "$out\$($_.Directory.Name)-$($_.Name)" }
  exit 0
}
$p = Start-Process "$PWD\native\rustdesk.exe" -ArgumentList '--silent-install' -PassThru
if (-not $p.WaitForExit(240000)) { 'silent install still running after 240 s' }
WaitPort
(New-Object -ComObject Shell.Application).MinimizeAll()
if (Test-Path C:\vcam\start.exe) {
Remove-Item C:\vcam\stop -ErrorAction SilentlyContinue
$cam = Start-Process C:\vcam\start.exe -ArgumentList 'C:\vcam\stop', 'all' -PassThru -NoNewWindow -RedirectStandardOutput "$out\vcam.txt"
Start-Sleep 6; "virtual camera: $(if ($cam.HasExited) { 'NOT RUNNING' } else { 'up' })"
}
$ErrorActionPreference = 'Continue'
"=== $Part, $((Get-CimInstance Win32_OperatingSystem).Caption), installed service, librustdesk $((Get-FileHash "$env:ProgramFiles\RustDesk\librustdesk.dll").Hash.Substring(0,12))"
if ($Part -eq 'pairs') {
  python e2e\t\stypes.py "pairs(4)" 2>&1 | Tee-Object "$out\pairs.txt"
} elseif ($Part -eq 'clip') {
  python e2e\t\cm.py "clip(10, gaps=(0, 0.02, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.5))" "clip(5, gaps=(0, 0.1, 0.2), use=False)" 2>&1 | Tee-Object "$out\clip.txt"
} elseif ($Part -eq 'types') {
  python e2e\t\stypes.py "together()" "gone()" "upload()" 2>&1 | Tee-Object "$out\types.txt"
  Reconfigure 'password' ''
  python e2e\t\cm.py "types_closed()" 2>&1 | Tee-Object "$out\closed.txt"
  python e2e\t\stypes.py "chain(300)" 2>&1 | Tee-Object "$out\chain.txt"
} elseif ($Part -eq 'term') {
  python e2e\t\cases.py "exits()" "exit_codes(10)" "half('leave')" "half('kill')" "half('vanish')" "loss(5)" "loss(1, n=60000, rate=512*1024, rcvbuf=8192, label='client reads 512 KiB/s')" "reconnect(3)" "reconnect(1, 'kill')" "wedge('kill')" "wedge('leave')" "wedge('vanish')" "interrupt()" "ctrlc()" "takeover()" "reopen()" "flood_close()" "background()" "held()" 2>&1 | Tee-Object "$out\term.txt"
} elseif ($Part -eq 'chain') {
  python e2e\t\cm.py "user_closes()" "chain(300)" 2>&1 | Tee-Object "$out\cm.txt"
} else {
  python e2e\t\cm.py "gaps(10)" "user_closes()" 2>&1 | Tee-Object "$out\cm.txt"
  Reconfigure 'click' ''
  python e2e\t\cm.py "refuse()" "refuse()" 2>&1 | Tee-Object "$out\refuse.txt"
  Reconfigure 'password' (python e2e\t\cm.py "secret()")
  python e2e\t\cm.py "two_factor()" "two_factor()" 2>&1 | Tee-Object "$out\2fa.txt"
}
"=== why the host closed connections"
Get-ChildItem "$sysRoot\log" -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { Select-String -LiteralPath $_.FullName -Pattern '(Connection closed|ipc to connection manager exit|Failed to start cm ipc|PTY read error|panicked)[^,]*' } | ForEach-Object { $_.Matches[0].Value } | Group-Object | Sort-Object Count -Descending | Select-Object -First 15 | ForEach-Object { "$($_.Count) x $($_.Name)" }
Get-ChildItem "$sysRoot\log", "$env:APPDATA\RustDesk\log" -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName "$out\$($_.Directory.Name)-$($_.Name)" }
exit 0
