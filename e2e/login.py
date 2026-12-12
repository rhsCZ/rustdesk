#!/usr/bin/env python3
"""Direct-IP RustDesk login probe with a hand-written protobuf codec (no dependencies).

usage: login.py HOST PORT MODE [PASSWORD_FILE]
MODE is "pw" (log in with the password read from PASSWORD_FILE) or "empty" (empty password,
the first request a controller without a saved password sends).
Prints one RESULT line: login=<ok|error:...|none> username=<PeerInfo.username> frames=<n> msgs=<kinds>.
"""
import hashlib, socket, struct, sys, time

host, port, mode = sys.argv[1], int(sys.argv[2]), sys.argv[3]
pw = open(sys.argv[4]).read().strip() if mode == "pw" else ""

MSG_KINDS = {3: "signed_id", 4: "public_key", 5: "test_delay", 6: "video_frame", 8: "login_response",
             9: "hash", 12: "cursor_data", 13: "cursor_position", 14: "cursor_id", 16: "clipboard",
             19: "misc", 21: "message_box", 25: "peer_info", 27: "auth_2fa", 28: "multi_clipboards"}


def varint(n):
    out = b""
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out += bytes([b | 0x80])
        else:
            return out + bytes([b])


def field_bytes(num, data):
    return varint((num << 3) | 2) + varint(len(data)) + data


def parse(buf):
    """Return {field_number: [values]}; length-delimited values stay bytes."""
    fields, i = {}, 0
    while i < len(buf):
        key, i = read_varint(buf, i)
        num, wt = key >> 3, key & 7
        if wt == 0:
            v, i = read_varint(buf, i)
        elif wt == 2:
            n, i = read_varint(buf, i)
            v, i = buf[i:i + n], i + n
        elif wt == 1:
            v, i = buf[i:i + 8], i + 8
        elif wt == 5:
            v, i = buf[i:i + 4], i + 4
        else:
            raise ValueError("wire type %d" % wt)
        fields.setdefault(num, []).append(v)
    return fields


def read_varint(buf, i):
    shift = n = 0
    while True:
        b = buf[i]
        i += 1
        n |= (b & 0x7F) << shift
        shift += 7
        if not b & 0x80:
            return n, i


def text(fields, num):
    return fields.get(num, [b""])[0].decode("utf-8", "replace")


def frame(b):
    n = len(b)
    if n <= 0x3F:
        h = struct.pack("<B", n << 2)
    elif n <= 0x3FFF:
        h = struct.pack("<H", (n << 2) | 1)
    elif n <= 0x3FFFFF:
        h = struct.pack("<I", (n << 2) | 2)[:3]
    else:
        h = struct.pack("<I", (n << 2) | 3)
    return h + b


class Conn:
    def __init__(self):
        self.s = socket.create_connection((host, port), timeout=15)
        self.buf = b""

    def _need(self, n):
        while len(self.buf) < n:
            d = self.s.recv(1 << 16)
            if not d:
                raise EOFError("closed by host")
            self.buf += d

    def recv(self):
        self._need(1)
        hl = (self.buf[0] & 3) + 1
        self._need(hl)
        n = int.from_bytes(self.buf[:hl], "little") >> 2
        self._need(hl + n)
        b, self.buf = self.buf[hl:hl + n], self.buf[hl + n:]
        f = parse(b)
        num = next(iter(f)) if f else 0
        return num, (f[num][0] if f else b"")

    def send(self, b):
        self.s.sendall(frame(b))


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


login, username, frames, kinds = "none", "", 0, []
try:
    c = Conn()
    num, body = c.recv()
    if num != 9:
        raise RuntimeError("first message is %s, not hash" % MSG_KINDS.get(num, num))
    h = parse(body)
    if mode == "pw":
        h1 = hashlib.sha256(pw.encode() + text(h, 1).encode()).digest()
        password = hashlib.sha256(h1 + text(h, 2).encode()).digest()
    else:
        password = b""
    lr = (field_bytes(1, host.encode()) + field_bytes(2, password) + field_bytes(4, b"e2e-probe")
          + field_bytes(5, b"e2e") + field_bytes(11, b"1.5.5") + field_bytes(13, b"Android"))
    c.send(field_bytes(7, lr))
    end = time.time() + (12 if mode == "pw" else 8)
    c.s.settimeout(2)
    while time.time() < end:
        try:
            num, body = c.recv()
        except socket.timeout:
            continue
        kind = MSG_KINDS.get(num, str(num))
        if kind == "video_frame":
            frames += 1
            continue
        if kind not in kinds:
            kinds.append(kind)
        if kind == "login_response":
            r = parse(body)
            if 1 in r:
                login = "error:" + text(r, 1)
                log("login error:", text(r, 1))
            elif 2 in r:
                pi = parse(r[2][0])
                login, username = "ok", text(pi, 1)
                log("login ok: username=%r platform=%r displays=%d" % (username, text(pi, 3), len(pi.get(4, []))))
        elif kind == "message_box":
            mb = parse(body)
            log("message_box:", text(mb, 1), "|", text(mb, 2), "|", text(mb, 3))
except Exception as e:  # noqa: BLE001
    log("probe ended:", type(e).__name__, e)
print("RESULT login=%s username=%s frames=%d msgs=%s" % (login.replace(" ", "_"), username or "-", frames,
                                                         ",".join(kinds) or "-"), flush=True)
