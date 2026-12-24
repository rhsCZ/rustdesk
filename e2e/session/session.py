# session.py <secret> <out> <name>=<RustDesk.app> ...: real RustDesk controller on macOS -> X11 Linux peers.
# Types distinct letters around an event tap timeout; the peers log what arrives, with UTC times.
import datetime, glob, os, re, shutil, signal, subprocess, sys, time

sec, OUT = open(sys.argv[1]).read().split("\n"), sys.argv[2]
IP, (PA, WA), (PB, WB) = sec[0], sec[1].split(), sec[2].split()
APPS = [a.split("=", 1) for a in sys.argv[3:]]
os.makedirs(OUT, exist_ok=True)
CFG = os.path.expanduser("~/Library/Preferences/com.carriez.RustDesk")
LOGS = os.path.expanduser("~/Library/Logs/RustDesk")
KEYS = dict(a=0, s=1, d=2, f=3, h=4, g=5, z=6, x=7, c=8, v=9, b=11, q=12, w=13, e=14, r=15, y=16, t=17, o=31, u=32, i=34, p=35, l=37, j=38, k=40, n=45, m=46)
SHIFT = 0x20002
tl = open(f"{OUT}/timeline.txt", "a", buffering=1)


def log(s):
    t = datetime.datetime.now(datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3]
    tl.write(f"{t} {s}\n")
    print(t, s, flush=True)


class Ev:
    def __init__(self, sudo=False):
        self.p = subprocess.Popen((["sudo"] if sudo else []) + ["./ev"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)

    def __call__(self, s):
        self.p.stdin.write(s + "\n")
        return self.p.stdout.readline().strip()


ev, root = Ev(), Ev(True)


def geom():
    o = subprocess.run(["./geom", "geom"], capture_output=True, text=True).stdout
    w = [list(map(float, l.split()[1:5])) for l in o.splitlines() if l.startswith("win")]
    return max(w, key=lambda v: v[2] * v[3]) if w else None


def shot(n):
    subprocess.run(["screencapture", "-x", f"{OUT}/{n}.png"])


class App:
    def __init__(self, name, path):
        self.name, self.exe = name, f"{path}/Contents/MacOS/RustDesk"
        subprocess.run(["pkill", "-9", "-x", "RustDesk"]); time.sleep(1)
        shutil.rmtree(CFG, ignore_errors=True); shutil.rmtree(LOGS, ignore_errors=True); os.makedirs(CFG)
        open(f"{CFG}/RustDesk2.toml", "w").write("[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n")
        open(f"{CFG}/RustDesk_local.toml", "w").write("[options]\nenable-check-update = 'N'\n")
        self.start()

    def start(self):
        self.p = self.connect("peer-a.test", PA, WA)
        time.sleep(40)
        self.focus()

    def connect(self, host, port, pw):
        return subprocess.Popen([self.exe, "--connect", f"{host}:{port}", "--password", pw], stdout=open(f"{OUT}/{self.name}-stdout.txt", "a"), stderr=subprocess.STDOUT)

    def focus(self):
        g = geom(); log(f"window {g} {self.taps()}")
        if g:
            self.c = (g[0] + g[2] / 2, g[1] + g[3] / 2 + 40)
            ev("click %f %f" % self.c); time.sleep(1)

    def taps(self):
        return ev(f"taps {self.p.pid}")

    def type(self, s, what, flags=0):
        log(f"[{self.name}] type {s!r}: {what}; {self.taps()}")
        for c in s:
            ev(f"key {KEYS[c]} {flags}"); time.sleep(0.12)
        time.sleep(1.2)

    def stop3(self, key):
        os.kill(self.p.pid, signal.SIGSTOP); time.sleep(0.1); ev(f"key {KEYS[key]}"); time.sleep(3)
        t = self.taps(); os.kill(self.p.pid, signal.SIGCONT); time.sleep(1.5)
        log(f"[{self.name}] process stopped 3 s, {key!r} typed meanwhile; while stopped: {t}")

    def busy(self, key, ms=3000):
        q = subprocess.Popen(["sudo", "./ev"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        q.stdin.write(f"stallmain {self.p.pid} {ms}\n"); q.stdin.flush(); time.sleep(0.4)
        ev(f"key {KEYS[key]}"); r = q.communicate()[0].strip(); time.sleep(1.5)
        log(f"[{self.name}] main thread suspended {ms} ms, {key!r} typed meanwhile: {r}")

    def loglines(self):
        n = []
        for f in glob.glob(f"{LOGS}/*.log"):
            n += [re.sub(r"\[[^\]]*/rdev-[^/]*/", "[rdev/", l.strip()) for l in open(f, errors="replace") if "event tap" in l]
        return sorted(n)

    def end(self):
        for l in self.loglines(): log(f"[{self.name}] RustDesk log: {l}")
        shutil.copytree(LOGS, f"{OUT}/{self.name}-logs", dirs_exist_ok=True)
        subprocess.run(["pkill", "-9", "-x", "RustDesk"]); self.p.wait(); time.sleep(3)


for name, path in APPS:
    log(f"===== {name}")
    a = App(name, path); shot(f"{name}-1-session")
    a.type("abc", "before any stall"); a.stop3("z")
    a.type("def", "right after the timeout"); x, y = a.c
    ev(f"click {x + 30} {y + 30}"); log(f"[{name}] mouse click sent"); time.sleep(1)
    ev("move 500 3"); time.sleep(1); ev(f"move {x} {y}"); time.sleep(1); a.type("ghi", "pointer left the window and came back")
    time.sleep(30); a.type("jkl", "30 s later"); shot(f"{name}-2-after")
    a.connect("peer-b.test", PB, WB); time.sleep(25); a.focus(); a.type("mno", "second session, other peer"); shot(f"{name}-3-second")
    a.end()

    log(f"===== {name}, relaunched, main thread stall")
    a = App(name, path); a.type("pqr", "after quitting and starting again"); a.busy("x")
    a.type("stu", "after the main thread stall")
    good = a.loglines()
    if name.startswith("pr29"):
        for i in range(10):
            a.stop3("z") if i % 2 else a.busy("x")
            if i % 4 > 1: ev(f"move {a.c[0] + i} {a.c[1]}"); time.sleep(0.3)
            a.type("vwy", f"round {i + 1} of 10, mouse moved first={i % 4 > 1}")
        ev(f"md 56 {SHIFT}"); time.sleep(0.3); log(f"[{name}] Shift down")
        os.kill(a.p.pid, signal.SIGSTOP); time.sleep(0.1); ev(f"key {KEYS['z']} {SHIFT}"); time.sleep(2); ev("mu 56 0"); time.sleep(1); os.kill(a.p.pid, signal.SIGCONT); time.sleep(1.5)
        log(f"[{name}] Shift was released during the stop")
        a.type("abc", "no modifier held locally")
        ev(f"md 56 {SHIFT}"); time.sleep(0.1); ev("mu 56 0"); time.sleep(0.3); log(f"[{name}] Shift tapped once")
        a.type("def", "after one Shift tap")
    a.end()
log("===== end")
