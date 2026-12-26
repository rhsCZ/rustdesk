#!/usr/bin/env python3
# anim.py LOG [HZ=50] [NOISE=1]
#   Host-side sink for the interactivity probe: a window with a Gray-coded 16-bit frame counter (red cell,
#   16 black/white cells, blue cell) that changes HZ times a second, plus a field of random blocks so that
#   every frame carries some video data. Logs with wall-clock time: "F t n" each counter drawn, "K t keycode"
#   each key press, "B t button" each button press.
import random, select, sys, time
from Xlib import X, display

# real time that a later step of the system clock does not move
_BASE = time.time() - time.monotonic()
def wall(): return _BASE + time.monotonic()

log = open(sys.argv[1], 'a', buffering=1)
hz = float(sys.argv[2]) if len(sys.argv) > 2 else 50.0
noise = len(sys.argv) <= 3 or sys.argv[3] == '1'
CELL, X0, Y0, BH = 32, 10, 10, 44
d = display.Display()
s = d.screen()
win = s.root.create_window(0, 0, 660, 440, 0, s.root_depth, X.InputOutput, X.CopyFromParent,
                           background_pixel=0x303030,
                           event_mask=X.KeyPressMask | X.ButtonPressMask | X.ExposureMask)
win.set_wm_name('anim')
win.map()
gc = win.create_gc(foreground=0)

def rect(color, x, y, w, h):
    gc.change(foreground=color)
    win.fill_rectangle(gc, x, y, w, h)

def cell(i, color):
    rect(color, X0 + i * CELL, Y0, CELL, BH)

def draw_all(g):
    cell(0, 0xff0000)
    for i in range(16):
        cell(1 + i, 0xffffff if (g >> (15 - i)) & 1 else 0x000000)
    cell(17, 0x0000ff)

n = 0
g = 0
draw_all(g)
d.flush()
period = 1.0 / hz
next_t = wall() + period
fd = d.fileno()
while True:
    while d.pending_events():
        e = d.next_event()
        if e.type == X.KeyPress:
            log.write('K %.4f %d\n' % (wall(), e.detail))
        elif e.type == X.ButtonPress:
            log.write('B %.4f %d\n' % (wall(), e.detail))
        elif e.type == X.Expose and e.count == 0:
            draw_all(g)
    now = wall()
    if now >= next_t:
        n = (n + 1) & 0xffff
        g2 = n ^ (n >> 1)
        diff = g ^ g2
        g = g2
        for i in range(16):
            if (diff >> (15 - i)) & 1:
                cell(1 + i, 0xffffff if (g >> (15 - i)) & 1 else 0x000000)
        if noise:
            for _ in range(6):
                rect(random.getrandbits(24), X0 + random.randrange(10) * 60, Y0 + 70 + random.randrange(5) * 60, 60, 60)
        d.flush()
        log.write('F %.4f %d\n' % (wall(), n))
        next_t += period
        if next_t < now:
            next_t = now + period
    d.flush()
    select.select([fd], [], [], max(0.0, min(next_t - wall(), 0.02)))
