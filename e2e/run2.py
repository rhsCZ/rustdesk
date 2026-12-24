# Second round: what is still lost right after a timeout, with and without a mouse move first.
import importlib.util, os, signal, sys, time
sys.argv = [sys.argv[0], sys.argv[1], ""]
src = open("e2e/run.py").read().split("\nev = Ev()\n")[0].replace('sys.argv[2].split(",")', "[]")
exec(compile(src, "run.py", "exec"))
ev = Ev(); ev("move 500 400")


def stall(x, kind):
    if kind == "busy":
        x.cmd("stall 2500"); time.sleep(0.1); ev("key 7"); time.sleep(3.4)
    else:
        os.kill(x.p.pid, signal.SIGSTOP); time.sleep(0.1); ev("key 7"); time.sleep(2.5); os.kill(x.p.pid, signal.SIGCONT); time.sleep(1)


for v in ("pr29", "early"):
    for kind in ("busy", "stopped"):
        for mouse in (False, True):
            full, first_lost, other, up7 = 0, 0, 0, 0
            x = Victim(v, f"r2-{kind}-{mouse}")
            for i in range(10):
                m = len(x.lines); stall(x, kind); up7 += x.count("UP 7", m)
                if mouse: ev(f"move {500 + i} 401"); time.sleep(0.1)
                a = x.alive(5)
                if a.startswith("5/5 down"): full += 1
                elif a.startswith("4/5 down"): first_lost += 1
                else: other += 1
            row(v, f"{kind}, mouse moved before typing={mouse}", all_5_keys=f"{full}/10", first_key_lost=f"{first_lost}/10", other=other, keyup_of_stalled_key=f"{up7}/10", timeouts=x.timeouts())
            x.close()
