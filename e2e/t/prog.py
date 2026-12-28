"""What runs inside the remote terminal."""
import sys, time
what = sys.argv[1]
if what == 'flood':      # n numbered lines of the given width, each its own write
    n, w = int(sys.argv[2]), int(sys.argv[3])
    for i in range(n):
        print('<%08d> ' % i + 'x' * w, flush=True)
elif what == 'slow':     # 20 numbered lines, 50 ms apart
    for i in range(20):
        print('<%08d>' % i, flush=True); time.sleep(0.05)
    print('all' + 'done', flush=True)
elif what == 'clock':
    while True:
        print(time.time(), flush=True); time.sleep(0.2)
elif what == 'yes':      # prints for ever, never reads its input
    while True:
        print('y' * 60, flush=True)
elif what == 'yesfor':
    end = time.time() + float(sys.argv[2])
    while time.time() < end:
        print('y' * 60, flush=True)
elif what == 'random':   # incompressible
    import base64, os
    for i in range(int(sys.argv[2])):
        print(base64.b64encode(os.urandom(75)).decode(), flush=True)
elif what == 'gaps':     # prints for the given time and writes to a file how long it was held
    import base64, os
    path, end, last, gaps = sys.argv[2], time.time() + float(sys.argv[3]), time.time(), []
    i = 0
    while time.time() < end:
        print('<%08d> ' % i + base64.b64encode(os.urandom(66)).decode(), flush=True); i += 1
        now = time.time()
        if now - last > 2: gaps.append(round(now - last, 1)); open(path, 'w').write(f'{gaps}')
        last = now
    open(path, 'w').write(f'{gaps} ended, {i} lines')
elif what == 'sleep30':
    time.sleep(30)
