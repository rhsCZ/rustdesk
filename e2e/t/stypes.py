"""Every type of session against a connection manager that is about to close. All platforms, installed service or --server."""
import collections, os, random, socket, sys, tempfile, threading, time
import message_pb2 as pb
from rd import Conn, managers
import term

WIN, MAC = sys.platform == 'win32', sys.platform == 'darwin'
CAMERA = os.environ.get('CAMERA') == '1'
KINDS = ('desktop', 'file', 'camera', 'forward', 'terminal')
DIR = r'C:\e2efiles' if WIN else '/tmp/e2efiles'
os.makedirs(DIR, exist_ok=True); open(os.path.join(DIR, 'known.txt'), 'w').write('known')
if not WIN: os.chmod(DIR, 0o777)


def echo_server():
    s = socket.socket(); s.bind(('127.0.0.1', 0)); s.listen(64)
    def serve(c):
        try:
            while d := c.recv(65536): c.sendall(d)
        except OSError: pass
    def loop():
        while True: threading.Thread(target=serve, args=(s.accept()[0],), daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    return s.getsockname()[1]


ECHO = echo_server()


def wait(cond, limit):
    t = time.time()
    while time.time() - t < limit:
        if cond(): return round(time.time() - t, 2)
        time.sleep(0.02)
    return None


class Session:
    def __init__(self, kind, who):
        self.kind, self.end = kind, None
        if kind == 'terminal': self.c = term.Term(peer=who); self.login = time.time(); return
        self.c = Conn(); self.c.log_in(kind, who, ECHO); self.login = self.c.login

    def lost(self, e):
        self.end = (self.c.end or 'closed without a reason', round(time.time() - self.login, 2)); return self.end

    def hold(self, seconds):
        """None, or how and when the host ended the session."""
        if self.end: return self.end
        if self.kind == 'terminal':
            try: self.c.hold(seconds)
            except (EOFError, OSError) as e: return self.lost(e)
        elif self.kind == 'forward':
            until = time.time() + seconds
            while time.time() < until:
                self.c.sock.settimeout(max(0.05, until - time.time()))
                try:
                    if not self.c.sock.recv(65536): return self.lost(None)
                except socket.timeout: pass
                except OSError as e: return self.lost(e)
        else:
            self.end = self.c.hold(seconds)
        return self.end

    def until(self, cond, seconds):
        t = time.time() + seconds
        while time.time() < t:
            try: m = self.c.recv(min(0.5, max(0.05, t - time.time())))
            except TimeoutError: continue
            if cond(m): return True
        return False

    def works(self):
        """True, or what does not work."""
        try: return getattr(self, 'check_' + self.kind)()
        except (EOFError, OSError) as e: return f'ended while in use: {self.lost(e)[0]}'

    def check_desktop(self):
        if MAC: return True  # a computer does not get its own picture there
        n = self.c.frames; return self.until(lambda m: self.c.frames > n or n > 0, 10) or 'no picture'

    def check_camera(self):
        if not CAMERA: return True
        n = self.c.frames; return self.until(lambda m: self.c.frames > n, 10) or 'no picture'

    def check_forward(self):
        data = os.urandom(20000); self.c.sock.sendall(data); got = b''; self.c.sock.settimeout(10)
        while len(got) < len(data):
            d = self.c.sock.recv(65536)
            if not d: raise EOFError
            got += d
        return got == data or 'wrong data'

    def check_terminal(self):
        if not self.c.opened: self.c.open(); self.c.until(lambda: ('PS ' in self.c.text()) if WIN else ('$' in self.c.text()), 30)
        self.c.type("echo wor''king\r"); return self.c.until(lambda: 'working' in self.c.text(), 15) or 'no answer'

    def check_file(self):
        """The host reads the directory through its connection manager."""
        self.c.send(pb.Message(file_action=pb.FileAction(read_dir=pb.ReadDir(path=DIR, include_hidden=True))))
        ok = lambda m: m.WhichOneof('union') == 'file_response' and m.file_response.WhichOneof('union') == 'dir' and any(e.name == 'known.txt' for e in m.file_response.dir.entries)
        return self.until(ok, 10) or 'directory is not listed'

    def upload(self, name, size=300000):
        data = os.urandom(size); now = int(time.time()); path = os.path.join(DIR, name)
        if os.path.exists(path): os.remove(path)
        f = pb.FileEntry(entry_type=pb.FileType.File, name='', size=size, modified_time=now)
        self.c.send(pb.Message(file_action=pb.FileAction(receive=pb.FileTransferReceiveRequest(id=5, path=path, files=[f], file_num=0, total_size=size))))
        self.c.send(pb.Message(file_response=pb.FileResponse(digest=pb.FileTransferDigest(id=5, file_num=0, last_modified=now, file_size=size, is_upload=True))))
        ok = lambda m: m.WhichOneof('union') == 'file_action' and m.file_action.WhichOneof('union') == 'send_confirm'
        if not self.until(ok, 10): return 'upload is not accepted'
        for i in range(0, size, 100000):
            self.c.send(pb.Message(file_response=pb.FileResponse(block=pb.FileTransferBlock(id=5, file_num=0, data=data[i:i + 100000], blk_id=i // 100000))))
        self.c.send(pb.Message(file_response=pb.FileResponse(done=pb.FileTransferDone(id=5, file_num=1))))
        return (wait(lambda: os.path.exists(path) and os.path.getsize(path) == size and open(path, 'rb').read() == data, 10) is not None) or 'uploaded file is wrong or missing'

    def close(self):
        if self.kind == 'terminal': self.c.leave()
        elif self.kind == 'forward': self.c.sock.close()
        else: self.c.close()


def first(kind):
    if wait(lambda: not managers(), 40) is None: print('   a connection manager is still running', flush=True)
    a = Session(kind, 'viewer-a')
    if wait(managers, 15) is None: print('   no connection manager for the first session', flush=True)
    a.hold(3); return a


def second(kind, old, seconds=5):
    """Opens the next session and says what became of it."""
    b = Session(kind, 'viewer-b'); end = b.hold(seconds); ok = None if end else b.works(); now = set(managers())
    if end or b.end: r = 'LOST: ' + b.end[0]
    else: r = ('runs' if ok is True else f'DOES NOT WORK ({ok})') + ', ' + ('same' if now & old else 'new' if now else 'NO') + ' manager'
    b.close(); return r


def pairs(rounds, gaps=(0, 0.02, 0.05), kinds=KINDS, combos=None):
    """One session ends, the next one of another or the same type starts <gap> seconds later."""
    combos = combos or [(a, b) for a in kinds for b in kinds if 'desktop' in (a, b) or a == b]
    total = bad = 0
    for a_kind, b_kind in combos:
        res = collections.Counter()
        for _ in range(rounds):
            for gap in gaps:
                try:
                    a = first(a_kind); old = set(managers()); a.close(); time.sleep(gap); r = second(b_kind, old)
                    total += 1; bad += not r.startswith('runs') or 'NO manager' in r
                except Exception as e: r = f'{type(e).__name__}: {e}'; bad += 1; total += 1; time.sleep(3)
                res[f'{r}'] += 1
        print(f'{a_kind} -> {b_kind} | {dict(res)}', flush=True)
    print(f'PAIRS: {bad} of {total} sessions lost, without a manager or not working', flush=True)


def chain(n, seed=1, kinds=KINDS):
    """Short sessions of all types one after another, 0 to 0.15 s between them."""
    rnd = random.Random(seed); res = collections.Counter(); t0 = time.time()
    for _ in range(n):
        k = rnd.choice(kinds)
        try:
            a = Session(k, 'viewer'); end = a.hold(rnd.uniform(0.8, 1.6)); res[f'{k}: ' + ('LOST, ' + end[0] if end else 'ok')] += 1; a.close()
        except Exception as e: res[f'{k}: {type(e).__name__}: {e}'] += 1
        time.sleep(rnd.uniform(0, 0.15))
    print(f'chain of {n} short sessions in {time.time() - t0:.0f} s | {dict(sorted(res.items()))}', flush=True)


def gone(kinds=KINDS):
    """The manager ends after the last session of each type."""
    for k in kinds:
        a = first(k); a.close(); print(f'{k}: manager gone {wait(lambda: not managers(), 30)} s after the session', flush=True)


def together(kinds=KINDS):
    """All types at once. They leave one after another, the others and the manager stay."""
    if wait(lambda: not managers(), 40) is None: print('   a connection manager is still running', flush=True)
    s = []
    for k in kinds: s.append(Session(k, 'viewer-' + k)); s[-1].hold(1.5)
    out = [f'{x.kind} {x.works()}' for x in s]; old = set(managers())
    while len(s) > 1:
        s.pop(0).close(); time.sleep(0.5); out.append('left: ' + ', '.join(f'{x.kind} {x.end or x.works()}' for x in s) + (' SAME manager' if set(managers()) == old else ' OTHER manager'))
    s.pop().close(); print('together | ' + ' | '.join(out) + f' | manager gone {wait(lambda: not managers(), 30)} s after the last', flush=True)


def upload():
    """After a transfer the manager keeps the entry of the session. The next session uses this manager."""
    a = first('file'); r = a.upload('up.bin'); old = set(managers()); a.close(); time.sleep(3); kept = bool(managers())
    b = {k: second(k, old, 3) for k in KINDS}
    print(f'upload: {r}, manager kept: {kept} | next sessions {b} | manager afterwards: {"there" if managers() else "gone"}', flush=True)


def audio(rounds, gaps=(0, 0.01, 0.02, 0.03, 0.05, 0.08), load=0):
    """Linux: does the new manager serve the audio socket, too? load = busy processes in the background."""
    import subprocess, glob
    busy = [subprocess.Popen([sys.executable, '-c', 'while True: pass']) for _ in range(load)]
    path = glob.glob('/tmp/RustDesk-*')[0] + '/ipc_pa'
    def served():
        """Pids of the managers that listen on the socket file that is there now."""
        out = subprocess.run(['ss', '-lxpH'], capture_output=True, text=True).stdout
        return [int(p) for l in out.splitlines() if l.split()[4] == path for p in __import__('re').findall(r'pid=(\d+)', l)]
    def reachable():
        s = socket.socket(socket.AF_UNIX)
        try: s.connect(path); return True
        except OSError: return False
        finally: s.close()
    res = collections.Counter(); over = []
    for _ in range(rounds):
        for gap in gaps:
            a = first('desktop'); old = set(managers()); a.close(); t = time.time(); time.sleep(gap)
            b = Session('desktop', 'viewer-b'); both = 0
            while time.time() - t < 6:
                m = set(managers())
                if m & old and m - old: both += 1
                b.hold(0.05)
            now = set(managers()); res[f'manager {"same" if now & old else "new" if now else "NO"}, audio socket {"answers" if now & set(served()) and reachable() else "MISSING"}'] += 1; over.append(both)
            b.close()
    for b in busy: b.kill()
    print(f'audio, {load} busy processes | {dict(res)} | old and new manager seen at the same time in {sum(1 for x in over if x)} of {len(over)}', flush=True)


if __name__ == '__main__':
    for call in sys.argv[1:]:
        try: eval(call)
        except Exception as e: print(call, '->', repr(e), flush=True)
