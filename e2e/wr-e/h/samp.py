#!/usr/bin/env python3
# samp.py DST OUT SECS: every 0.5 s the size of DST or DST.download, stamped with the monotonic clock (the wall clock is stepped during the run)
import os, sys, time
dst, out, secs = sys.argv[1], sys.argv[2], float(sys.argv[3])
t0 = time.monotonic(); f = open(out, 'a', buffering=1)
while time.monotonic() - t0 < secs:
    fin = os.path.exists(dst)
    p = dst if fin else dst + '.download'
    try: s = os.path.getsize(p)
    except OSError: s = 0
    f.write('%.2f %d %d\n' % (time.monotonic(), s, 1 if fin else 0))
    if fin: break
    time.sleep(0.5)
