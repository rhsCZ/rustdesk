"""Direct-IP terminal client. RD_PW is the password, RD_LOGS the server's log directory."""
import hashlib, os, re, secrets, socket, struct, sys, time
import zstandard
import message_pb2 as pb

PORT = int(os.environ.get('RD_PORT', '21118'))


def enc(data):
    n = len(data)
    for size, tag in ((0x3F, 0), (0x3FFF, 1), (0x3FFFFF, 2)):
        if n <= size:
            return ((n << 2) | tag).to_bytes(tag + 1, 'little') + data
    return ((n << 2) | 3).to_bytes(4, 'little') + data


class Term:
    def __init__(self, service='', persistent=False, rate=None, rcvbuf=None, peer='e2eprobe'):
        self.sock = socket.socket()
        if rcvbuf:
            self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, rcvbuf)
        self.sock.settimeout(10)
        self.sock.connect(('127.0.0.1', PORT))
        self.rate, self.buf, self.pos = rate, bytearray(), 0
        self.out, self.opened, self.closed, self.end, self.last_data = {}, {}, {}, None, 0
        self.times = {}
        self.log_in(service, persistent, peer)

    def fill(self, deadline):
        left = deadline - time.time()
        if left <= 0:
            raise TimeoutError
        self.sock.settimeout(left)
        size = 1 << 20
        if self.rate:
            size = max(1024, int(self.rate / 50)); time.sleep(0.02)
        chunk = self.sock.recv(size)
        if not chunk:
            raise EOFError(self.end or 'closed')
        if self.pos > 1 << 20:
            del self.buf[:self.pos]; self.pos = 0
        self.buf += chunk

    def recv(self, timeout):
        deadline = time.time() + timeout
        have = lambda: len(self.buf) - self.pos
        while have() < 1: self.fill(deadline)
        head = (self.buf[self.pos] & 3) + 1
        while have() < head: self.fill(deadline)
        n = int.from_bytes(self.buf[self.pos:self.pos + head], 'little') >> 2
        while have() < head + n: self.fill(deadline)
        msg = pb.Message(); msg.ParseFromString(bytes(self.buf[self.pos + head:self.pos + head + n]))
        self.pos += head + n
        kind = msg.WhichOneof('union')
        if kind == 'test_delay' and not msg.test_delay.from_client:
            self.send(msg)
        elif kind == 'misc' and msg.misc.WhichOneof('union') == 'close_reason':
            self.end = 'told: ' + msg.misc.close_reason
        elif kind == 'terminal_response':
            r = msg.terminal_response; k = r.WhichOneof('union')
            if k == 'data':
                d = r.data.data
                if r.data.compressed:
                    d = zstandard.ZstdDecompressor().decompressobj().decompress(d)
                self.out.setdefault(r.data.terminal_id, bytearray()).extend(d); self.last_data = time.time()
            elif k == 'opened': self.opened[r.opened.terminal_id] = r.opened
            elif k == 'closed': self.closed[r.closed.terminal_id] = r.closed.exit_code; self.times[r.closed.terminal_id] = time.time()
            elif k == 'error': self.end = 'terminal error: ' + r.error.message
        return kind

    def send(self, msg):
        self.sock.sendall(enc(msg.SerializeToString()))

    def log_in(self, service, persistent, peer):
        while True:
            deadline = time.time() + 20
            head = None
            kind = None
            # keep the hash message
            while len(self.buf) - self.pos < 1: self.fill(deadline)
            head = (self.buf[self.pos] & 3) + 1
            n = int.from_bytes(self.buf[self.pos:self.pos + head], 'little') >> 2
            while len(self.buf) - self.pos < head + n: self.fill(deadline)
            msg = pb.Message(); msg.ParseFromString(bytes(self.buf[self.pos + head:self.pos + head + n])); self.pos += head + n
            if msg.WhichOneof('union') == 'hash': break
        first = hashlib.sha256(os.environ['RD_PW'].encode() + msg.hash.salt.encode()).digest()
        lr = pb.LoginRequest(username='127.0.0.1', password=hashlib.sha256(first + msg.hash.challenge.encode()).digest(),
                             my_id=peer, my_name=peer, session_id=secrets.randbits(63) + 1, version='1.5.5', my_platform='Linux')
        lr.terminal.service_id = service
        lr.option.terminal_persistent = pb.OptionMessage.Yes if persistent else pb.OptionMessage.No
        self.send(pb.Message(login_request=lr))
        end = time.time() + 40
        while time.time() < end:
            deadline = time.time() + 40
            while len(self.buf) - self.pos < 1: self.fill(deadline)
            head = (self.buf[self.pos] & 3) + 1
            while len(self.buf) - self.pos < head: self.fill(deadline)
            n = int.from_bytes(self.buf[self.pos:self.pos + head], 'little') >> 2
            while len(self.buf) - self.pos < head + n: self.fill(deadline)
            msg = pb.Message(); msg.ParseFromString(bytes(self.buf[self.pos + head:self.pos + head + n])); self.pos += head + n
            k = msg.WhichOneof('union')
            if k == 'test_delay' and not msg.test_delay.from_client: self.send(msg)
            if k == 'login_response':
                if msg.login_response.WhichOneof('union') == 'error':
                    raise RuntimeError('login: ' + msg.login_response.error)
                return
        raise TimeoutError('login')

    def action(self, **kw):
        self.send(pb.Message(terminal_action=pb.TerminalAction(**kw)))

    def open(self, tid=1, rows=24, cols=120, wait=20):
        self.opened.pop(tid, None)
        self.action(open=pb.OpenTerminal(terminal_id=tid, rows=rows, cols=cols))
        self.until(lambda: tid in self.opened or self.end, wait)
        if tid not in self.opened or not self.opened[tid].success:
            raise RuntimeError(f'open {tid}: {self.end or self.opened.get(tid)}')
        return self.opened[tid]

    def type(self, text, tid=1):
        self.action(data=pb.TerminalData(terminal_id=tid, data=text if isinstance(text, bytes) else text.encode()))

    def text(self, tid=1):
        return bytes(self.out.get(tid, b'')).decode('utf-8', 'replace')

    def until(self, cond, timeout):
        """True once cond() holds; False on timeout; raises EOFError when the peer closes."""
        end = time.time() + timeout
        while not cond():
            left = end - time.time()
            if left <= 0: return False
            try: self.recv(min(left, 0.5))
            except (TimeoutError, socket.timeout): pass
        return True

    def hold(self, seconds):
        self.until(lambda: False, seconds)

    def leave(self):
        """The user closes the window."""
        try: self.send(pb.Message(misc=pb.Misc(close_reason='')))
        except OSError: pass
        self.sock.close()

    def kill(self):
        """The client process is killed: the kernel closes or resets the connection."""
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii', 1, 0)); self.sock.close()

    def vanish(self):
        """The network is cut: nothing is sent or read any more, the peer is not told."""
        GONE.append(self.sock)


GONE = []


def lines(text, n):
    """How many of the numbered lines 0..n-1 are missing."""
    seen = set(int(m) for m in re.findall(r'<(\d{8})>', text))
    return sum(1 for i in range(n) if i not in seen)
