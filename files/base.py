# shared by pf.py, md.py: drv.py without its main part, one D-Bus session for all processes of the client
import sys
exec(open("files/drv.py").read().split('if __name__ == "__main__":')[0])
def key(*k): run(["env", "DISPLAY=:1", "xdotool", "key"] + list(k))
def x(*a): return run(["env", "DISPLAY=:1", "xdotool"] + [str(i) for i in a])
def start(v, peer, peertoml="", local=""):
    """A client with its main window, as a user has it."""
    global BUS
    run(["pkill", "-f", "dbus-daemon --session --nofork"]); prepare(v, False)
    c = config_dir(); os.makedirs(os.path.join(c, "peers")); open(os.path.join(c, "peers", peer + ".toml"), "w").write(peertoml)
    open(os.path.join(c, "RustDesk_local.toml"), "w").write("[options]\nenable-check-update = 'N'\n" + local)
    d = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address"], stdout=subprocess.PIPE, text=True, start_new_session=True); BUS = d.stdout.readline().strip()
    popen([]); time.sleep(12)
def windows():
    L = []
    for w in x("search", "--onlyvisible", "--name", ".").split():
        if w.isdigit():
            g = dict(l.split("=", 1) for l in x("getwindowgeometry", "--shell", w).splitlines() if "=" in l); n = x("getwindowname", w).strip()
            if g: L.append((w, n, int(g["X"]), int(g["Y"]), int(g["WIDTH"]), int(g["HEIGHT"])))
    return L
def text(p): return " ".join(run(["tesseract", p, "-", "--psm", "11"]).split())
def rawlog():
    T = ""
    for d, _, fs in os.walk(log_dir()):
        for f in fs:
            if f.endswith(".log"): T += open(os.path.join(d, f), errors="replace").read()
    return T
