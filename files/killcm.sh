killcm() {
  cat > $W/py/kc.py <<'P'
import subprocess, sys, time, rd
vm = sys.argv[1:]
for i in range(6):
    try:
        a = rd.Conn(); a.log_in(); a.hold(4); sig = ['-9', '-ABRT'][i % 2]
        subprocess.run(vm + ['pkill %s -f "rustdesk --cm$"' % sig], capture_output=True); t = time.time(); e = a.hold(12)
        print('kill', sig, 'host ended the session:', e, 'after %.1f s' % (time.time() - t), flush=True); a.close()
    except Exception as x: print(i, repr(x)[:120], flush=True)
    time.sleep(5)
P
  local t=$(vm 'date "+%F %T"'); echo "##### $1"; PYTHONPATH=$W/py python3 $W/py/kc.py ssh $SSHO root@$G
  vm "grep -hE 'connection manager|Connection closed|#[0-9]+ .*clos' \$(find /home/alice/.local/share/logs/RustDesk/server -name '*.log' -newermt '$t') | tail -14 | cut -c1-170"
}
