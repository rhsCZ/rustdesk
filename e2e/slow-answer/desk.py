#!/usr/bin/env python3
"""What a device shows as its status when its rendezvous server answers every registration late.

  desk.py <before app> <after app> <hbbs> <out dir> [<delay ms> ...]

Runs on a Windows or macOS runner. The server is rustdesk-server's hbbs on this machine; a relay
in front of it (udpdelay.py) holds its answers back. Each build starts as a new device twice:
straight at the server, then through the relay. Kept per start: a screenshot of the main window,
the "Latency of" lines of the service's log and what the relay carried.

Screenshots show the device's ID and go to <out dir>-raw, which the workflow encrypts.
"""
import os, platform, re, shutil, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
WIN = platform.system() == 'Windows'
BEFORE, AFTER, HBBS, OUT = [os.path.abspath(a) for a in sys.argv[1:5]]
DELAYS = [int(a) for a in sys.argv[5:]] or [1200]
RAW = OUT + '-raw'
WORK = OUT + '-work'
SRV, FRONT = 31116, 32116
WAIT = int(os.environ.get('WAIT', '75'))
if WIN:
    CFG = os.path.join(os.environ['APPDATA'], 'RustDesk', 'config')
    LOGS = os.path.join(os.environ['APPDATA'], 'RustDesk', 'log')
else:
    CFG = os.path.expanduser('~/Library/Preferences/com.carriez.RustDesk')
    LOGS = os.path.expanduser('~/Library/Logs/RustDesk')
for d in (OUT, RAW, WORK):
    os.makedirs(d, exist_ok=True)
T0 = time.time()
FAILS = []
MYID = ''


def scrub(text):
    return text.replace(MYID, '<id>') if MYID else text


def log(msg):
    line = scrub('%7.1f %s' % (time.time() - T0, msg))
    print(line, flush=True)
    with open(os.path.join(OUT, 'timeline.txt'), 'a') as f:
        f.write(line + '\n')


def check(name, ok, detail=''):
    log('%s %s%s' % ('PASS' if ok else 'FAIL', name, ' - ' + detail if detail else ''))
    if not ok:
        FAILS.append(name)


def names():
    return ('rustdesk.exe',) if WIN else ('/Contents/MacOS/RustDesk',)


def kill_apps():
    if WIN:
        subprocess.run(['taskkill', '/F', '/T', '/IM', 'rustdesk.exe'], capture_output=True)
    else:
        ps = subprocess.run(['ps', '-axo', 'pid=,comm='], capture_output=True, text=True).stdout
        for line in ps.splitlines():
            pid, _, comm = line.strip().partition(' ')
            if comm.strip().endswith('/Contents/MacOS/RustDesk'):
                try:
                    os.kill(int(pid), 9)
                except OSError:
                    pass
    time.sleep(3)


def stop(p):
    if p is None:
        return
    if WIN:
        subprocess.run(['taskkill', '/F', '/T', '/PID', str(p.pid)], capture_output=True)
    else:
        p.kill()
    try:
        p.wait(10)
    except subprocess.TimeoutExpired:
        pass


def spawn(cmd, name, cwd=None):
    f = open(os.path.join(RAW, name + '.out'), 'ab')
    return subprocess.Popen(cmd, stdout=f, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, cwd=cwd)


def server_up(tag):
    """A new hbbs with an empty database, and its public key."""
    d = os.path.join(WORK, 'hbbs-' + tag)
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    p = spawn([HBBS, '-p', str(SRV)], 'hbbs-' + tag, cwd=d)
    pub = os.path.join(d, 'id_ed25519.pub')
    for _ in range(40):
        if os.path.exists(pub) and os.path.getsize(pub) > 0:
            break
        time.sleep(0.5)
    time.sleep(2)
    return p, open(pub).read().strip()


def wipe(d):
    for _ in range(8):
        if WIN and os.path.lexists(d):
            subprocess.run(['cmd', '/c', 'rmdir', '/s', '/q', d], capture_output=True)
        shutil.rmtree(d, ignore_errors=True)
        if not os.path.lexists(d):
            return
        time.sleep(2)
    left = [f for _, _, fs in os.walk(d) for f in fs]
    log('  %s is still there with %d files: %s' % (os.path.basename(d), len(left), ', '.join(left[:8])))
    if WIN:
        r = subprocess.run(['cmd', '/c', 'rmdir', '/s', '/q', d], capture_output=True, text=True)
        log('  rmdir says: ' + (r.stderr or r.stdout).strip()[:200])
        t = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq rustdesk.exe'], capture_output=True, text=True).stdout
        log('  rustdesk.exe processes: %d' % t.count('rustdesk.exe'))
    for root, _, fs in os.walk(d):
        for f in fs:
            try:
                os.remove(os.path.join(root, f))
            except OSError as e:
                log('  cannot remove %s: %s' % (f, type(e).__name__))


def configure(port, key):
    for d in (CFG, LOGS):
        wipe(d)
    os.makedirs(CFG, exist_ok=True)
    opts = {'custom-rendezvous-server': '127.0.0.1:%d' % port, 'key': key, 'enable-lan-discovery': 'N',
            'enable-check-update': 'N'}
    with open(os.path.join(CFG, 'RustDesk2.toml'), 'w', newline='\n') as f:
        f.write("rendezvous_server = ''\nnat_type = 0\nserial = 0\n\n[options]\n" + ''.join("%s = '%s'\n" % kv for kv in opts.items()))


def get_id(app):
    for _ in range(4):
        try:
            r = subprocess.run([app, '--get-id'], capture_output=True, text=True, timeout=60)
            m = re.search(r'\b(\d{6,12})\b', r.stdout)
            if m:
                return m.group(1)
        except (subprocess.TimeoutExpired, OSError):
            pass
        time.sleep(3)
    return ''


def latency_lines():
    """The service's "Latency of" lines: one is logged each time a latency is published for the host."""
    hits = []
    for root, _, files in os.walk(LOGS):
        for n in files:
            try:
                for line in open(os.path.join(root, n), errors='replace'):
                    if 'Latency of' in line:
                        hits.append(os.path.basename(root) + ': ' + re.sub(r'^.*?(Latency of)', r'\1', line.strip()))
            except OSError:
                pass
    return hits


def screenshot(tag):
    path = os.path.join(RAW, tag + '.png')
    try:
        from PIL import ImageGrab
        ImageGrab.grab().save(path)
    except Exception as e:
        log('  screenshot failed: %s' % type(e).__name__)
        if not WIN:
            subprocess.run(['screencapture', '-x', path], capture_output=True)
    log('  screenshot %s.png%s' % (tag, '' if os.path.exists(path) else ' (missing)'))


def window_texts(tag):
    """Windows only, best effort: the main window's texts as UI Automation gives them."""
    if not WIN:
        return ''
    ps = r'''
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$ids = Get-CimInstance Win32_Process -Filter "Name='rustdesk.exe'" | Where-Object { $_.CommandLine -notmatch '--' } | ForEach-Object { $_.ProcessId }
foreach ($p in Get-Process -Id $ids -ErrorAction SilentlyContinue) {
  if ($p.MainWindowHandle -eq 0) { continue }
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($e in $all) { $n = $e.Current.Name; if ($n) { $n } }
}
'''
    try:
        r = subprocess.run(['powershell', '-NoProfile', '-Command', ps], capture_output=True, text=True, timeout=90)
        text = r.stdout
    except Exception as e:
        return 'failed: %s' % type(e).__name__
    with open(os.path.join(RAW, tag + '-texts.txt'), 'w', encoding='utf-8') as f:
        f.write(text)
    return text


STATUS = ('Ready', 'Connecting to the RustDesk network...', 'Not ready. Please check your connection')


def phase(build, app, delay):
    """One start of `app` as a new device. delay 0 is straight at the server."""
    global MYID
    tag = '%s-%s' % (build, 'direct' if not delay else '%dms' % delay)
    name = '%s build, %s' % (build, 'no delay' if not delay else 'answers %d ms late' % delay)
    log('--- %s' % name)
    kill_apps()
    srv, key = server_up(tag)
    relay = None
    stats = os.path.join(OUT, tag + '-relay.txt')
    if delay:
        relay = spawn([sys.executable, os.path.join(HERE, 'udpdelay.py'), str(FRONT), '127.0.0.1', str(SRV), str(delay), stats], 'relay-' + tag)
        time.sleep(1)
    configure(FRONT if delay else SRV, key)
    svc = spawn([app, '--server'], 'server-' + tag)
    time.sleep(8)
    ui = spawn([app], 'main-' + tag)
    time.sleep(WAIT)
    MYID = get_id(app)
    check('%s: the device has an ID' % name, bool(MYID))
    screenshot(tag)
    texts = window_texts(tag)
    shown = [s for s in STATUS if s in texts.splitlines()]
    if WIN:
        log('  status text in the main window (UI Automation): %s' % (', '.join(shown) or 'not read'))
    every = latency_lines()
    lat = [l for l in every if float((re.search(r': (-?[0-9.]+)ms', l) or [0, '0'])[1]) > 0]
    log('  "Latency of" lines in the log: %d, above 0: %d%s' % (len(every), len(lat), ''.join('\n            ' + l for l in every[:4])))
    answers = 0
    if delay:
        try:
            for line in open(stats):
                log('  relay: ' + line.strip())
                m = re.match(r'to device\s+register_(?:peer|pk)_response (\d+)', line)
                if m:
                    answers += int(m.group(1))
        except OSError:
            log('  relay: no stats')
        check('%s: the server answered the registrations, and the answers reached the device' % name, answers >= 3, '%d answers' % answers)
    if not delay:
        check('%s: a latency is published (the status is Ready)' % name, len(lat) >= 1)
        if shown:
            check('%s: the main window says Ready' % name, shown == ['Ready'], ', '.join(shown))
    elif build == 'before':
        check('%s: no latency above 0 is ever published (the status stays Connecting): the bug' % name, len(lat) == 0)
        if shown:
            check('%s: the main window says Connecting' % name, shown == [STATUS[1]], ', '.join(shown))
    else:
        check('%s: a latency is published (the status is Ready)' % name, len(lat) >= 1)
        if shown:
            check('%s: the main window says Ready' % name, shown == ['Ready'], ', '.join(shown))
    stop(ui)
    stop(svc)
    kill_apps()
    stop(relay)
    stop(srv)
    dst = os.path.join(RAW, 'logs-' + tag)
    shutil.rmtree(dst, ignore_errors=True)
    try:
        shutil.copytree(LOGS, dst)
    except (OSError, shutil.Error) as e:
        log('  logs not copied: %s' % type(e).__name__)


log('%s %s %s; python %s' % (platform.system(), platform.release(), platform.machine(), platform.python_version()))
for build, app in (('before', BEFORE), ('after', AFTER)):
    v = subprocess.run([app, '--version'], capture_output=True, text=True, timeout=60).stdout.strip()
    log('%s build: version %s' % (build, v or '?'))
    phase(build, app, 0)
    for d in DELAYS:
        phase(build, app, d)
log('%d checks failed%s' % (len(FAILS), ': ' + '; '.join(FAILS) if FAILS else ''))
sys.exit(1 if FAILS else 0)
