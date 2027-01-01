# lost <tag> <n> <wait> <what>: with a session up, one process of the desktop goes away; what happens to --cm, --server and the session?
lost() {
  cat > $W/py/lost.py <<'P'
import subprocess, sys, time, rd
n, wait, what = int(sys.argv[1]), float(sys.argv[2]), sys.argv[3]; vm = sys.argv[4:]
run = lambda c: subprocess.run(vm + [c], capture_output=True, text=True, stdin=subprocess.DEVNULL).stdout.strip()
P = "pgrep -u alice -f 'rustdesk --server$' | tr '\\n' ' '; echo -n '/ '; pgrep -u alice -f 'rustdesk --cm$' | tr '\\n' ' '"
for i in range(n):
    try:
        time.sleep(wait); a = rd.Conn(); a.log_in(); a.hold(4); p0 = run(P); k = run(what + '; echo $?'); t = time.time(); e = a.hold(10)
        print('before server/cm: %s | killed: %s | session ended by the host: %s after %.1f s | now: %s' % (p0, k, bool(e), time.time() - t, run(P)), flush=True); a.close()
    except Exception as x: print(i, repr(x)[:120], flush=True)
    time.sleep(5)
P
  local t=$(vm 'date "+%F %T"'); echo "##### $1: $4"; PYTHONPATH=$W/py python3 $W/py/lost.py $2 $3 "$4" ssh $SSHO root@$G
  vm "journalctl --no-pager --since '$t' | grep -iE 'fUnicode|eglMakeCurrent|epoxy_get|dumped|Fatal IO|X connection|Lost connection|Xwayland.*(exit|crash|start)|Broken pipe' | sed -E 's/^.{16}[^ ]+ //; s/[0-9]{3,}/N/g' | sort | uniq -c | sort -rn | head -10; grep -hE 'connection manager exit' \$(find /home/alice/.local/share/logs/RustDesk/server -name '*.log' -newermt '$t') | cut -c36- | sort | uniq -c; grep -hE 'restart server|isplay' \$(find /root/.local/share/logs/RustDesk/service -name '*.log' -newermt '$t') | tail -n 200 | awk -v t='[${t}' '\$0 > t' | cut -c36-190 | sort | uniq -c | tail -6; grep -hE 'quit cm|ipc connection closed' \$(find /home/alice/.local/share/logs/RustDesk/cm -name '*.log' -newermt '$t') | cut -c36- | sort | uniq -c"
}
