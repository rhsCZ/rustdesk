#!/usr/bin/env python3
# post.py RUN T1 SIDE STEP SCREEN POST -> what a user would have seen around T1, from the probe/sink logs (real time)
# and the RustDesk logs of both sides (the stepped side's stamps are in its own, shifted clock).
import calendar, re, sys, time
run, t1, side, step, screen, post = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5], float(sys.argv[6])
off = 0.0 if step in ('noft', '0') else float(step)
psh = float(sys.argv[7]) if len(sys.argv) > 7 else 0.0   # the probe and the sink started after a real step

def events(name, pat, shifted):
    out = []
    try:
        for l in open('%s/%s' % (run, name), errors='replace'):
            m = re.match(r'\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.?(\d*)', l)
            if not m or not re.search(pat, l): continue
            t = calendar.timegm(time.strptime(m.group(1), '%Y-%m-%d %H:%M:%S')) + float('0.' + (m.group(2) or '0'))
            dt = t - t1
            if shifted and not (-0.5 <= dt <= post + 8): dt = t - off - t1
            msg = re.sub(r'^\[[^\]]*\] \w+ \[[^\]]*\] ', '', l.strip())
            out.append((dt, msg[:90]))
    except OSError:
        pass
    return sorted(out)

def fmt(ev): return '; '.join('%+.1f %s' % e for e in ev) or '-'
H = events('host-after.log', r'Connection (opened|closed)|peer connection state|session closing|SystemTime|handle_inbound|onnection state', side in ('host', 'both'))
C = events('ctl-after.log', r'econnect|Peer stopped answering|Connection closed|peer connection state|Exit io_loop|Received first video frame|used to establish|SystemTime|handle_inbound|onnection state|Reset by|imeout', side in ('ctl', 'both'))
closed = [e for e in H if 'Connection closed' in e[1]]
opened = [e for e in H if 'Connection opened' in e[1]]
S = []; k = []; K = []; M = []
try:
    for l in open(run + '/probe.log'):
        f = l.split()
        if len(f) >= 3 and f[0] == 'S': S.append(float(f[1]) - psh)
        elif len(f) >= 3 and f[0] == 'k': k.append((float(f[1]) - psh, f[2]))
        elif len(f) >= 3 and f[0] == 'M': M.append(float(f[1]) - psh)
        elif f and f[0] == 'E': print('probe: no counter band found')
    for l in open(run + '/anim.log'):
        f = l.split()
        if len(f) >= 3 and f[0] == 'K': K.append((float(f[1]) - psh, int(f[2])))
except OSError as e:
    print('no probe/sink log: %s' % e)
CODE = dict(zip('asdfghjkl', range(38, 47)))
lat = []
for t, c in k:
    hit = [kt for kt, kc in K if kc == CODE.get(c) and t <= kt < t + 3]
    lat.append((t, (hit[0] - t) * 1000 if hit else None))
def med(v): return ('%d' % sorted(v)[len(v) // 2]) if v else '-'
def fps(lo, hi): return sum(1 for s in S if lo <= s < hi) / (hi - lo)
print('host_closed=%d [%s] host_opened_after=%d [%s]' % (len(closed), '; '.join('%+.1f %s' % (d, m.split('Connection closed: ')[-1]) for d, m in closed) or '-', len(opened), ' '.join('%+.1f' % d for d, m in opened) or '-'))
if S and screen == 'busy':
    start = max(min(S), t1 - 8)
    pre = fps(start, t1) if t1 - start > 2 else float('nan')
    wins = ' '.join('%.1f' % fps(t1 + i, t1 + i + 5) for i in range(0, 30, 5))
    seq = [s for s in S if s >= t1 - 1] ; gap = 0.0; at = 0.0
    edge = seq + [t1 + post]
    for a, b in zip(edge, edge[1:]):
        if b - a > gap: gap, at = b - a, a - t1
    if not seq: gap, at = post, 0.0
    kp = [v for t, v in lat if t < t1 and v is not None]; ka = [v for t, v in lat if t >= t1 and v is not None]
    lost = sum(1 for t, v in lat if t1 <= t < t1 + post - 3 and v is None)
    print('fps before=%.1f after(5s windows to +30)=[%s] longest_gap=%.1fs at %+.1f  key_ms before=%s after=%s unanswered_after=%d' % (pre, wins, gap, at, med(kp), med(ka), lost))
elif S:
    a, b = (M[0], M[-1]) if len(M) >= 2 else (min(S), max(S))
    kk = [v for t, v in lat if v is not None]
    print('late probe (+%.0f..+%.0f s): fps=%.1f key_ms=%s unanswered=%d' % (a - t1, b - t1, fps(a, b) if b > a else 0, med(kk), sum(1 for t, v in lat if v is None)))
else:
    print('NO FRAMES seen by the probe')
print('host: ' + fmt(H)); print('ctl: ' + fmt(C))
