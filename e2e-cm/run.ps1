# Throwaway e2e on Windows for two connection manager fixes. The host is installed as a
# service, so it reads and writes files in the connection manager (CM) process: first the
# official 1.5.5 exe, then the PR build over it. The Flutter controller of the PR build runs in
# flutter test. SCENARIO is download (CM read error log) or upload (final rename fails).
# Run from flutter\.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$scenario = $env:SCENARIO
$sysRoot = 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk'
$env:TRANSFER_PASSWORD = 'Rd' + [guid]::NewGuid().ToString('N').Substring(0, 16)
Write-Output "::add-mask::$env:TRANSFER_PASSWORD"
$utf8 = New-Object System.Text.UTF8Encoding($false)
New-Item -ItemType Directory -Force "$sysRoot\config" | Out-Null
[IO.File]::WriteAllText("$sysRoot\config\RustDesk.toml", "password = '$env:TRANSFER_PASSWORD'`n", $utf8)
[IO.File]::WriteAllText("$sysRoot\config\RustDesk2.toml", @"
[options]
direct-server = 'Y'
custom-rendezvous-server = '127.0.0.1'
verification-method = 'use-permanent-password'
approve-mode = 'password'
"@, $utf8)
New-Item -ItemType Directory -Force "$env:APPDATA\RustDesk\config" | Out-Null
[IO.File]::WriteAllText("$env:APPDATA\RustDesk\config\RustDesk2.toml", "[options]`ncustom-rendezvous-server = '127.0.0.1'`n", $utf8)
$inst = 'C:\Program Files\RustDesk'
$out = "$env:RUNNER_TEMP\e2e-out"
New-Item -ItemType Directory -Force $out | Out-Null

function Install-Host($exe, $label) {
    $p = Start-Process -FilePath $exe -ArgumentList '--silent-install' -PassThru
    if (-not $p.WaitForExit(240000)) { Write-Output "silent install of $label still running after 240 s" }
    Start-Sleep 5
    $deadline = (Get-Date).AddSeconds(180)
    while ((Get-Date) -lt $deadline -and -not (Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue)) { Start-Sleep 3 }
    if (-not (Get-NetTCPConnection -LocalPort 21118 -State Listen -ErrorAction SilentlyContinue)) { throw "$label is not listening on 21118" }
    "installed $label, librustdesk.dll $((Get-FileHash "$inst\librustdesk.dll").Hash.Substring(0, 16))"
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Save-Screen($path) {
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}

# Holds a file open from another process: share 'None' blocks opening it, 'ReadWrite' still
# lets others open it but blocks a rename over it (no delete sharing), like an Office document.
function Hold-File($path, $share) {
    $cmd = "`$f = [IO.File]::Open('$path', 'Open', 'ReadWrite', '$share'); Start-Sleep 7200"
    $p = Start-Process powershell -ArgumentList '-NoProfile', '-Command', $cmd -WindowStyle Hidden -PassThru
    Start-Sleep 3
    $p
}

$fx = 'C:\fx'
$env:REPRO_ROOT = $fx
$holders = @()
if ($scenario -eq 'download') {
    New-Item -ItemType Directory -Force "$fx\big", "$fx\y", "$fx\z" | Out-Null
    $rnd = New-Object byte[] (300MB)
    (New-Object Random 17).NextBytes($rnd)
    [IO.File]::WriteAllBytes("$fx\big\blob.bin", $rnd)
    foreach ($d in @('y', 'z')) { 1..5 | ForEach-Object { Set-Content -Path ("$fx\$d\f{0}.txt" -f $_) -Value "file $_" } }
    $holders += Hold-File "$fx\y\f1.txt" 'None'
    $locked = $false
    try { [IO.File]::OpenRead("$fx\y\f1.txt").Close() } catch [IO.IOException] { $locked = $true }
    Write-Output "fixture: big 300 MB, y 5 files with f1.txt held open (share None, locked=$locked), z 5 files"
} else {
    New-Item -ItemType Directory -Force "$fx\up" | Out-Null
    [IO.File]::WriteAllText("$fx\up\doc.txt", 'uploaded version')
}

New-Item -ItemType Directory -Force C:\ctlpr | Out-Null
Copy-Item "$env:RUNNER_TEMP\prbuild\*" C:\ctlpr -Recurse -Force
$path0 = $env:PATH
$counts = "$out\counts.txt"
"Windows Server 2022 | host installed as a service | direct loopback | PR $env:PR_SHA | scenario $scenario" | Set-Content $counts

function Run-Phase($name) {
    $ErrorActionPreference = 'Continue'
    $env:PATH = "C:\ctlpr;$path0"
    $env:TRANSFER_LIB = 'C:\ctlpr\librustdesk.dll'
    $env:TRANSFER_BUILD = $name
    $env:REPRO_SCENARIO = $scenario
    $env:REPRO_SHOT_REQ = "$out\$name.req"
    $env:REPRO_SHOT_DONE = "$out\$name.done"
    if ($scenario -eq 'upload') {
        $dest = "$fx\updest-$name"
        New-Item -ItemType Directory -Force $dest | Out-Null
        [IO.File]::WriteAllText("$dest\doc.txt", 'original')
        $env:REPRO_UPLOAD_DEST = $dest
        $script:holders += Hold-File "$dest\doc.txt" 'ReadWrite'
    }
    "$name (host librustdesk.dll $((Get-FileHash "$inst\librustdesk.dll").Hash.Substring(0, 16)), controller $((Get-FileHash $env:TRANSFER_LIB).Hash.Substring(0, 16)))" | Add-Content $counts
    $log = "$out\$name.log"
    $t = Start-Process -FilePath (Get-Command flutter).Source -ArgumentList 'test', '--no-pub', '-r', 'expanded', '--timeout', '600s', 'test\repro_cm_test.dart' `
        -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    $deadline = (Get-Date).AddMinutes(9)
    while (-not $t.HasExited -and (Get-Date) -lt $deadline) {
        if ((Test-Path $env:REPRO_SHOT_REQ) -and -not (Test-Path $env:REPRO_SHOT_DONE)) {
            Save-Screen "$out\$name.png"
            Set-Content $env:REPRO_SHOT_DONE 'ok'
        }
        Start-Sleep -Milliseconds 500
    }
    if (-not $t.HasExited) { $t.Kill() }
    Get-Content $log, "$log.err" -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '\d{9}' }
    Select-String -Path $log -Pattern '^RESULT |^Connected to ' | ForEach-Object { $_.Line } | Add-Content $counts
    if ($scenario -eq 'upload') {
        "check ${name}: doc.txt='$([IO.File]::ReadAllText("$dest\doc.txt"))' " +
            "doc.txt.download exists=$(Test-Path "$dest\doc.txt.download") " +
            "files=$((Get-ChildItem -LiteralPath $dest -Force | ForEach-Object Name) -join ',')" | Add-Content $counts
    }
    $ErrorActionPreference = 'Stop'
}

Install-Host "$env:RUNNER_TEMP\pkg\rustdesk.exe" 'official 1.5.5' | Add-Content $counts
Run-Phase 'host155'
Start-Sleep 5
Install-Host "$env:RUNNER_TEMP\prbuild\rustdesk.exe" 'PR build' | Add-Content $counts
if ((Get-FileHash "$inst\librustdesk.dll").Hash -ne (Get-FileHash 'C:\ctlpr\librustdesk.dll').Hash) { throw 'the PR build did not replace 1.5.5' }
Run-Phase 'hostpr'

$holders | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | ForEach-Object { "process session $($_.SessionId): $($_.CommandLine)" } | Add-Content $counts
Get-Content $counts
