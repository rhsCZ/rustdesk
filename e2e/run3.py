# Third round on the PR's new head: tap teardown, stale modifier flags, and how long the whole
# system's input is held up by a hung app, a slow callback and a revoked Accessibility permission.
import os, subprocess, sys, time
sys.argv = [sys.argv[0], sys.argv[1], ""]
src = open("e2e/run.py").read().split("\nev = Ev()\n")[0].replace('sys.argv[2].split(",")', "[]")
exec(compile(src, "run.py", "exec"))
ev = Ev(); ev("move 500 400")
sh = lambda c: subprocess.run(c, shell=True, capture_output=True, text=True).stdout.strip()
VS = ("base", "pr29", "flags")

for v in VS:
    x = Victim(v, "r3-control"); row(v, "control", keys=x.alive()); x.close()
    x = Victim(v, "r3-regrab"); seen = []
    for _ in range(3):
        x.cmd("exit"); time.sleep(1); left = x.tap(); x.cmd("grab"); time.sleep(0.8); seen.append(f"after exit={left} regrab={x.tap()} {x.alive(3)}")
    x.cmd("stall 2000"); time.sleep(0.1); ev("key 0"); time.sleep(3); ev("move 501 400")
    row(v, "exit_grab x3 then stall", rounds=" | ".join(seen), after=x.alive()); x.close()
    if v == "base": continue
    for held, code, fl in (("Cmd", 55, CMD), ("Shift", 56, SHIFT)):
        good = 0; last = ""
        x = Victim(v, f"r3-stale-{held}")
        for i in range(5):
            ev(f"md {code} {fl}"); time.sleep(0.2)
            x.cmd("stall 2500"); time.sleep(0.1); ev("key 7"); time.sleep(1.6); ev(f"mu {code} 0"); time.sleep(2)
            ev(f"move {500 + i} 402"); time.sleep(0.2)
            m = len(x.lines); ev(f"md 56 {SHIFT}"); time.sleep(0.1); ev(f"key 0 {SHIFT}"); time.sleep(0.1); ev("mu 56 0"); time.sleep(0.4)
            got = [l.split(" ", 1)[1] for l in x.lines[m:] if " MOVE" not in l]; last = ", ".join(got)
            good += got[:1] == ["DOWN 56 ShiftLeft"]
        row(v, f"{held} released during the stall, mouse moved, then Shift+A", first_shift_ok=f"{good}/5", last=last); x.close()


def latency(v, what, start, secs):
    x = Victim(v, "r3-" + what.replace(" ", "-")); p = subprocess.Popen(["./lat", str(secs)], stdout=subprocess.PIPE, text=True)
    time.sleep(3); start(x); o = p.communicate()[0].strip()
    row(v, "system input: " + what, timeouts=x.timeouts(), tap=x.tap(), result="\n    " + o.replace("\n", "\n    ")); x.close()


for v in ("base", "pr29"):
    latency(v, "no fault", lambda x: None, 12)
    latency(v, "main thread hung for good", lambda x: x.cmd("stall 60000"), 25)
    latency(v, "every callback takes 1.5 s", lambda x: x.cmd("cbslow 1500"), 30)

DB = "/Library/Application Support/com.apple.TCC/TCC.db"
for v in ("base", "pr29"):
    bid, app = f"test.victim17818.{v}", f"{os.getcwd()}/V-{v}.app"
    os.makedirs(f"{app}/Contents/MacOS", exist_ok=True)
    sh(f"cp victim-{v} '{app}/Contents/MacOS/victim'")
    open(f"{app}/Contents/Info.plist", "w").write(f"""<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>{bid}</string><key>CFBundleExecutable</key><string>victim</string>
<key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>""")
    sh(f"codesign -s - -f --identifier {bid} '{app}'")
    sql = (f"CREATE TEMP TABLE t AS SELECT * FROM access WHERE service='kTCCServiceAccessibility' AND client='com.apple.dt.Xcode-Helper'; "
           f"UPDATE t SET client='{bid}'; INSERT OR REPLACE INTO access SELECT * FROM t; SELECT service, client, auth_value FROM access WHERE client='{bid}';")
    print(v, "grant:", sh(f'sudo sqlite3 "{DB}" "{sql}"; sudo killall tccd'), flush=True); time.sleep(2)
    fifo, lg = f"{os.getcwd()}/in-{v}", f"{OUT}/{v}-r3-revoke.log"
    os.mkfifo(fifo); open(lg, "w").close()
    subprocess.Popen(f"exec 9<>'{fifo}'; open -n --stdin '{fifo}' --stdout '{lg}' --stderr '{lg}' '{app}'; sleep 90", shell=True)
    time.sleep(5); pid = sh(f"pgrep -f '{app}/Contents/MacOS/victim'").split("\n")[0]
    for i in range(3): ev("key 0"); time.sleep(0.1)
    time.sleep(0.5); before = ev(f"taps {pid}")
    print(v, "pid", pid, "before:", before, "captured keys:", open(lg).read().count("DOWN"), flush=True)
    p = subprocess.Popen(["./lat", "40"], stdout=subprocess.PIPE, text=True); time.sleep(8)
    print(v, "revoke:", sh(f"tccutil reset Accessibility {bid} 2>&1"), flush=True)
    o = p.communicate()[0].strip(); body = open(lg).read()
    row(v, "system input: Accessibility revoked at +8 s", timeouts=body.count("disabled by timeout"), user=body.count("disabled by user"),
        tap=ev(f"taps {pid}"), result="\n    " + o.replace("\n", "\n    "))
    sh(f"kill -9 {pid}"); time.sleep(2)
