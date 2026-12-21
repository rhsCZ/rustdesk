import http.server
import json
import os
import platform
import re
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

assert os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted"
assert os.environ.get("GITHUB_ACTIONS") == "true"

V4, V6 = '127.0.0.1', '::1'
events = []
seen_nonces = set()
policy = {}
heartbeats = []
cases = []
server = None

class Audit(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        payload = self.rfile.read(int(self.headers['Content-Length']))
        out = b''
        if self.path.startswith('/api/audit/'):
            row = json.loads(payload)
            info = json.loads(row.get('info') or '{}') if 'typ' in row else {}
            nonce = row.get('nonce')
            events.append((self.path.rsplit('/', 1)[-1], row.get('action', row.get('typ')),
                           row.get('ip', info.get('ip')), row.get('conn_id'),
                           bool(nonce and nonce not in seen_nonces)))
            seen_nonces.add(nonce)
        elif self.path == '/api/sysinfo':
            out = b'SYSINFO_UPDATED'
        elif self.path == '/api/heartbeat':
            msg = json.loads(payload)
            reply = policy.copy()
            heartbeats.append((msg.get('modified_at'), reply.get('modified_at')))
            out = json.dumps(reply).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

def wait_for(predicate, label, timeout=10):
    deadline = time.monotonic() + timeout
    while not predicate():
        assert server.poll() is None, 'Host exited: '+str(server.returncode)
        if time.monotonic() > deadline:
            raise AssertionError('Timeout waiting for ' + label)
        time.sleep(.05)

def free_port():
    with socket.socket() as s:
        s.bind((V4, 0))
        return s.getsockname()[1]

def readn(sock, n):
    buf = b''
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        assert chunk, "unexpected EOF"
        buf += chunk
    return buf

def check(tag, source, expected, early=False):
    prev = len(events)
    with socket.create_connection((source, port), 6) as s:
        assert s.getsockname()[0] == source
        if not early:
            first = readn(s, 1)
            size = int.from_bytes(first + readn(s, first[0] & 3), 'little') >> 2
            assert 0 < size < 2048
            packet = readn(s, size)
            if expected == 'pass':
                assert packet[0] == (9 << 3 | 2) and packet[1] == len(packet) - 2
                assert b'\x12\x06' in packet[2:], 'no 6-byte authentication challenge'
            else:
                error = b'Your ip is blocked by the peer'
                assert packet == bytes([66, len(error)+2, 10, len(error)]) + error, 'missing IP refusal'
    count = 2 if expected == 'pass' else 1
    wait_for(lambda: len(events) >= prev + count, tag + ' audit events')
    time.sleep(.09)
    rows = events[prev:]
    assert all(r[4] and isinstance(r[3], int) for r in rows)
    if expected == 'pass':
        assert [r[:2] for r in rows] == [('conn','new'), ('conn','close')], tag
        assert rows[0][3] == rows[1][3]
    else:
        assert [r[:2] for r in rows] == [('alarm',expected)], tag
    assert rows[0][2] == source
    cases.append((tag, source, expected))
    print('PASS', tag, source, 'early close' if early else 'challenge' if expected == 'pass' else 'blocked', [r[1] for r in rows], flush=True)

def options():
    text = cfg.read_text(encoding='utf-8')
    def read(key):
        m = re.search(r"(?m)^"+re.escape(key)+r"""\s*=\s*["']([^"']*)["']""", text)
        return m[1] if m else ''
    return read('ip-blacklist'),read('whitelist')

def apply(black, white, heartbeat=False):
    global policy
    previous = len(heartbeats)
    policy = {'modified_at': int(time.time()*1000), 'strategy': {'config_options': {'ip-blacklist':black,'whitelist':white}}}
    wait_for(lambda: len(heartbeats)>previous and heartbeats[-1][1]==policy['modified_at'], 'policy delivery', 42)
    wait_for(lambda: options() == (black,white), 'policy persisted', 8)
    time.sleep(.1)
    if heartbeat:
        policy = {}

def start():
    global server
    server = subprocess.Popen(command, env=env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, text=True)
    wait_for(lambda: bool(heartbeats), 'first heartbeat', 60)

def stop():
    if server.poll() is None:
        server.terminate()
        server.wait(timeout=15)

def main():
    global cfg, env, port, command, policy
    print('Platform',platform.system(),platform.release(),platform.machine(),flush=True)
    api = http.server.ThreadingHTTPServer((V4,0), Audit)
    threading.Thread(target=api.serve_forever, daemon=True).start()
    port = free_port()
    env = {k:v for k,v in os.environ.items() if k.lower() not in ('https_proxy','http_proxy','all_proxy')}
    env['NO_PROXY'] = '*'
    env['no_proxy'] = '*'
    if sys.platform == 'darwin':
        cfg = Path.home()/'Library/Preferences/com.carriez.RustDesk/RustDesk2.toml'
    elif os.name == 'nt':
        cfg = Path(os.environ["APPDATA"])/'RustDesk/config/RustDesk2.toml'
    else:
        cfg = Path(os.environ.get("XDG_CONFIG_HOME", Path.home()/'.config'))/'rustdesk/RustDesk2.toml'
    command = [sys.argv[1],'--server']
    cfg.parent.mkdir(parents=True,exist_ok=True)
    assert not cfg.exists(), "Requires an empty test profile"
    cfg.write_text(f"""[options]
custom-rendezvous-server = '127.0.0.1'
api-server = 'http://127.0.0.1:{api.server_port}'
direct-server = 'Y'
direct-access-port = '{port}'
enable-lan-discovery = 'N'
""", encoding='utf-8')
    try:
        start()
        assert options() == ('', '')
        check('empty',V4,'pass')
        check('empty',V6,'pass')
        matrix = [
            ('black-host',V4,'',11,'pass'),
            ('white-host','',V4,'pass',0),
            ('black-subnet','127.0.0.0/31','',11,'pass'),
            ('white-subnet','','127.0.0.0/31','pass',0),
            ('both-miss','127.0.0.2/31','127.0.0.2/31',0,0),
            ('native6-black','::1','', 'pass',11),
            ('native6-white','','::1',0,'pass'),
            ('native6-black-range','::/127','', 'pass',11),
            ('native6-white-range','','::/127',0,'pass'),
            ('v4-zero-black','0.0.0.0/0','',11,'pass'),
            ('v4-zero-white','','0.0.0.0/0','pass',0),
            ('v6-zero-black','::/0','', 'pass',11),
            ('v6-zero-white','','::/0',0,'pass'),
            ('mapped-black','::ffff:7f00:1','',11,'pass'),
            ('mapped-white','','::ffff:7f00:1','pass',0),
            ('mapped-range-black','::ffff:127.0.0.0/120','',11,'pass'),
            ('mapped-range-white','','::ffff:127.0.0.0/120','pass',0),
            ('overlap', '127.0.0.1,::1', '127.0.0.0/8,::1',11,11),
            ('mixed','192.0.2.1, ::1 ,',' 127.0.0.1 , ::1 ','pass',11),
            ('white-sentinel','','0.0.0.0','pass','pass'),
            ('black-literal','0.0.0.0','', 'pass','pass'),
            ('empty-markers',',',',','pass','pass'),
            ('clear','','','pass','pass'),
        ]
        for name,black,white,a,b in matrix:
            apply(black,white)
            check(name,V4,a)
            check(name,V6,b)
            if name=='overlap':
                for n in range(3):
                    check('repeat-'+str(n),V4,11)
                    check('tcp-close-'+str(n),V4,11,True)
            if name=='white-host':
                check('white-tcp-close',V6,0,True)
        for name,black,white,a,b in [
            ('policy-black',V4,'',11,'pass'),
            ('policy-white','',V6,0,'pass'),
            ('policy-both',V6,V6,0,11),
            ('withdraw','','','pass','pass')
        ]:
            apply(black,white,True)
            check(name,V4,a)
            check(name,V6,b)
        time.sleep(1.4)
        new = sum(r[1]=='new' for r in events)
        close = sum(r[1]=='close' for r in events)
        black = sum(r[1]==11 for r in events)
        white = sum(r[1]==0 for r in events)
        assert new == close == sum(c[2]=='pass' for c in cases)
        assert black == sum(c[2]==11 for c in cases)
        assert white == sum(c[2]==0 for c in cases)
        assert len(events)==new+close+black+white==len(seen_nonces)
        print(f'PASS total={len(cases)} challenges={new} close={close} black={black} white={white} unique_posts={len(events)}',flush=True)
    finally:
        if server is not None:
            stop()
        api.shutdown()
        api.server_close()

if __name__ == '__main__':
    main()
