# One session over WebRTC on this runner with the released 1.5.5 build: the host is the runner's own account running
# `--server`, the controller a second local account running `--connect`. While the session shows video, the system
# clock is set back in small steps. Counts of log lines before and after each step say whether the session went on.
$ErrorActionPreference = 'Stop'
function Step($n) { Write-Output "`n===== $n" }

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

$ip = $env:RD_SERVER_IP
$key = $env:RD_SERVER_KEY
if (-not $ip -or -not $key) { throw 'server address or key missing' }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$serverOptions = "rendezvous_server = ''`nnat_type = 0`nserial = 0`n`n[options]`ncustom-rendezvous-server = '${ip}:46116'`nrelay-server = '${ip}:46117'`nkey = '$key'`nenable-lan-discovery = 'N'`nenable-check-update = 'N'`n"
$localOptions = "[options]`nenable-webrtc = 'Y'`nenable-udp-punch = 'N'`nenable-ipv6-punch = 'N'`nenable-tcp-punch = 'N'`n"
$ctlRoot = 'C:\Users\e2ectl\AppData\Roaming\RustDesk'
$hostRoot = "$env:APPDATA\RustDesk"
$out = "$env:RUNNER_TEMP\out"
New-Item -ItemType Directory -Force $out | Out-Null
$results = @()
$hostPw = 'Rd' + [guid]::NewGuid().ToString('N').Substring(0, 14)
$ctlPw = 'Aa1!' + [guid]::NewGuid().ToString('N')
Write-Output "::add-mask::$hostPw"; Write-Output "::add-mask::$ctlPw"
$hostId = $null
try {
Step 'the public rendezvous names resolve to this machine'
foreach ($h in 'rs-ny', 'rs-sg', 'rs-cn', 'rs-ph', 'api', 'admin') { Add-Content -Path C:\Windows\System32\drivers\etc\hosts -Value "127.0.0.1 $h.rustdesk.com" }

Step 'unpack the release where both accounts can run it'
$p = Start-Process msiexec.exe -ArgumentList '/a', "`"$env:RD_MSI`"", '/qn', 'TARGETDIR=C:\rd-old-msi' -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "msiexec $($p.ExitCode)" }
$exe = (Get-ChildItem C:\rd-old-msi -Recurse -Filter rustdesk.exe | Select-Object -First 1).FullName
if (-not $exe) { throw 'unpack failed' }
$dir = Split-Path $exe
icacls C:\rd-old-msi /grant '*S-1-5-32-545:(OI)(CI)RX' /T /Q | Out-Null

Step 'time service on this image (read before it is stopped)'
try { w32tm /query /configuration 2>$null | Select-String 'MaxAllowedPhaseOffset|SpecialPollInterval|MaxNegPhaseCorrection|MaxPosPhaseCorrection|^Type|UpdateInterval' | ForEach-Object { $_.Line.Trim() } } catch { Write-Output 'w32tm query failed' }
Get-Service w32time, vmictimesync -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name): $($_.Status)" }

Step 'host: runner account, permanent password'
New-Item -ItemType Directory -Force "$hostRoot\config" | Out-Null
[IO.File]::WriteAllText("$hostRoot\config\RustDesk.toml", "password = '$hostPw'`n", $utf8)
[IO.File]::WriteAllText("$hostRoot\config\RustDesk2.toml", $serverOptions + "verification-method = 'use-permanent-password'`napprove-mode = 'password'`n", $utf8)
[IO.File]::WriteAllText("$hostRoot\config\RustDesk_local.toml", $localOptions, $utf8)
Start-Process $exe -ArgumentList '--server' -WorkingDirectory $dir | Out-Null
$deadline = (Get-Date).AddSeconds(120)
while ((Get-Date) -lt $deadline) {
    if (Select-String -Path "$hostRoot\config\RustDesk.toml" -Pattern '^key_confirmed = true' -Quiet -ErrorAction SilentlyContinue) {
        Start-Process $exe -ArgumentList '--get-id' -RedirectStandardOutput "$env:RUNNER_TEMP\id.txt" -NoNewWindow -Wait
        $hostId = (Get-Content "$env:RUNNER_TEMP\id.txt" -Raw).Trim()
        if ($hostId -match '^\d+$') { break }
    }
    Start-Sleep 2
}
if ($hostId -notmatch '^\d+$') { throw 'host did not register with the rendezvous server' }
Write-Output "::add-mask::$hostId"
Write-Output 'host registered'

Step 'controller: second local account, WebRTC only'
$ctlUser = 'e2ectl'
New-LocalUser -Name $ctlUser -Password (ConvertTo-SecureString $ctlPw -AsPlainText -Force) -PasswordNeverExpires | Out-Null
[Lw]::Start($ctlUser, $ctlPw, 'cmd.exe /c exit', 'C:\Windows', $true) | Out-Null
New-Item -ItemType Directory -Force "$ctlRoot\config" | Out-Null
[IO.File]::WriteAllText("$ctlRoot\config\RustDesk2.toml", $serverOptions, $utf8)
[IO.File]::WriteAllText("$ctlRoot\config\RustDesk_local.toml", $localOptions, $utf8)

function Count($root, $pattern) {
    @(Get-ChildItem "$root\log" -Recurse -File -Filter *.log -ErrorAction SilentlyContinue |
        Select-String -Pattern $pattern -ErrorAction SilentlyContinue).Count
}
function Snapshot {
    [ordered]@{
        established  = Count $ctlRoot 'used to establish WebRTC connection'
        relay        = Count $ctlRoot 'used to establish Relay connection'
        firstFrame   = Count $ctlRoot 'Received first video frame'
        ctlReset     = Count $ctlRoot 'Reset by the peer|Connection closed'
        ctlClockErr  = Count $ctlRoot 'ErrInvalidSystemTime'
        ctlFailed    = Count $ctlRoot 'peer connection state: failed'
        hostOpened   = Count $hostRoot 'Connection opened'
        hostClosed   = Count $hostRoot 'Connection closed'
        hostClockErr = Count $hostRoot 'ErrInvalidSystemTime'
        hostFailed   = Count $hostRoot 'peer connection state: failed'
    }
}
function Diff($a, $b) { ($a.Keys | ForEach-Object { $d = $b[$_] - $a[$_]; if ($d -ne 0) { "$_ +$d" } }) -join ', ' }

[Lw]::Start($ctlUser, $ctlPw, "`"$exe`" --connect $hostId --password $hostPw", $dir, $false) | Out-Null
$deadline = (Get-Date).AddSeconds(90)
while ((Get-Date) -lt $deadline) { if ((Count $ctlRoot 'Received first video frame') -gt 0) { break }; Start-Sleep 2 }
$s0 = Snapshot
if ((Count $ctlRoot 'rendezvous server:') -eq 0 -or (Count $ctlRoot 'rendezvous server:.*rustdesk\.com') -gt 0) { throw 'configuration not in effect, stopping' }
Write-Output "session: WebRTC established $($s0.established), relay $($s0.relay), first video frame $($s0.firstFrame)"
if ($s0.established -lt 1 -or $s0.firstFrame -lt 1) { throw 'no WebRTC session with video' }

Step 'screen activity on the host, then a quiet reference period'
Start-Process powershell -ArgumentList '-NoProfile', '-Command', 'while ($true) { Write-Host ([guid]::NewGuid()) ([guid]::NewGuid()) ([guid]::NewGuid()); Start-Sleep -Milliseconds 40 }' | Out-Null
Start-Sleep 20
$s1 = Snapshot
$results += "20 s without a clock change: $(if (Diff $s0 $s1) { Diff $s0 $s1 } else { 'no new line' })"

Step 'stop the time services and step the clock'
Stop-Service w32time -Force -ErrorAction SilentlyContinue
Stop-Service vmictimesync -Force -ErrorAction SilentlyContinue
$total = 0
foreach ($step in @(-2, -2, -2, -2, -2, -2, -30, -30, 82)) {
    $a = Snapshot
    Set-Date -Adjust ([TimeSpan]::FromSeconds($step)) | Out-Null
    $total += $step
    Start-Sleep 12
    $b = Snapshot
    $d = Diff $a $b
    $results += "clock $step s (total $total s): $(if ($d) { $d } else { 'no new line' })"
}
$alive = @(Get-CimInstance Win32_Process -Filter "Name = 'rustdesk.exe'").Count
$results += "rustdesk processes at the end: $alive"
} finally {
Start-Service vmictimesync -ErrorAction SilentlyContinue
Start-Service w32time -ErrorAction SilentlyContinue
w32tm /resync /force 2>$null | Out-Null
Step 'results'
$results | ForEach-Object { Write-Output "RESULT $_" }
$results | Out-File -Encoding utf8 "$out\results.txt"
New-Item -ItemType Directory -Force "$out\host", "$out\controller" | Out-Null
Copy-Item "$hostRoot\log\*" "$out\host" -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item "$ctlRoot\log\*" "$out\controller" -Recurse -Force -ErrorAction SilentlyContinue
$secrets = @(@($ip, $key, $hostPw, $ctlPw, $hostId) | Where-Object { $_ })
Get-ChildItem $out -Recurse -File | ForEach-Object {
    $t = [IO.File]::ReadAllText($_.FullName)
    foreach ($s in $secrets) { $t = $t.Replace($s, '<redacted>') }
    [IO.File]::WriteAllText($_.FullName, $t, $utf8)
}
Get-CimInstance Win32_Process -Filter "Name = 'rustdesk.exe'" | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
