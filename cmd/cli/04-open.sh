cat > files/m2.py <<'P'
exec(open("files/menu.py").read())
def begin(v, end):
    prepare(v, False); h = Host(end, None, 1); connect(); wait(lambda: h.logins, 60); time.sleep(5); click(670, 197); time.sleep(1.2); return h
def typer(n=60):
    return subprocess.Popen(["xdotool", "type", "--delay", "200", "abcdefghijklmnopqrstuvwxyz0123456789" * 2], env=dict(ENV, DISPLAY=":1"))
def watch(h, v, tag, t):
    for s in (1.5, 4.3, 6.3, 9):
        time.sleep(max(0, t + s - time.time())); shot("%s-%s-%03d" % (v, tag, s * 10))
    log("RESULT", v, tag, "connections:", h.since(t), "| keys that reached the host:", h.keys); h.listen(False)
for v in ("before", "after"):
    for end in ("rst", "fin"):
        h = begin(v, end); click(577, 215); time.sleep(1); click(616, 274); time.sleep(1.5); shot(f"{v}-osdlg-{end}-000"); k0 = h.keys; p = typer(); time.sleep(2); t = time.time(); h.now.set(); watch(h, v, f"osdlg-{end}", t); p.kill()
        h = begin(v, end); click(613, 215); time.sleep(1); t = time.time(); h.now.set(); watch(h, v, f"menu-{end}", t)
        h = begin(v, end); click(685, 215); time.sleep(1); click(716, 250); time.sleep(1.5); p = typer(); time.sleep(2); shot(f"{v}-chat-{end}-000"); t = time.time(); h.now.set(); watch(h, v, f"chat-{end}", t); p.kill()
    h = begin(v, "rst"); t = time.time(); h.now.set(); time.sleep(3.5); click(577, 215); watch(h, v, "late-menu", t)
kill_all()
P
python3 files/m2.py out $W/cl_before $W/cl_after
