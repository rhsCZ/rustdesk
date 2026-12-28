"""drive.py <qmp.sock> <out-dir>: receives the guest's files, takes a screenshot now and then, ends when the guest is done."""
import http.server, json, os, re, socket, sys, threading, time
QMP, OUT = sys.argv[1:3]; os.makedirs(OUT, exist_ok=True); said = []; t0 = time.time()

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def ok(self): self.send_response(200); self.send_header('Content-Type', 'text/plain'); self.send_header('Content-Length', '0'); self.end_headers()
    def do_GET(self):
        m = re.fullmatch(r'/say/([\w-]{1,40})', self.path)
        if m: said.append(m[1]); print(f'{(time.time() - t0) / 60:.1f} min: {m[1]}', flush=True)
        self.ok()
    def do_PUT(self):
        data = self.rfile.read(int(self.headers.get('Content-Length', 0))); name = os.path.basename(self.path)
        if re.fullmatch(r'[\w.-]{1,60}', name): open(os.path.join(OUT, name), 'wb').write(data)
        self.ok()

threading.Thread(target=http.server.ThreadingHTTPServer(('127.0.0.1', 8000), H).serve_forever, daemon=True).start()
s = socket.socket(socket.AF_UNIX); s.connect(QMP); f = s.makefile('rw'); f.readline()
def q(cmd, **a): f.write(json.dumps({'execute': cmd, 'arguments': a}) + '\n'); f.flush(); return f.readline()
q('qmp_capabilities'); n = 0
while 'done' not in said and time.time() - t0 < (110 if said else 25) * 60:
    time.sleep(5); n += 1
    if n % 24 == 0: q('screendump', filename=os.path.abspath(os.path.join(OUT, f'screen-{n // 24:02d}.ppm')))
q('screendump', filename=os.path.abspath(os.path.join(OUT, 'screen-end.ppm'))); time.sleep(2); q('quit')
sys.exit(0 if 'done' in said else 1)
