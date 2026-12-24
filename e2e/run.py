# Drives victim-<variant> (real rdev grab) and records what each variant captures around a tap timeout.
import json, os, signal, subprocess, sys, threading, time

OUT = sys.argv[1]
VARIANTS = sys.argv[2].split(",")
os.makedirs(OUT, exist_ok=True)
SHIFT, CMD = 0x20002, 0x100008
rows = []


class Ev:
    def __init__(self):
        self.p = subprocess.Popen(["./ev"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)

    def __call__(self, s):
        self.p.stdin.write(s + "\n")
        return self.p.stdout.readline().strip()


class Victim:
    def __init__(self, variant, name):
        self.lines, self.name = [], f"{variant}-{name}"
        self.p = subprocess.Popen([f"./victim-{variant}"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        threading.Thread(target=self._read, daemon=True).start()
        time.sleep(1.5)

    def _read(self):
        with open(f"{OUT}/{self.name}.log", "w") as f:
            for l in self.p.stdout:
                self.lines.append(l.rstrip("\n"))
                f.write(l)
                f.flush()

    def cmd(self, s):
        self.p.stdin.write(s + "\n")

    def count(self, what, since=0):
        return sum(1 for l in self.lines[since:] if l.split(" ", 1)[-1].startswith(what))

    def tap(self):
        return ev(f"taps {self.p.pid}").count("enabled=1"), ev(f"taps {self.p.pid}").count("pid=")

    def alive(self, n=10):
        m = len(self.lines)
        for i in range(n):
            ev(f"key {[0, 11, 8, 2, 14][i % 5]}")
            time.sleep(0.03)
        time.sleep(0.6)
        return f"{self.count('DOWN', m)}/{n} down, {self.count('UP', m)}/{n} up"

    def timeouts(self):
        return sum("disabled by timeout" in l for l in self.lines)

    def user_disables(self):
        return sum("disabled by user" in l for l in self.lines)

    def close(self):
        if self.p.poll() is None:
            self.p.kill()
        self.p.wait()


def row(variant, scenario, **kw):
    rows.append(dict(variant=variant, scenario=scenario, **kw))
    print(f"[{variant}] {scenario}: " + "; ".join(f"{k}={v}" for k, v in kw.items()), flush=True)


ev = Ev()
ev("move 500 400")
for v in VARIANTS:
    x = Victim(v, "control")
    row(v, "control, no stall", keys=x.alive(), tap=x.tap(), timeouts=x.timeouts())
    x.close()

    for ms in (300, 700, 1000, 1300, 2000):
        x = Victim(v, f"main{ms}")
        x.cmd(f"stall {ms}"); time.sleep(0.1); ev("key 0"); time.sleep(ms / 1000 + 1)
        row(v, f"main thread busy {ms} ms, 1 key typed", timeouts=x.timeouts(), tap=x.tap(), after=x.alive())
        x.close()

    x = Victim(v, "main3000")
    x.cmd("stall 3000"); time.sleep(0.1)
    for _ in range(4): ev("key 0"); time.sleep(0.3)
    time.sleep(3)
    a = x.alive(); t = x.tap(); m = len(x.lines); ev("move 520 420"); time.sleep(0.3); mv = x.count("MOVE", m)
    time.sleep(30)
    row(v, "main thread busy 3 s, 4 keys typed", timeouts=x.timeouts(), user=x.user_disables(), tap=t, after=a, move_seen=mv, after_30s=x.alive(), tap_30s=x.tap())
    x.close()

    x = Victim(v, "nokey")
    x.cmd("stall 3000"); time.sleep(0.1)
    for i in range(20): ev(f"move {500 + i} 400"); time.sleep(0.05)
    time.sleep(3)
    row(v, "main thread busy 3 s, only mouse moves", timeouts=x.timeouts(), tap=x.tap(), after=x.alive())
    x.close()

    x = Victim(v, "sigstop")
    os.kill(x.p.pid, signal.SIGSTOP); time.sleep(0.1); ev("key 0"); time.sleep(3); t0 = x.tap(); os.kill(x.p.pid, signal.SIGCONT); time.sleep(1)
    row(v, "process stopped 3 s, 1 key typed", tap_while_stopped=t0, timeouts=x.timeouts(), tap=x.tap(), after=x.alive())
    x.close()

    x = Victim(v, "sigstopmouse")
    os.kill(x.p.pid, signal.SIGSTOP); time.sleep(0.1); ev("move 510 410"); time.sleep(3); t0 = x.tap(); os.kill(x.p.pid, signal.SIGCONT); time.sleep(1)
    row(v, "process stopped 3 s, 1 mouse move", tap_while_stopped=t0, timeouts=x.timeouts(), tap=x.tap(), after=x.alive())
    x.close()

    x = Victim(v, "repeat"); good = 0
    for i in range(20):
        x.cmd("stall 1600"); time.sleep(0.05); ev("key 0"); time.sleep(2.1)
        good += x.alive(3).startswith("3/3 down, 3/3 up")
    row(v, "20 stalls in a row", recovered=f"{good}/20", timeouts=x.timeouts(), tap=x.tap())
    x.close()

    x = Victim(v, "shift")
    ev(f"md 56 {SHIFT}"); time.sleep(0.2)
    x.cmd("stall 3000"); time.sleep(0.1); ev(f"key 0 {SHIFT}"); time.sleep(2); ev("mu 56 0"); time.sleep(2)
    m = len(x.lines); ev(f"md 56 {SHIFT}"); time.sleep(0.1); ev(f"key 0 {SHIFT}"); time.sleep(0.1); ev("mu 56 0"); time.sleep(0.3); ev("key 11"); time.sleep(0.5)
    row(v, "Shift released during the stall", timeouts=x.timeouts(), next_shift_a_b=" ".join(l.split(" ", 1)[1] for l in x.lines[m:]))
    x.close()

    x = Victim(v, "cmd")
    ev(f"md 55 {CMD}"); time.sleep(0.2)
    x.cmd("stall 3000"); time.sleep(0.1); ev("key 0"); time.sleep(2); ev("mu 55 0"); time.sleep(2)
    m = len(x.lines); ev(f"md 56 {SHIFT}"); time.sleep(0.1); ev(f"key 0 {SHIFT}"); time.sleep(0.1); ev("mu 56 0"); time.sleep(0.3)
    ev(f"md 56 {SHIFT}"); time.sleep(0.1); ev(f"key 0 {SHIFT}"); time.sleep(0.1); ev("mu 56 0"); time.sleep(0.5)
    row(v, "Cmd released during the stall", timeouts=x.timeouts(), next_shift_a_twice=" ".join(l.split(" ", 1)[1] for l in x.lines[m:]))
    x.close()

    x = Victim(v, "regrab"); seen = []
    for _ in range(3):
        x.cmd("exit"); time.sleep(0.8); left = x.tap()
        x.cmd("grab"); time.sleep(0.8); seen.append(f"taps after exit={left} after regrab={x.tap()} {x.alive(3)}")
    x.cmd("stall 2000"); time.sleep(0.1); ev("key 0"); time.sleep(3)
    row(v, "exit_grab and grab again x3, then a stall", rounds=" | ".join(seen), timeouts=x.timeouts(), after=x.alive(), alive=x.p.poll() is None)
    x.close()

json.dump(rows, open(f"{OUT}/rows.json", "w"), indent=1)
