#!/usr/bin/env python3
# xw.py DST OUT TIMEOUT: time from the first byte of DST(.download) on disk to the finished file
import os, sys, time
dst, out, tmo = sys.argv[1], sys.argv[2], float(sys.argv[3])
t_end = time.monotonic() + tmo; t0 = None
while time.monotonic() < t_end:
    if t0 is None and (os.path.exists(dst + '.download') or os.path.exists(dst)): t0 = time.monotonic()
    if os.path.exists(dst):
        open(out, 'w').write('secs=%.2f size=%d\n' % (time.monotonic() - t0, os.path.getsize(dst))); sys.exit(0)
    time.sleep(0.02)
part = os.path.getsize(dst + '.download') if os.path.exists(dst + '.download') else 0
open(out, 'w').write('secs=none part=%d\n' % part)
