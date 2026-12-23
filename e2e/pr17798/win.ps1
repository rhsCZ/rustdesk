# PR 17798 runner e2e on Windows. The host is the runner's own account running `--server`, the
# controller a second local account running `--connect`; they meet through a temporary
# rendezvous/relay server. Prints no ID, address or password; everything else goes to -Out, which
# leaves the runner encrypted.
param([string]$Pr, [string]$OldMsi, [string]$Secret, [string]$Out)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
public static class Lw {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcessWithLogonW(string user, string domain, string pw, int logonFlags,
        string app, StringBuilder cmd, int flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
    // LOGON_WITH_PROFILE, CREATE_UNICODE_ENVIRONMENT.
    public static int Start(string user, string pw, string cmd, string cwd, bool wait) {
        var si = new STARTUPINFO(); si.cb = Marshal.SizeOf(si);
        PROCESS_INFORMATION pi;
        if (!CreateProcessWithLogonW(user, ".", pw, 1, null, new StringBuilder(cmd), 0x400, IntPtr.Zero, cwd, ref si, out pi))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        if (wait) WaitForSingleObject(pi.hProcess, 60000);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
        return pi.dwProcessId;
    }
}
'@

New-Item -ItemType Directory -Force $Out | Out-Null
$utf8 = New-Object Text.UTF8Encoding $false
$script:failed = $false
$hostCfg = "$env:APPDATA\RustDesk\config"
$hostLog = "$env:APPDATA\RustDesk\log\server"
$ctlUser = 'e2ectl'
$ctlRoot = "C:\Users\$ctlUser\AppData\Roaming\RustDesk"
$prExe = 'C:\rd-pr\rustdesk.exe'
$oldExe = 'C:\rd-old\rustdesk.exe'

function Log([string]$m) {
  $l = "$((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $m"
  Write-Host $l
  [IO.File]::AppendAllText("$Out\timeline.txt", "$l`n", $utf8)
}
function Res([string]$verdict, [string]$name, [string]$text) {
  Log "RESULT $verdict ${name}: $text"
  if ($verdict -eq 'FAIL') { $script:failed = $true }
}
function Verdict([bool]$ok) { if ($ok) { 'PASS' } else { 'FAIL' } }
function Shot([string]$name) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $Out "$name.png"))
    $g.Dispose(); $bmp.Dispose()
  } catch { Log "   (screenshot failed: $($_.Exception.Message))" }
}
function Write-Utf8([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }
function Label([string]$exe) { if ($exe -eq $prExe) { 'PR' } else { '1.5.5' } }
function Count-Log([string]$dir, [string]$pat) {
  $files = @(Get-ChildItem $dir -Recurse -File -Filter *.log -ErrorAction SilentlyContinue)
  if ($files.Count -eq 0) { return 0 }
  return @($files | Select-String -SimpleMatch -Pattern $pat -ErrorAction SilentlyContinue).Count
}
function HCount([string]$pat) { Count-Log $hostLog $pat }
function CCount([string]$pat) { Count-Log "$ctlRoot\log" $pat }
function Typ-Counts {
  $h = @{}
  foreach ($t in 'TCP', 'UDP', 'Relay', 'WebRTC') { $h[$t] = CCount "used to establish $t connection" }
  $h
}
function Confirmed { [bool](Select-String -Path "$hostCfg\RustDesk.toml" -Pattern '^key_confirmed = true' -Quiet -ErrorAction SilentlyContinue) }

function Stop-Ctl {
  Get-CimInstance Win32_Process -Filter "Name = 'rustdesk.exe'" | Where-Object {
    (Invoke-CimMethod -InputObject $_ -MethodName GetOwner).User -eq $ctlUser
  } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep 2
}
function Stop-Peer {
  Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep 3
}
# Start `--server` and wait until the rendezvous server has answered it.
function Start-Peer([string]$exe) {
  $l0 = HCount 'Latency of'
  Start-Process $exe -ArgumentList '--server' -WorkingDirectory (Split-Path $exe) | Out-Null
  $deadline = (Get-Date).AddSeconds(90)
  while ((Get-Date) -lt $deadline) {
    if (((HCount 'Latency of') -gt $l0) -and (Confirmed)) { Start-Sleep 5; return $true }
    Start-Sleep 1
  }
  return $false
}
function Restart-Peer([string]$exe) {
  Stop-Peer
  if (-not (Start-Peer $exe)) { Log "   the $(Label $exe) host did not come back" }
}
# The host gets a new key pair while the server keeps the old key.
function Make-Stale([string]$exe) {
  $deadline = (Get-Date).AddSeconds(40)
  while ((Get-Date) -lt $deadline -and -not (Confirmed)) { Start-Sleep 1 }
  Stop-Peer
  $p = "$hostCfg\RustDesk.toml"
  $s = [IO.File]::ReadAllText($p)
  $s2 = [regex]::Replace($s, '(?m)^key_pair = \[.*\][ \t]*\r?\n', '')
  if ($s2 -eq $s) { $s2 = [regex]::Replace($s, '(?ms)^key_pair = \[.*?^\]\r?\n', '') }
  if ($s2 -eq $s) { throw 'no key_pair in the host configuration' }
  if ($s2 -notmatch '(?m)^key_confirmed = true') { throw 'the host key was not confirmed before the rotation' }
  Write-Utf8 $p $s2
  if (-not (Start-Peer $exe)) { throw "the $(Label $exe) host did not come back" }
  Log "   host key pair replaced; the server keeps the old key ($(Label $exe) host)"
}
function Set-Transport([string]$mode) {
  $t = "[options]`n"
  if ($mode -eq 'webrtc') { $t += "enable-webrtc = 'Y'`nenable-udp-punch = 'N'`nenable-ipv6-punch = 'N'`nenable-tcp-punch = 'N'`n" }
  Write-Utf8 "$hostCfg\RustDesk_local.toml" $t
  Write-Utf8 "$ctlRoot\config\RustDesk_local.toml" $t
}
function Attempt([string]$name, [string]$exe, [int]$secs, [string]$extra = '') {
  $v0 = CCount 'Received first video frame'; $h0 = CCount 'Handshake failed'
  $i0 = CCount 'fall back to non-secure'; $s0 = CCount 'secure_connection ok'; $t0 = Typ-Counts
  Log "== ${name}: $(Label $exe) controller connects $extra"
  [Lw]::Start($ctlUser, $script:ctlPw, ("`"$exe`" --connect $script:peerId --password $script:peerPw $extra").Trim(), (Split-Path $exe), $false) | Out-Null
  $outcome = 'none'
  $deadline = (Get-Date).AddSeconds($secs)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep 1
    if ((CCount 'Received first video frame') -gt $v0) { $outcome = 'video'; break }
    if ((CCount 'Handshake failed') -gt $h0) { $outcome = 'refused'; break }
    if ((CCount 'fall back to non-secure') -gt $i0) { $outcome = 'insecure'; break }
  }
  $sec = (CCount 'secure_connection ok') -gt $s0
  if ($outcome -eq 'none' -and $sec) { $outcome = 'secured-no-video' }
  $t1 = Typ-Counts
  $typ = (@('TCP', 'UDP', 'Relay', 'WebRTC') | Where-Object { $t1[$_] -gt $t0[$_] }) -join ' '
  if (-not $typ) { $typ = 'none' }
  Start-Sleep 4
  Shot $name
  Stop-Ctl
  Start-Sleep 12
  Log "   outcome=$outcome transport=$typ secure_connection_ok=$sec"
  [pscustomobject]@{ Outcome = $outcome; Typ = $typ; Secured = $sec }
}
function Session-Ok([string]$name, $a, [string]$typ = '') {
  $ok = ($a.Outcome -eq 'video' -or $a.Outcome -eq 'secured-no-video')
  if ($typ -and $a.Typ -ne $typ) { $ok = $false }
  Res (Verdict $ok) $name "outcome=$($a.Outcome) transport=$($a.Typ) secure_connection_ok=$($a.Secured)"
}
function Reregistered([string]$name, [int]$f0, [int]$r0) {
  $ok = $false
  $deadline = (Get-Date).AddSeconds(40)
  while ((Get-Date) -lt $deadline) {
    if (((HCount 'Force to update pk') -gt $f0) -and ((HCount 'due to key not confirmed') -gt $r0)) { $ok = $true; break }
    Start-Sleep 1
  }
  Res (Verdict $ok) $name "host log: 'Force to update pk' +$((HCount 'Force to update pk') - $f0), 'register_pk ... due to key not confirmed' +$((HCount 'due to key not confirmed') - $r0)"
  Start-Sleep 5
}
# One plain datagram from another local socket to each UDP socket of the host process.
function Send-Datagram {
  $srv = Get-CimInstance Win32_Process -Filter "Name = 'rustdesk.exe'" | Where-Object { $_.CommandLine -match '--server' } | Select-Object -First 1
  if (-not $srv) { Log '   no host process'; return }
  $eps = @(Get-NetUDPEndpoint -OwningProcess $srv.ProcessId -ErrorAction SilentlyContinue)
  Log "   the host has $($eps.Count) UDP socket(s)"
  $bytes = [Text.Encoding]::ASCII.GetBytes('hello')
  foreach ($ep in $eps) {
    $targets = @('127.0.0.1', '::1')
    if ($ep.LocalAddress -notin '0.0.0.0', '::') { $targets = @([string]$ep.LocalAddress) }
    foreach ($t in $targets) {
      try {
        $addr = [Net.IPAddress]::Parse($t)
        $c = New-Object Net.Sockets.UdpClient ($addr.AddressFamily)
        [void]$c.Send($bytes, $bytes.Length, (New-Object Net.IPEndPoint ($addr, [int]$ep.LocalPort)))
        $c.Close()
      } catch {}
    }
  }
  Start-Sleep 3
}

try {
  $lines = @(Get-Content $Secret)
  $ip = $lines[0].Trim(); $key = $lines[1].Trim()
  if (-not $ip -or -not $key) { throw 'server address or key missing' }
  $script:peerPw = 'Rd' + [guid]::NewGuid().ToString('N').Substring(0, 14)
  $script:ctlPw = 'Aa1!' + [guid]::NewGuid().ToString('N')
  $script:peerId = [string](Get-Random -Minimum 100000000 -Maximum 999999999)
  Write-Host "::add-mask::$script:peerPw"; Write-Host "::add-mask::$script:ctlPw"; Write-Host "::add-mask::$script:peerId"

  Log "Windows $([Environment]::OSVersion.Version), screen $([Windows.Forms.Screen]::PrimaryScreen.Bounds.Size)"
  New-Item -ItemType Directory -Force C:\rd-pr | Out-Null
  Copy-Item "$Pr\*" C:\rd-pr -Recurse -Force
  $p = Start-Process msiexec.exe -ArgumentList '/a', "`"$OldMsi`"", '/qn', 'TARGETDIR=C:\rd-old-msi' -Wait -PassThru
  $found = Get-ChildItem C:\rd-old-msi -Recurse -Filter rustdesk.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  $haveOld = [bool]$found
  New-Item -ItemType Directory -Force C:\rd-old | Out-Null
  if ($haveOld) {
    Copy-Item "$($found.DirectoryName)\*" C:\rd-old -Recurse -Force
  } else {
    Res 'FAIL' 'setup' "could not unpack the 1.5.5 package (msiexec exit code $($p.ExitCode)); its scenarios are skipped"
  }
  foreach ($d in 'C:\rd-pr', 'C:\rd-old') { icacls $d /grant '*S-1-5-32-545:(OI)(CI)RX' | Out-Null }
  foreach ($e in @($prExe, $oldExe) | Where-Object { Test-Path $_ }) {
    Log "$(Label $e): version $((Get-Item $e).VersionInfo.ProductVersion), librustdesk.dll sha256 $((Get-FileHash (Join-Path (Split-Path $e) 'librustdesk.dll') -Algorithm SHA256).Hash.Substring(0, 16))"
    try { New-NetFirewallRule -DisplayName "e2e $(Label $e)" -Direction Inbound -Program $e -Action Allow | Out-Null } catch {}
  }

  $serverOptions = "[options]`ncustom-rendezvous-server = '${ip}:41116'`nrelay-server = '${ip}:41117'`nkey = '$key'`nenable-lan-discovery = 'N'`nenable-check-update = 'N'`n"
  if (Test-Path "$env:APPDATA\RustDesk") { Remove-Item "$env:APPDATA\RustDesk" -Recurse -Force }
  New-Item -ItemType Directory -Force $hostCfg | Out-Null
  Write-Utf8 "$hostCfg\RustDesk.toml" "id = '$script:peerId'`npassword = '$script:peerPw'`n"
  Write-Utf8 "$hostCfg\RustDesk2.toml" ($serverOptions + "verification-method = 'use-permanent-password'`napprove-mode = 'password'`nallow-hide-cm = 'Y'`n")
  New-LocalUser -Name $ctlUser -Password (ConvertTo-SecureString $script:ctlPw -AsPlainText -Force) -PasswordNeverExpires | Out-Null
  [Lw]::Start($ctlUser, $script:ctlPw, 'cmd.exe /c exit', 'C:\Windows', $true) | Out-Null
  New-Item -ItemType Directory -Force "$ctlRoot\config" | Out-Null
  Write-Utf8 "$ctlRoot\config\RustDesk2.toml" $serverOptions
  Set-Transport 'tcp'

  $ok = Start-Peer $prExe
  Res (Verdict $ok) '0 registration' $(if ($ok) { 'the PR host registered with the rendezvous server over UDP' } else { 'the PR host did not register with the rendezvous server' })

  $a = Attempt '01-pr-to-pr' $prExe 60
  Session-Ok '1 PR controller -> PR host' $a

  $g0 = HCount 'Ignored a datagram from'
  Send-Datagram
  $g1 = HCount 'Ignored a datagram from'
  Res (Verdict ($g1 -gt $g0)) '2 datagram from another address, PR host' "'Ignored a datagram from' lines: +$($g1 - $g0)"

  Make-Stale $prExe
  $f0 = HCount 'Force to update pk'; $r0 = HCount 'due to key not confirmed'
  $a = Attempt '03-pr-stale-attempt1' $prExe 45
  Res (Verdict ($a.Outcome -eq 'refused')) '3a host key stale, PR controller, attempt 1' "outcome=$($a.Outcome) transport=$($a.Typ)"
  Reregistered '3b the host registers its key again' $f0 $r0
  $a = Attempt '03-pr-stale-attempt2' $prExe 60
  Session-Ok '3c host key stale, PR controller, attempt 2' $a

  Make-Stale $prExe
  $f0 = HCount 'Force to update pk'; $r0 = HCount 'due to key not confirmed'
  $a = Attempt '04-pr-stale-relay-attempt1' $prExe 45 '--relay'
  Res (Verdict ($a.Outcome -eq 'refused')) '4a host key stale, forced relay, attempt 1' "outcome=$($a.Outcome) transport=$($a.Typ)"
  Reregistered '4b the host registers its key again' $f0 $r0
  $a = Attempt '04-pr-stale-relay-attempt2' $prExe 60 '--relay'
  Session-Ok '4c host key stale, forced relay, attempt 2' $a 'Relay'
  Remove-Item "$ctlRoot\config\peers" -Recurse -Force -ErrorAction SilentlyContinue

  Set-Transport 'webrtc'
  Restart-Peer $prExe
  $a = Attempt '05-webrtc-pr-to-pr' $prExe 60
  Session-Ok '5 WebRTC, PR controller -> PR host' $a 'WebRTC'

  if ($haveOld) {
  $a = Attempt '06-webrtc-old-to-pr' $oldExe 60
  Session-Ok '6 WebRTC, 1.5.5 controller -> PR host' $a 'WebRTC'

  Set-Transport 'tcp'
  Make-Stale $prExe
  $a = Attempt '07-old-stale' $oldExe 45
  Res (Verdict ($a.Outcome -eq 'insecure')) "7 host key stale, 1.5.5 controller (the release's behaviour)" "outcome=$($a.Outcome) transport=$($a.Typ)"

  Make-Stale $oldExe
  $f0 = HCount 'Force to update pk'; $r0 = HCount 'due to key not confirmed'
  $a = Attempt '08-old-host-stale-attempt1' $prExe 45
  Res (Verdict ($a.Outcome -eq 'refused')) '8a 1.5.5 host with a stale key, PR controller, attempt 1' "outcome=$($a.Outcome) transport=$($a.Typ)"
  Reregistered '8b the 1.5.5 host registers its key again' $f0 $r0
  $a = Attempt '08-old-host-stale-attempt2' $prExe 60
  Session-Ok '8c 1.5.5 host with a stale key, PR controller, attempt 2' $a

  $n0 = HCount 'Non-protobuf message bytes received'
  Send-Datagram
  $n1 = HCount 'Non-protobuf message bytes received'
  Res 'INFO' '9 datagram from another address, 1.5.5 host' "'Non-protobuf message bytes received' lines: +$($n1 - $n0)"

  Set-Transport 'webrtc'
  Restart-Peer $oldExe
  $a = Attempt '10-webrtc-pr-to-old' $prExe 60
  Session-Ok '10 WebRTC, PR controller -> 1.5.5 host' $a 'WebRTC'
  }

  # Default configuration: the PR host against the public server.
  Stop-Peer
  Rename-Item $hostCfg 'config-custom'
  New-Item -ItemType Directory -Force $hostCfg | Out-Null
  $g0 = HCount 'Ignored a datagram from'; $l0 = HCount 'Latency of'
  Start-Process $prExe -ArgumentList '--server' -WorkingDirectory (Split-Path $prExe) | Out-Null
  $ok = $false
  $deadline = (Get-Date).AddSeconds(90)
  while ((Get-Date) -lt $deadline) { if (Confirmed) { $ok = $true; break }; Start-Sleep 1 }
  Start-Sleep 3
  Res (Verdict $ok) '11 default configuration, PR host' "key confirmed by the public server: $ok; 'Latency of' lines +$((HCount 'Latency of') - $l0); 'Ignored a datagram from' lines +$((HCount 'Ignored a datagram from') - $g0)"
} catch {
  Res 'FAIL' 'script' "$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
} finally {
  Stop-Peer
  New-Item -ItemType Directory -Force "$Out\logs\host", "$Out\logs\controller" | Out-Null
  Copy-Item "$env:APPDATA\RustDesk\log\*" "$Out\logs\host" -Recurse -Force -ErrorAction SilentlyContinue
  Copy-Item "$ctlRoot\log\*" "$Out\logs\controller" -Recurse -Force -ErrorAction SilentlyContinue
  Log "done, failed=$script:failed"
}
if ($script:failed) { exit 1 }
