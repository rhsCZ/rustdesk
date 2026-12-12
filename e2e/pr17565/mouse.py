# Two uinput mice: one with a high-resolution wheel (REL_WHEEL_HI_RES, 8 events of 15/120 a notch, as
# hid-logitech-hidpp reports the M720), one with a standard wheel (REL_WHEEL only).
# Reads commands from a FIFO: "<hires|std> <notches>" (negative = down).
import os, sys, time
from evdev import UInput, ecodes as e

base = {e.EV_KEY: [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE], e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL]}
hires = {e.EV_KEY: base[e.EV_KEY], e.EV_REL: base[e.EV_REL] + [e.REL_WHEEL_HI_RES]}
mice = {
    'hires': UInput(hires, name='e2e hires wheel mouse', vendor=0x046d, product=0x1024),
    'std': UInput(base, name='e2e standard wheel mouse', vendor=0x1234, product=0x5678),
}
fifo = sys.argv[1]
os.mkfifo(fifo)
print('ready', flush=True)
while True:
    with open(fifo) as f:
        for line in f:
            kind, n = line.split()
            n = int(n)
            step = 1 if n > 0 else -1
            m = mice[kind]
            for _ in range(abs(n)):
                if kind == 'hires':
                    for i in range(8):
                        m.write(e.EV_REL, e.REL_WHEEL_HI_RES, 15 * step)
                        if i == 7:
                            m.write(e.EV_REL, e.REL_WHEEL, step)
                        m.syn()
                        time.sleep(0.012)
                else:
                    m.write(e.EV_REL, e.REL_WHEEL, step)
                    m.syn()
                time.sleep(0.15)
            print(f'done {kind} {n}', flush=True)
