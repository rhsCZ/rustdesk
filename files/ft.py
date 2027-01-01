"""ft.py <out> <before> <after> <versions> <how>...: file transfer with the guest. how = reset (--server killed) | gone (service stopped)"""
exec(open("files/base.py").read())
PEER = os.environ.get("G", "10.77.0.2")
vm = lambda c: run(["ssh", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "LogLevel=ERROR", "-i", "vmkey", "root@" + PEER, c], 60)
def ft(v, how):
    tag = f"{v}-ft-{how}"; start(v, PEER); popen(["--file-transfer", PEER, "--password", PW]); up = wait(conns, 40); time.sleep(8); shot(tag + "-0"); first = conns()
    log(f"##### {v} {how}: connections {len(first)}")
    if how == "reset": print(vm("S=$(pgrep -f 'rustdesk --server' | tr '\\n' ' '); kill -STOP $S; ss -HK state established sport = :21118 | wc -l; kill -KILL $S"))
    else: vm("systemctl stop rustdesk; sleep 1; pkill -f 'rustdesk --server'")
    t = time.time(); last = None; back = None
    for s in (1.5, 4, 7, 9, 12, 20, 30, 45):
        while time.time() < t + s:
            if back is None and conns() - first: back = time.time() - t
            time.sleep(.2)
        o = text(shot(f"{tag}-at{s}")); i = o.find("onnection error"); m = o[i - 1:i + 200] if i >= 0 else "Connecting" if "onnecting" in o else "no dialog"
        if m[:60] != last: log(f"   +{s} s: {m}"); last = m[:60]
    log(f"RESULT {v} file transfer, {how}: {'new connection after %.1f s' % back if back else 'no new connection in 45 s'}; connections now {len(conns())}; screen: {m[:120]}"); clog(10)
    vm("systemctl start rustdesk"); time.sleep(15)
for how in sys.argv[5:]:
    for v in sys.argv[4].split(","):
        try: ft(v, how)
        except Exception as e: log(f"ERROR {v} {how}: {e!r}")
kill_all()
