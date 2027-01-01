"""md.py <out> <before> <after> look|run <versions> <n>: two displays of the host, one window each"""
exec(open("files/base.py").read())
def begin(v):
    start(v, "127.0.0.1", "displays_as_individual_windows = 'Y'\nview_style = 'adaptive'\n", "allow-open-in-tabs = 'N'\n")
    h = Host("rst", None, 1); h.displays = 2; popen(["--connect", "127.0.0.1", "--password", PW]); wait(lambda: h.logins, 60); time.sleep(6); return h
if sys.argv[4] == "look":
    h = begin(sys.argv[5]); shot("md-0"); print(windows())
    w = [w for w in windows() if "127.0.0.1" in w[1]][0]; cx = w[2] + w[4] // 2; log("centre", cx, w)
    click(cx + 27, w[3] + 42); time.sleep(1.5); shot("md-1bar")
    for i, dx in enumerate((-90, -54, -18, 18)):
        click(cx + dx, w[3] + 60); time.sleep(1.2); shot("md-2icon%d" % i); print(windows()); key("Escape"); time.sleep(.6)
    h.listen(False); kill_all()
