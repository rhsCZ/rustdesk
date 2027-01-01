# cmgap <tag>: sessions that follow each other closely, as a reconnecting client makes them
cmgap() {
  cat > $W/py/gap.py <<'P'
import time, rd
lost = 0; n = 0
for gap in [0.0, 0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.4, 0.5, 0.6, 0.8, 1.0, 1.0, 1.0] * 3:
    try:
        a = rd.Conn(); a.log_in(); e1 = a.hold(3); a.close(); time.sleep(gap)
        b = rd.Conn(); b.log_in(); e2 = b.hold(6); b.close(); n += 1; lost += bool(e1 or e2)
        if e1 or e2: print('gap %.2f first: %s second: %s' % (gap, e1, e2), flush=True)
    except Exception as x: print('gap', gap, repr(x)[:150], flush=True)
    time.sleep(3)
print('pairs', n, 'sessions ended by the host', lost, flush=True)
P
  local t=$(vm 'date "+%F %T"'); echo "##### $1 $(vm 'sha256sum /usr/share/rustdesk/lib/librustdesk.so | cut -c1-12')"
  PYTHONPATH=$W/py python3 $W/py/gap.py
  vm "coredumpctl list --no-pager --since '$t' 2>/dev/null | grep -v probe | tail -20; journalctl --no-pager --since '$t' | grep -iE 'fUnicode|eglMakeCurrent|epoxy|ParagraphBuilder|core dump|dumped' | cut -d' ' -f5- | sed -E 's/[0-9]{3,}/N/g' | sort | uniq -c | head; grep -hE 'ipc to connection manager exit' \$(find /home/alice/.local/share/logs/RustDesk/server -name '*.log' -newermt '$t') | awk -v t='$t' '{print}' | cut -c36- | sort | uniq -c"
}
