#!/usr/bin/env python3
# probe.py LOG SECS [EVENT_HZ=4]
#   Controller-side half of the interactivity probe. Finds the counter band of anim.py in the remote view on this
#   X display, then for SECS seconds logs "S t n" whenever the decoded counter changes, and sends a key press
#   ("k t") or a mouse click ("b t") alternately EVENT_HZ times a second through xdotool.
import subprocess, sys, time
from Xlib import X, display

# real time that a later step of the system clock does not move
_BASE = time.time() - time.monotonic()
def wall(): return _BASE + time.monotonic()

log = open(sys.argv[1], 'a', buffering=1)
secs = float(sys.argv[2])
ev_hz = float(sys.argv[3]) if len(sys.argv) > 3 else 4.0
d = display.Display()
root = d.screen().root
geo = root.get_geometry()
W, H = geo.width, geo.height

def grab(x, y, w, h):
    return root.get_image(x, y, w, h, X.ZPixmap, 0xffffffff).data  # BGRX

def is_red(p): return p[2] > 150 and p[1] < 100 and p[0] < 100
def is_blue(p): return p[0] > 150 and p[1] < 100 and p[2] < 100

def find_band():
    img = grab(0, 0, W, H)
    rows = []
    for y in range(0, H, 2):
        row = img[y * W * 4:(y + 1) * W * 4]
        px = [row[i:i + 3] for i in range(0, W * 4, 4)]
        r0 = r1 = b0 = None
        x = 0
        while x < W:
            if is_red(px[x]):
                e = x
                while e < W and is_red(px[e]): e += 1
                if e - x >= 10 and r0 is None: r0, r1 = x, e
                x = e
            elif r0 is not None and is_blue(px[x]):
                e = x
                while e < W and is_blue(px[e]): e += 1
                if e - x >= 10: b0 = x; break
                x = e
            else:
                x += 1
        # red cell, 16 cells, blue cell, all the same width, and only black or white between the two
        if r0 is not None and b0 is not None and b0 - r1 > 100 and abs((b0 - r0) / 17.0 - (r1 - r0)) <= 2:
            mid = px[r1 + 2:b0 - 2]
            if all(max(q) < 70 or min(q) > 185 for q in mid[::3]):
                rows.append((y, r0, b0))
    # the middle of the longest run of consecutive matching rows
    best = []; cur = []
    for r in rows:
        if cur and r[0] == cur[-1][0] + 2 and abs(r[1] - cur[-1][1]) <= 2: cur.append(r)
        else: cur = [r]
        if len(cur) > len(best): best = cur
    if len(best) < 6:
        return None
    return best[len(best) // 2]

def relocate():
    # the view may have moved up or down: look for the red and the blue cell in their two columns
    cr = grab(r0 + int(cw / 2), 0, 1, H); cb = grab(b0 + int(cw / 2), 0, 1, H)
    best = []; cur = []
    for yy in range(H):
        if is_red(cr[yy * 4:yy * 4 + 3]) and is_blue(cb[yy * 4:yy * 4 + 3]):
            cur.append(yy)
            if len(cur) > len(best): best = cur
        else: cur = []
    return best[len(best) // 2] if len(best) >= 12 else None

band = None
t_end = wall() + 30
while band is None and wall() < t_end:
    band = find_band()
    if band is None: time.sleep(0.5)
if band is None:
    log.write('E %.4f no band\n' % wall()); sys.exit(3)
y, r0, b0 = band
cw = (b0 - r0) / 17.0
log.write('G %.4f y=%d r0=%d b0=%d cell=%.2f\n' % (wall(), y, r0, b0, cw))
xs = [int(r0 + (1 + i + 0.5) * cw) - r0 for i in range(16)]
x1 = int(b0 - r0)

xdo = subprocess.Popen(['xdotool', '-'], stdin=subprocess.PIPE)
def xcmd(s):
    xdo.stdin.write((s + '\n').encode()); xdo.stdin.flush()
# pointer into the remote view, on the sink window below the band; the first click also gives it the keyboard
xcmd('mousemove %d %d' % (r0 + int(6 * cw), y + int(4 * cw)))
time.sleep(0.3); xcmd('click 1'); time.sleep(1.5)
log.write('M %.4f start\n' % wall())

keys = 'asdfghjkl'
last = -1
i = 0
t_stop = wall() + secs
next_ev = wall() + 0.2
while wall() < t_stop:
    data = grab(r0, y, x1 + int(cw), 1)
    now = wall()
    if not (is_red(data[int(cw / 2) * 4:int(cw / 2) * 4 + 3]) and is_blue(data[(x1 + int(cw / 2)) * 4:(x1 + int(cw / 2)) * 4 + 3])):
        # the remote view is covered or gone: no sample
        ny = relocate()
        if ny is not None:
            y = ny; log.write('G %.4f y=%d\n' % (now, y)); continue
        if last != -2:
            log.write('H %.4f\n' % now); last = -2
        if ev_hz > 0 and now >= next_ev: next_ev = now + 1.0 / ev_hz
        time.sleep(0.05)
        continue
    g = 0
    for x in xs:
        p = data[x * 4:x * 4 + 3]
        g = (g << 1) | (1 if p[0] + p[1] + p[2] > 384 else 0)
    n = g
    sh = 1
    while sh < 16:
        n ^= n >> sh; sh <<= 1
    now = wall()
    if n != last:
        log.write('S %.4f %d\n' % (now, n)); last = n
    if ev_hz > 0 and now >= next_ev:
        if i % 2 == 0:
            c = keys[(i // 2) % len(keys)]
            log.write('k %.4f %s\n' % (wall(), c)); xcmd('key ' + c)
        else:
            c = 1 + (i // 2) % 3
            log.write('b %.4f %d\n' % (wall(), c)); xcmd('click %d' % c)
        i += 1; next_ev += 1.0 / ev_hz
    time.sleep(0.003)
log.write('M %.4f end\n' % wall())
xdo.stdin.close(); xdo.wait(timeout=5)
