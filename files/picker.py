# root in the guest: an absolute pointer that confirms the "Share your screen" dialog again and again
import fcntl, os, struct, sys, time
EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
f = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
io = lambda r, v: fcntl.ioctl(f, r, v)
for e in (EV_KEY, EV_ABS): io(0x40045564, e)
io(0x40045565, 0x110); io(0x40045565, 0x111)
for a in (0, 1): io(0x40045567, a)
io(0x4004556e, 0)  # INPUT_PROP_POINTER
mx = [0] * 64; mx[0], mx[1] = 1279, 799
os.write(f, b'e2e-pointer'.ljust(80, b'\0') + struct.pack('HHHHI', 3, 1, 1, 1, 0) + struct.pack('64i', *mx) + struct.pack('64i', *[0] * 64) * 3)
fcntl.ioctl(f, 0x5501); time.sleep(2)
def ev(*t):
    for a, b, c in t: os.write(f, struct.pack('llHHi', 0, 0, a, b, c))
    os.write(f, struct.pack('llHHi', 0, 0, 0, 0, 0))
def click(x, y):
    ev((EV_ABS, 0, x), (EV_ABS, 1, y)); time.sleep(0.15); ev((EV_KEY, 0x110, 1)); time.sleep(0.08); ev((EV_KEY, 0x110, 0)); time.sleep(0.4)
end = time.time() + float(sys.argv[1])
while time.time() < end: click(640, 398); click(865, 609); time.sleep(1)
