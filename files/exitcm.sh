# cmexit <tag> <n>: a session is up, --server is killed hard so that --cm runs its own exit path; does --cm end cleanly?
cmexit() {
  cat > $W/py/ex.py <<'P'
import subprocess, sys, time, random, rd
n = int(sys.argv[1]); vm = sys.argv[2:]
for i in range(n):
    try:
        a = rd.Conn(); a.log_in(); a.hold(2 + random.random() * 1.5)
        subprocess.run(vm + ['pkill -9 -u alice -f "rustdesk --server"'], capture_output=True)
        try: a.close()
        except Exception: pass
    except Exception as x: print(i, repr(x)[:120], flush=True)
    time.sleep(6)
P
  local t=$(vm 'date "+%F %T"'); echo "##### $1 $2 times"
  PYTHONPATH=$W/py python3 $W/py/ex.py $2 ssh $SSHO root@$G
  vm "coredumpctl list --no-pager --since '$t' 2>/dev/null | tail -12; coredumpctl info --no-pager --since '$t' 2>/dev/null | grep -E 'Command Line|Signal|#[0-9]+ ' | cut -c1-130 | head -60; journalctl --no-pager --since '$t' | grep -iE 'fUnicode|eglMakeCurrent|epoxy|ParagraphBuilder|dumped|GLXContext|assert' | sed -E 's/^.{16}[^ ]+ //; s/[0-9]{3,}/N/g' | sort | uniq -c | sort -rn | head -12; grep -hE 'quit_cm|ipc connection closed|exit' \$(find /home/alice/.local/share/logs/RustDesk/cm -name '*.log' -newermt '$t') | cut -c36- | sort | uniq -c | head"
}
