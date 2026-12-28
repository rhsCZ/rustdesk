"""The connection manager and the sessions that start while it closes. Windows, installed service."""
import base64, collections, ctypes, ctypes.wintypes as wt, hashlib, hmac, json, os, struct, sys, time
import message_pb2 as pb
from rd import Conn, managers

u = ctypes.windll.user32
u.SetProcessDPIAware()
OUT = os.environ.get('OUT', '.')


def window():
    """The manager's window: handle, shown?, rectangle."""
    pids, best = managers(), []
    @ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    def each(h, _):
        pid = wt.DWORD(); u.GetWindowThreadProcessId(h, ctypes.byref(pid))
        name = ctypes.create_unicode_buffer(99); u.GetClassNameW(h, name, 99)
        if pid.value in pids and 'FLUTTER_RUNNER' in name.value:
            r = wt.RECT(); u.GetWindowRect(h, ctypes.byref(r)); alpha = wt.BYTE(255); flags = wt.DWORD()
            if u.GetLayeredWindowAttributes(h, None, ctypes.byref(alpha), ctypes.byref(flags)) == 0: alpha.value = 255
            best.append((h, bool(u.IsWindowVisible(h)) and not u.IsIconic(h) and alpha.value == 255, (r.left, r.top, r.right, r.bottom)))
        return True
    u.EnumWindows(each, 0)
    return best[0] if best else None


def shown(): w = window(); return bool(w and w[1])


def shot(name):
    try:
        from PIL import ImageGrab
        w = window(); ImageGrab.grab(bbox=w[2] if w else None).save(os.path.join(OUT, name + '.png'))
    except Exception as e: print('   no screenshot:', repr(e))


def click(x, y):
    h, _, r = window(); u.SetForegroundWindow(h); u.SetCursorPos(r[0] + x, r[1] + y); time.sleep(0.2)
    u.mouse_event(2, 0, 0, 0, 0); time.sleep(0.05); u.mouse_event(4, 0, 0, 0, 0)


def wait(cond, limit):
    t = time.time()
    while time.time() - t < limit:
        if cond(): return round(time.time() - t, 2)
        time.sleep(0.02)
    return None


def first(kind='desktop'):
    if wait(lambda: not managers(), 30) is None: print('   a connection manager is still running', flush=True)
    a = Conn(); a.log_in(kind, 'viewer-a'); wait(managers, 15); a.hold(4)
    return a


def gaps(rounds, values=(0, 0.02, 0.05, 0.1, 0.15, 0.2, 0.3, 0.5, 1.0)):
    total = lost = 0
    for gap in values:
        res = collections.Counter(); notes = set()
        for _ in range(rounds):
            try:
                a = first(); old = set(managers()); a.close(); t0 = time.time(); time.sleep(gap)
                b = Conn(); b.log_in('desktop', 'viewer-b'); at = b.login - t0
                end = b.hold(9); now = set(managers()); vis = shown(); total += 1
                if end: lost += 1; res['ENDED: ' + end[0]] += 1; notes.add(f'login at {at:.2f} s, ended {end[1]} s later')
                else: res['stays, ' + ('same' if now & old else 'new' if now else 'NO') + ' manager, window ' + ('shown' if vis else 'NOT SHOWN')] += 1
                b.close()
            except Exception as e: res[f'{type(e).__name__}: {e}'] += 1; time.sleep(3)
        print(f'gap {gap:.2f} s | {dict(res)} | {"; ".join(sorted(notes)[:4])}', flush=True)
    a = first(); a.close(); print(f'the manager is gone {wait(lambda: not managers(), 30)} s after the last session closed', flush=True)
    print(f'TOTAL sessions lost: {lost} of {total}', flush=True)


def ends(what, do, kind='desktop'):
    a = first(kind); u.ShowWindow(window()[0], 9); time.sleep(1.5); shot(what.replace(' ', '-')); print(f'{what}: window shown before: {shown()}', flush=True); t = time.time(); do(); end = a.hold(12)
    gone = wait(lambda: not managers(), 20)
    print(f'{what}: session {end[0] + " after " + str(round(time.time() - t, 2)) + " s" if end else "STAYS"}; manager gone {str(gone) + " s later" if gone is not None else "NOT within 20 s"}', flush=True); a.close(); time.sleep(3)


def user_closes():
    ends('window closed by the user', lambda: u.PostMessageW(window()[0], 0x10, 0, 0))
    ends('Disconnect clicked', lambda: click(150, 459))


def types_closed():
    """The user closes the manager's window: the session of each type ends and the manager goes away."""
    from stypes import Session, KINDS
    for k in KINDS:
        if wait(lambda: not managers(), 40) is None: print('   a connection manager is still running', flush=True)
        a = Session(k, 'viewer-a'); wait(managers, 15); a.hold(5); ok = a.works(); h = window()[0]; u.ShowWindow(h, 9); time.sleep(1); t = time.time()
        u.PostMessageW(h, 0x10, 0, 0); end = a.hold(12); took = round(time.time() - t, 2)
        gone = wait(lambda: not managers(), 20); a.close()
        b = Session('desktop', 'viewer-b'); e = b.hold(4); print(f'window closed, {k}: worked before: {ok}, session {"ended: " + end[0] + f" after {took} s" if end else "STAYS"}, manager gone {gone} s later; next session: {e or b.works()}', flush=True); b.close(); time.sleep(3)


def copy(text):
    """The user at the host copies some text."""
    data = text.encode('utf-16-le') + b'\0\0'; k = ctypes.windll.kernel32
    k.GlobalAlloc.restype = k.GlobalLock.restype = ctypes.c_void_p; k.GlobalLock.argtypes = k.GlobalUnlock.argtypes = [ctypes.c_void_p]; u.SetClipboardData.argtypes = [wt.UINT, ctypes.c_void_p]
    h = k.GlobalAlloc(2, len(data)); ctypes.memmove(k.GlobalLock(h), data, len(data)); k.GlobalUnlock(h)
    while not u.OpenClipboard(None): time.sleep(0.02)
    u.EmptyClipboard(); u.SetClipboardData(13, h); u.CloseClipboard()


def copied(c, seconds=10):
    """Copies a new text on the host. True when the client gets it."""
    import zstandard
    text = 'copy-' + os.urandom(6).hex(); copy(text); until = time.time() + seconds
    while time.time() < until:
        try: m = c.recv(min(0.5, max(0.05, until - time.time())))
        except TimeoutError: continue
        k = m.WhichOneof('union')
        for x in ([m.clipboard] if k == 'clipboard' else m.multi_clipboards.clipboards if k == 'multi_clipboards' else []):
            d = zstandard.ZstdDecompressor().decompressobj().decompress(x.content) if x.compress else x.content
            if text.encode() in d: return True
    return False


def clip(rounds, gaps=(0, 0.02, 0.05, 0.1, 0.2, 0.3, 0.5, 1.0), use=True, seconds=32):
    """The user at the host copies something during the first session. Then the client reconnects."""
    total = bad = 0
    for gap in gaps:
        res = collections.Counter(); notes = set()
        for _ in range(rounds):
            try:
                a = first(); got = copied(a) if use else None; old = set(managers()); a.close(); time.sleep(gap)
                b = Conn(); b.log_in('desktop', 'viewer-b'); end = b.hold(4); early = set(managers()); end = end or (None if early else b.hold(seconds - 4)); now = set(managers()); total += 1
                r = ('LOST: ' + end[0]) if end else ('stays, ' + ('same' if now & old else 'new' if now else 'NO') + ' manager')
                if end: notes.add(f'ended {end[1]} s after the login, manager there after 4 s: {bool(early)}')
                bad += bool(end) or not now
                res[f'{r}; copy in the first session arrived: {got}' + ('' if end else f', in the second: {copied(b)}')] += 1; b.close()
            except Exception as e: res[f'{type(e).__name__}: {e}'] += 1; time.sleep(3)
        print(f'copied={use} gap {gap:.2f} s | {dict(res)} | {"; ".join(sorted(notes)[:4])}', flush=True)
    print(f'TOTAL copied={use}: {bad} of {total} sessions lost or without a manager', flush=True)


def refuse():
    """Needs approve-mode = click."""
    if wait(lambda: not managers(), 30) is None: print('   a connection manager is still running')
    a = Conn(); os.environ['RD_PW_SAVE'] = os.environ['RD_PW']
    try: a.log_in('desktop', 'viewer-a')
    except RuntimeError as e: print('   login answer:', e)
    wait(shown, 15); a.login = time.time(); time.sleep(3); shot('refuse'); t = time.time(); click(220, 459)
    hidden = wait(lambda: not shown(), 20); gone = wait(lambda: not managers(), 20); end = a.hold(3)
    print(f'Dismiss clicked: window away after {hidden} s, manager gone {gone} s later, session {end}', flush=True); a.close(); time.sleep(3)


SECRET = b'throwaway-secret-123'


def secret():
    import winreg, nacl.secret
    key = winreg.QueryValueEx(winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r'SOFTWARE\Microsoft\Cryptography', 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY), 'MachineGuid')[0].encode()
    box = nacl.secret.SecretBox((key + bytes(32))[:32]); nonce = os.urandom(24)
    data = b'00' + base64.b64encode(b'\x01' + nonce + box.encrypt(SECRET, nonce).ciphertext)
    print(json.dumps({'name': 'x', 'secret': list(data), 'digits': 6, 'created_at': 1}, separators=(',', ':')))


def code(t=None):
    d = hmac.new(SECRET, struct.pack('>Q', int(t or time.time()) // 30), hashlib.sha1).digest(); o = d[-1] & 15
    return '%06d' % ((struct.unpack('>I', d[o:o + 4])[0] & 0x7fffffff) % 1000000)


def two_factor(seconds=20):
    """A session waits that long for the 2FA code: no session is in the manager's list yet."""
    if wait(lambda: not managers(), 30) is None: print('   a connection manager is still running')
    a = Conn()
    try: a.log_in('desktop', 'viewer-a'); print('   no 2FA asked'); return
    except RuntimeError as e: ask = str(e)
    a.login = time.time(); end = a.hold(seconds)
    if end: print(f'2FA ({ask}): the session is ended while the user types the code: {end[0]} after {end[1]} s', flush=True); a.close(); return
    a.send(pb.Message(auth_2fa=pb.Auth2FA(code=code()))); a.frames = 0; end = a.hold(8)
    print(f'2FA ({ask}): code sent after {seconds} s: {"ended: " + str(end) if end else "session runs, frames " + str(a.frames)}, manager {"shown" if shown() else "NOT SHOWN"}', flush=True); a.close(); time.sleep(3)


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
    for call in sys.argv[1:]:
        try: eval(call)
        except Exception as e: print(call, '->', repr(e), flush=True)
