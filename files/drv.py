"""drv.py <out> <before app> <after app> <scenario>[:n] ...

A real Flutter client against 127.0.0.1:21118 on Linux, Windows and macOS. The host is `--server` of
the same build (scenario real) or a small protocol host in this process, which ends its sessions with
a reset (rst) or a clean close (fin) and can stop listening.
"""
import hashlib, os, secrets, select, shutil, socket, struct, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(os.path.dirname(HERE), "gen"); os.makedirs(GEN, exist_ok=True)
subprocess.run([sys.executable, "-m", "grpc_tools.protoc", "-I", HERE, "--python_out", GEN, os.path.join(HERE, "message.proto")], check=True)
sys.path.insert(0, GEN)
import message_pb2 as pb  # noqa: E402
import numpy as np  # noqa: E402
import psutil  # noqa: E402
from PIL import Image  # noqa: E402

WIN, MAC = sys.platform == "win32", sys.platform == "darwin"; LINUX = not WIN and not MAC
OUT = os.path.abspath(sys.argv[1]); os.makedirs(OUT, exist_ok=True)
APPS = {"before": os.path.abspath(sys.argv[2]), "after": os.path.abspath(sys.argv[3]), "first": os.path.abspath(sys.argv[3]).replace("after", "first")}
RUN = os.path.join(os.path.dirname(OUT), "run")
PW = os.environ.get("RD_PW") or secrets.token_hex(8)
PORT = 21118
T0 = time.time()
IVF = open(os.path.join(HERE, "k.ivf"), "rb").read(); KEY = IVF[44:44 + struct.unpack("<I", IVF[32:36])[0]]


def log(*a):
    print("%7.1f" % (time.time() - T0), *a, flush=True)


def run(cmd, timeout=60):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return r.stdout + r.stderr
    except Exception as e:  # noqa: BLE001
        return repr(e)


# ------------------------------------------------------------------ the protocol host

def enc(data):
    n = len(data)
    for size, tag in ((0x3F, 0), (0x3FFF, 1), (0x3FFFFF, 2)):
        if n <= size:
            return ((n << 2) | tag).to_bytes(tag + 1, "little") + data
    return ((n << 2) | 3).to_bytes(4, "little") + data


HOSTS = []


class Host:
    def __init__(self, end="rst", after=None, sessions=None):
        """Ends the first `sessions` sessions (None: all) `after` seconds after their login."""
        self.end, self.after, self.sessions = end, after, sessions
        self.ev, self.logins, self.open, self.now, self.keys = [], 0, 0, threading.Event(), 0
        self.pf, self.displays = "ok", 1
        self.srv = None; HOSTS.append(self); self.listen(True)

    def note(self, what):
        self.ev.append((time.time(), what))

    def listen(self, on):
        if on and not self.srv:
            s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1) if not WIN else None
            s.bind(("0.0.0.0", PORT)); s.listen(8); self.srv = s
            threading.Thread(target=self.accept, args=(s,), daemon=True).start()
        elif not on and self.srv:
            s, self.srv = self.srv, None
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            s.close()

    def accept(self, s):
        while True:
            try:
                c, _ = s.accept()
            except OSError:
                return
            threading.Thread(target=self.serve, args=(c,), daemon=True).start()

    def serve(self, s):
        self.open += 1; self.note("connect"); buf = b""; login = None; pic = 0; pts = 0; n = 0
        send = lambda m: s.sendall(enc(m.SerializeToString()))
        try:
            m = pb.Message(); m.hash.salt = "abcdef"; m.hash.challenge = "ghijkl"; send(m)
            while True:
                if login and (self.now.is_set() or (self.after is not None and (self.sessions is None or n <= self.sessions) and time.time() - login >= self.after)):
                    self.now.clear()
                    if self.end == "rst":
                        s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("hh" if WIN else "ii", 1, 0))
                    else:  # leave nothing unread, or the close becomes a reset
                        s.shutdown(socket.SHUT_WR); s.settimeout(1)
                        try:
                            while s.recv(65536):
                                pass
                        except OSError:
                            pass
                    s.close(); self.note("ended by the host (%s)" % self.end); return
                if login and time.time() - pic > 1:
                    pic = time.time(); m = pb.Message(); f = m.video_frame.vp8s.frames.add(); f.data = KEY; f.key = True; f.pts = pts; pts += 1000; m.video_frame.display = (pts // 1000) % self.displays; send(m)
                if not select.select([s], [], [], 0.05)[0]:
                    continue
                d = s.recv(1 << 16)
                if not d:
                    self.note("closed by the client"); return
                buf += d
                while buf:
                    h = (buf[0] & 3) + 1
                    if len(buf) < h:
                        break
                    k = int.from_bytes(buf[:h], "little") >> 2
                    if len(buf) < h + k:
                        break
                    m = pb.Message(); m.ParseFromString(buf[h:h + k]); buf = buf[h + k:]; u = m.WhichOneof("union")
                    if u == "login_request":
                        r = pb.Message(); p = r.login_response.peer_info
                        p.username, p.hostname, p.platform, p.version = "win", "win", "Windows", "1.5.5"
                        if m.login_request.WhichOneof("union") == "port_forward":
                            self.logins += 1; self.note("forwarding login %d" % self.logins)
                            if self.pf == "reset":
                                s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("hh" if WIN else "ii", 1, 0)); s.close(); self.note("reset by the host"); return
                            send(r); t = socket.create_connection((m.login_request.port_forward.host, m.login_request.port_forward.port)); t.sendall(buf) if buf else None
                            while True:
                                for a in select.select([s, t], [], [])[0]:
                                    d = a.recv(1 << 16)
                                    if not d:
                                        t.close(); self.note("forwarding ended"); return
                                    (t if a is s else s).sendall(d)
                        x = p.displays.add(); x.width, x.height, x.name, x.online = 1024, 768, "\\\\.\\DISPLAY1", True
                        if self.displays > 1:
                            x = p.displays.add(); x.x, x.width, x.height, x.name, x.online = 1024, 1024, 768, "\\\\.\\DISPLAY2", True
                        send(r); login = time.time(); self.logins += 1; n = self.logins; self.note("login %d" % n)
                    elif u == "key_event":
                        self.keys += 1
        except OSError as e:
            self.note("closed by the client (%s)" % (e.errno,))
        finally:
            self.open -= 1
            try:
                s.close()
            except OSError:
                pass

    def since(self, t):
        return ", ".join("%+.1f %s" % (a - t, w) for a, w in self.ev if a >= t - 0.05)


# ------------------------------------------------------------------ the app

def config_dir():
    if WIN:
        return os.path.join(os.environ["APPDATA"], "RustDesk", "config")
    return os.path.expanduser("~/Library/Preferences/com.carriez.RustDesk") if MAC else os.path.join(RUN, "home", ".config", "rustdesk")


def log_dir():
    if WIN:
        return os.path.join(os.environ["APPDATA"], "RustDesk", "log")
    return os.path.expanduser("~/Library/Logs/RustDesk") if MAC else os.path.join(RUN, "home", ".local", "share", "logs", "RustDesk")


APP = os.path.join(RUN, "RustDesk.app") if MAC else os.path.join(RUN, "rustdesk.exe") if WIN else None
ENV = dict(os.environ); [ENV.pop(k, None) for k in ("GH_TOKEN", "RD_PW", "XDG_CONFIG_HOME")]
current = None; BUS = None


def exe():
    return os.path.join(APP, "Contents", "MacOS", "RustDesk") if MAC else APP if WIN else os.path.join(APPS[current], "usr", "share", "rustdesk", "rustdesk")


def procs():
    for _ in range(5):  # a process that ends while it is read can raise anything on macOS
        try:
            return [p for p in psutil.process_iter(["pid", "name", "cmdline"]) if (p.info["name"] or "").lower().startswith("rustdesk")]
        except Exception:  # noqa: BLE001
            time.sleep(0.1)
    return []


def kill_all():
    for _ in range(3):
        for p in procs():
            try:
                p.kill()
            except psutil.Error:
                pass
        time.sleep(1)
    if LINUX:
        run(["pkill", "-9", "-f", "dbus-run-session"])


def popen(args):
    o = open(os.path.join(RUN, "app.out"), "ab")
    if LINUX:
        e = dict(ENV, DISPLAY=":1", HOME=os.path.join(RUN, "home"), XDG_RUNTIME_DIR=os.path.join(RUN, "home"), LIBGL_ALWAYS_SOFTWARE="1")
        if BUS:
            e["DBUS_SESSION_BUS_ADDRESS"] = BUS
            return subprocess.Popen([exe()] + args, env=e, stdout=o, stderr=o, stdin=subprocess.DEVNULL, start_new_session=True)
        return subprocess.Popen(["dbus-run-session", "--", exe()] + args, env=e, stdout=o, stderr=o, stdin=subprocess.DEVNULL, start_new_session=True)
    return subprocess.Popen([exe()] + args, env=ENV, stdout=o, stderr=o, stdin=subprocess.DEVNULL)


def prepare(variant, direct):
    global current
    kill_all(); current = variant; shutil.rmtree(RUN, ignore_errors=True); os.makedirs(RUN)
    if MAC:
        run(["ditto", os.path.join(APPS[variant], "RustDesk.app"), APP], 200)
    elif WIN:
        shutil.copytree(APPS[variant], RUN, dirs_exist_ok=True)
    c = config_dir(); shutil.rmtree(c, ignore_errors=True); os.makedirs(c); shutil.rmtree(log_dir(), ignore_errors=True)
    w = lambda n, t: open(os.path.join(c, n), "w", newline="\n").write(t)
    w("RustDesk.toml", f"password = '{PW}'\n")
    w("RustDesk2.toml", "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\nallow-auto-update = 'N'\n"
      f"direct-server = '{'Y' if direct else 'N'}'\n")
    w("RustDesk_local.toml", "[options]\nenable-check-update = 'N'\n")


def connect():
    if not LINUX:  # a first window, as a user has it
        popen([]); time.sleep(12)
    popen(["--connect", "127.0.0.1", "--password", PW])


def conns(server=None):
    """Connections of the client side to the host's port."""
    n = set()
    for p in procs():
        if p.pid == server:
            continue
        try:
            for c in p.net_connections("tcp"):
                if c.raddr and c.raddr.port == PORT and c.status == psutil.CONN_ESTABLISHED:
                    n.add(c.laddr.port)
        except Exception:  # noqa: BLE001
            pass
    return n


def shot(name):
    path = os.path.join(OUT, name + ".png")
    if WIN:
        ps = ("Add-Type -AssemblyName System.Windows.Forms,System.Drawing;$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;"
              "$i=New-Object System.Drawing.Bitmap $b.Width,$b.Height;$g=[System.Drawing.Graphics]::FromImage($i);"
              f"$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);$i.Save('{path}')")
        try:
            from PIL import ImageGrab
            ImageGrab.grab().save(path)
        except Exception:  # noqa: BLE001
            run(["powershell", "-NoProfile", "-Command", ps])
    elif MAC:
        run(["screencapture", "-x", path])
    else:
        run(["env", "DISPLAY=:1", "import", "-window", "root", path])
    return path


def blue(path):
    """Centre of the filled blue button of a dialog (Retry or OK) in picture pixels, with its size."""
    try:
        a = np.asarray(Image.open(path).convert("RGB")).astype(int)
    except Exception:  # noqa: BLE001
        return None
    m = (a[..., 0] < 75) & (abs(a[..., 1] - 113) < 32) & (a[..., 2] > 215); m = m.copy(); best = None; h, w = m.shape
    ys, xs = np.nonzero(m[::4, ::4]); seen = np.zeros_like(m[::4, ::4]); small = m[::4, ::4]
    for y, x in zip(ys, xs):
        if seen[y, x]:
            continue
        st = [(y, x)]; seen[y, x] = True; pts = []
        while st:
            b = st.pop(); pts.append(b)
            for dy, dx in ((0, 1), (1, 0), (0, -1), (-1, 0)):
                q = (b[0] + dy, b[1] + dx)
                if 0 <= q[0] < small.shape[0] and 0 <= q[1] < small.shape[1] and small[q] and not seen[q]:
                    seen[q] = True; st.append(q)
        y0, y1, x0, x1 = min(p[0] for p in pts) * 4, max(p[0] for p in pts) * 4, min(p[1] for p in pts) * 4, max(p[1] for p in pts) * 4
        bw, bh = x1 - x0 + 4, y1 - y0 + 4
        if 44 <= bw <= 260 and 20 <= bh <= 90 and 1.4 < bw / bh < 5 and len(pts) * 16 > 0.45 * bw * bh:
            if not best or abs((x0 + x1) / 2 - w / 2) < abs(best[0] - w / 2):
                best = (int(x0 + x1) // 2, int(y0 + y1) // 2, int(bw), int(bh))
    return best


def click(x, y, shot_width=None):
    if LINUX:
        run(["env", "DISPLAY=:1", "xdotool", "mousemove", str(x), str(y), "click", "1"]); return
    import ctypes
    if WIN:
        u = ctypes.windll.user32; u.SetCursorPos(x, y); time.sleep(0.1); u.mouse_event(2, 0, 0, 0, 0); time.sleep(0.05); u.mouse_event(4, 0, 0, 0, 0); return
    q = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")

    class P(ctypes.Structure):
        _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]

    class R(ctypes.Structure):
        _fields_ = [("o", P), ("s", P)]
    q.CGMainDisplayID.restype = ctypes.c_uint32; q.CGDisplayBounds.restype = R; q.CGDisplayBounds.argtypes = [ctypes.c_uint32]
    scale = shot_width / q.CGDisplayBounds(q.CGMainDisplayID()).s.x if shot_width else 1
    q.CGEventCreateMouseEvent.restype = ctypes.c_void_p; q.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint32, P, ctypes.c_uint32]
    q.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]; q.CFRelease.argtypes = [ctypes.c_void_p]
    for kind in (5, 1, 2):
        e = q.CGEventCreateMouseEvent(None, kind, P(x / scale, y / scale), 0); q.CGEventPost(0, e); q.CFRelease(e); time.sleep(0.06)


def clog(n=12, since=None):
    """The client's own log lines on the connection."""
    L = []
    for d, _, fs in os.walk(log_dir()):
        for f in fs:
            if f.endswith(".log") and "server" not in d.replace(log_dir(), ""):
                for l in open(os.path.join(d, f), errors="replace"):
                    if any(k in l for k in ("client.rs:5092", "client.rs:5", "io_loop.rs:326")) and "online" not in l and "NAT" not in l:
                        L.append(l.strip()[11:260])
    for l in sorted(L)[-n:]:
        log("   log:", l)


def wait(f, t):
    e = time.time() + t
    while time.time() < e:
        if f():
            return True
        time.sleep(0.1)
    return False


# ------------------------------------------------------------------ the scenarios

def real(v, i):
    """--server is killed during a session and starts again 2 s later."""
    prepare(v, True); srv = popen(["--server"]); ok = wait(lambda: socket.socket().connect_ex(("127.0.0.1", PORT)) == 0, 60); time.sleep(3)
    connect(); up = wait(lambda: conns(srv.pid), 40); time.sleep(10); first = conns(srv.pid); shot(f"{v}-real{i}-0")
    sp = [p for p in procs() if "--server" in (p.info["cmdline"] or [])]; down = len([p.kill() for p in sp]); t = time.time()
    time.sleep(2); shot(f"{v}-real{i}-1dialog"); srv = popen(["--server"]); lived = None; back = None
    while time.time() - t < 60:
        c = conns(srv.pid) - first; now = time.time()
        if not c:
            lived = None
        elif lived is None:
            lived = now
        if lived and now - lived > 6:
            back = lived - t; break
        time.sleep(0.2)
    time.sleep(2); shot(f"{v}-real{i}-2end")
    log(f"RESULT {v} real host #{i}: session up={up} ({len(first)} connection), {down} server killed; {'BACK after %.1f s' % back if back else 'NOT back within 60 s'}; connections at the end: {len(conns(srv.pid))}"); clog(8)


def dialog(v, tag, t=12):
    """Waits for the blue button of the reset dialog."""
    e = time.time() + t
    while time.time() < e:
        p = shot(f"{v}-{tag}"); b = blue(p)
        if b:
            return b, Image.open(p).size[0]
        time.sleep(0.1)
    return None, None


OFF = {"Retry": 0, "Connect": -130, "Close": -266}


def buttons(v, i, which=("Retry", "Connect", "Close")):
    """One reset; then a click on a button of the dialog while the timer is running."""
    for b in which:
        prepare(v, False); h = Host("rst", 8, 1); connect(); ok = wait(lambda: h.logins, 60); wait(lambda: any("ended" in w for _, w in h.ev), 15); t = time.time()
        at, w = dialog(v, f"{b}{i}-dialog"); s = (at[3] / 32) if at else 1; s = 2 if s > 1.5 else 1
        if at:
            click(at[0] + OFF[b] * s, at[1], w); tc = time.time()
        time.sleep(14); shot(f"{v}-{b}{i}-end")
        log(f"RESULT {v} button {b} #{i}: dialog={bool(at)} {at}, clicked {tc - t if at else 0:.1f} s after the reset; then: {h.since(t)}; open connections at the end: {h.open}"); h.listen(False)


def timer(v, i):
    """One reset and nobody clicks."""
    prepare(v, False); h = Host("rst", 8, 1); connect(); wait(lambda: h.logins, 60); wait(lambda: any("ended" in w for _, w in h.ev), 15); t = time.time(); time.sleep(1.5); shot(f"{v}-timer{i}-1dialog"); time.sleep(13)
    shot(f"{v}-timer{i}-2end"); log(f"RESULT {v} one reset, no click #{i}: {h.since(t)}; open connections at the end: {h.open}"); clog(4); h.listen(False)


def away(v, i, end="rst"):
    """The host resets the session and does not come back."""
    prepare(v, False); h = Host(end, None); connect(); wait(lambda: h.logins, 60); time.sleep(8); h.listen(False); h.now.set(); t = time.time(); s = []; last = None
    while time.time() - t < 75:
        p = shot(f"{v}-away-{end}{i}-now"); b = blue(p); k = bool(b), round((b or (0, 0))[0], -1), (b or (0, 0, 0))[2]
        if k != last:
            s.append("%.0f s %s" % (time.time() - t, "button" if b else "no button")); last = k; shutil.copy(p, os.path.join(OUT, f"{v}-away-{end}{i}-{int(time.time() - t):02d}.png"))
        time.sleep(0.5)
    shot(f"{v}-away-{end}{i}-end"); log(f"RESULT {v} host away after {end} #{i}: {'; '.join(s)}"); clog(20)
    h.listen(True); time.sleep(20); log(f"   the host is back after 75 s: {h.since(t + 70) or 'no connection'}"); h.listen(False)


def loop(v, i, end="rst"):
    """The host accepts every login and ends the session 2 s later, for 90 s."""
    prepare(v, False); h = Host(end, 2); connect(); wait(lambda: h.logins, 60); t = time.time(); time.sleep(60); n = len([1 for a, w in h.ev if w.startswith("login") and a < t + 60]); shot(f"{v}-loop-{end}{i}")
    L = [a for a, w in h.ev if w.startswith("login")]
    log(f"RESULT {v} host that ends every session after 2 s ({end}) #{i}: {n} logins in 60 s, gaps {['%.1f' % (b - a) for a, b in zip(L, L[1:])][:12]}, most at once: {h.open}"); clog(4); h.listen(False)


def smoke(v, i):
    prepare(v, False); h = Host("rst", 6, 1); connect(); ok = wait(lambda: h.logins, 60); time.sleep(4); shot(f"{v}-smoke-0"); time.sleep(4); p = shot(f"{v}-smoke-1"); log("smoke", v, ok, blue(p), h.since(T0)); clog(6); h.listen(False)


if WIN:
    import ctypes
    ctypes.windll.user32.SetProcessDPIAware()
if __name__ == "__main__":
    for spec in sys.argv[4:]:
        name, _, n = spec.partition(":"); args = name.split("-")
        for i in range(1, int(n or 1) + 1):
            for v in os.environ.get("VARIANTS", "before after").split():
                try:
                    globals()[args[0]](v, i, *args[1:])
                except Exception as e:  # noqa: BLE001
                    log(f"ERROR {v} {spec} #{i}: {e!r}")
                for h in HOSTS:
                    h.listen(False)
    kill_all()
