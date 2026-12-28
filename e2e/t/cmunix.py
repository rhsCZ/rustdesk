"""One session ends, the next one starts <gap> seconds later (Linux, macOS)."""
import collections, os, subprocess, sys, time
from rd import Conn, managers

OUT = os.environ.get('OUT', '.')


def wait(cond, limit):
    t = time.time()
    while time.time() - t < limit:
        if cond(): return round(time.time() - t, 2)
        time.sleep(0.02)
    return None


def shot(name):
    f = os.path.join(OUT, name + '.png')
    subprocess.run(['screencapture', '-x', f] if sys.platform == 'darwin' else ['import', '-window', 'root', f], stderr=subprocess.DEVNULL)


def first():
    if wait(lambda: not managers(), 30) is None: print('   a connection manager is still running', flush=True)
    a = Conn(); a.log_in('desktop', 'viewer-a')
    if wait(managers, 15) is None: print('   no connection manager for the first session', flush=True)
    a.hold(4); return a


def gaps(rounds, values=(0, 0.02, 0.05, 0.1, 0.15, 0.2, 0.3, 0.5, 1.0)):
    total = lost = without = 0
    for gap in values:
        res = collections.Counter()
        for i in range(rounds):
            try:
                a = first(); old = set(managers()); a.close(); time.sleep(gap)
                b = Conn(); b.log_in('desktop', 'viewer-b'); end = b.hold(9); now = set(managers()); total += 1
                if end: lost += 1; res['ENDED: ' + end[0]] += 1
                elif not now: without += 1; res['stays WITHOUT a manager'] += 1
                else: res['stays, ' + ('same' if now & old else 'new') + ' manager'] += 1
                if i == 0: shot(f'gap-{gap}')
                b.close()
            except Exception as e: res[f'{type(e).__name__}: {e}'] += 1; time.sleep(3)
        print(f'gap {gap:.2f} s | {dict(res)}', flush=True)
    a = first(); a.close(); print(f'the manager is gone {wait(lambda: not managers(), 30)} s after the last session closed', flush=True)
    print(f'TOTAL: {total} sessions, lost {lost}, without a manager {without}', flush=True)


def chain(n, seed=1):
    """Short sessions one after another, 0 to 0.15 s between them, as in #17871."""
    import random
    rnd = random.Random(seed); res = collections.Counter(); t0 = time.time()
    for _ in range(n):
        try:
            a = Conn(); a.log_in('desktop', 'viewer'); end = a.hold(rnd.uniform(0.8, 1.6)); res['ENDED: ' + end[0] if end else 'ok'] += 1; a.close()
        except Exception as e: res[f'{type(e).__name__}: {e}'] += 1
        time.sleep(rnd.uniform(0, 0.15))
    print(f'chain of {n} short sessions in {time.time() - t0:.0f} s | {dict(res)}', flush=True)


if __name__ == '__main__':
    for call in sys.argv[1:]: eval(call)
