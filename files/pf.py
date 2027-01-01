"""pf.py <out> <before> <after> <version> <how>...: port forwarding by IP. how = refused | reset (protocol host), real (guest, service stopped)"""
exec(open("files/base.py").read())
LP = 18000
def echo():
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 18080)); s.listen(8)
    def one(c):
        try:
            while True:
                d = c.recv(4096)
                if not d: break
                c.sendall(b"echo " + d)
        except OSError: pass
        c.close()
    while True: threading.Thread(target=one, args=(s.accept()[0],), daemon=True).start()
threading.Thread(target=echo, daemon=True).start()
def listeners(): return len([l for l in run(["ss", "-Hltn", "sport = :%d" % LP]).splitlines() if str(LP) in l])
def loops(): t = rawlog(); return "%d started, %d ended" % (t.count("listening on port"), t.count("port forward (:%d) exit" % LP))
def fwd(data=b"hello", hold=None):
    """One connection through the local port."""
    try: c = socket.create_connection(("127.0.0.1", LP), timeout=3)
    except OSError as e: return "local port: " + type(e).__name__
    try:
        c.settimeout(8)
        if data: c.sendall(data)
        d = c.recv(200); return "works (%s)" % d.decode(errors="replace").strip()[:30] if d else "closed without data"
    except OSError as e: return type(e).__name__
    finally:
        c.close()
def close_tab(tag):
    for w, n, X, Y, B, H in windows():
        log("   window:", n.replace(PW, ""), X, Y, B, H)
    L = [w for w in windows() if PEER in w[1]]
    if not L: log("   no window of the session"); return
    w, n, X, Y, B, H = L[0]; x("windowactivate", w); time.sleep(.5); shot(tag + "-6before-close"); click(X + B - CX, Y + CY); time.sleep(4); shot(tag + "-7closed")
def pf(v, how):
    global PEER
    real = how == "real"; PEER = os.environ.get("G", "10.77.0.2") if real else "127.0.0.1"; tag = f"{v}-{how}"; data = None if real else b"hello"
    log(f"##### {v} {how}")
    vm = lambda c: run(["ssh", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-i", "vmkey", "root@" + PEER, c], 60)
    start(v, PEER, "port_forwards = [[%d, '127.0.0.1', %d]]\n" % (LP, 22 if real else 18080))
    h = None if real else Host("rst"); popen(["--port-forward", PEER, "--password", PW]); ok = wait(listeners, 40); time.sleep(4); t0 = time.time()
    shot(tag + "-0"); log(f"   1st forwarded connection: {fwd(data)}; 2nd: {fwd(data)}; listening sockets {listeners()}, loops {loops()}")
    time.sleep(2)
    if real: log("   service stopped:", vm("systemctl stop rustdesk; sleep 1; pkill -f 'rustdesk --server'; sleep 1; ss -Hltn sport = :21118 | wc -l").strip()); time.sleep(3); shot(tag + "-1gone")
    elif how == "refused": h.listen(False)
    else: h.pf = "reset"
    t = time.time(); log(f"   forwarded connection while the host is away: {fwd(data)}"); last = None
    for s in (1.5, 4, 7, 12, 20, 45):
        time.sleep(max(0, t + s - time.time())); p = shot(f"{tag}-2at{s}"); o = text(p); i = o.find("onnection error"); m = o[i - 1:i + 190] if i >= 0 else "Connecting" if "onnecting" in o else "no dialog"
        n = f"listening sockets {listeners()}, loops {loops()}, screen: {m}"
        if n != last: log(f"   +{s} s: {n}"); last = n
    if real: vm("systemctl start rustdesk"); time.sleep(20)
    elif how == "refused": h.listen(True)
    else: h.pf = "ok"
    log("   the host is back, 6 forwarded connections:", "; ".join(fwd(data) for _ in range(6))); shot(tag + "-3back")
    log(f"RESULT {v} {how}: listening sockets {listeners()}, loops {loops()}"); close_tab(tag)
    log(f"RESULT {v} {how}, tab closed: listening sockets {listeners()}, loops {loops()}, a new connection to the local port: {fwd(data)}; client processes {len(procs())}")
    if h: log("   host:", h.since(t0)); h.listen(False)
    for l in rawlog().splitlines():
        if re.search(r"listening on port|port forward \(|client.rs:5092", l) and "online" not in l: log("   log:", l[11:200])
import re
CX, CY = int(os.environ.get("CX", "16")), int(os.environ.get("CY", "14"))
for how in sys.argv[5:]:
    for v in sys.argv[4].split(","):
        try: pf(v, how)
        except Exception as e: log(f"ERROR {v} {how}: {e!r}")
        for h in HOSTS: h.listen(False)
kill_all()
