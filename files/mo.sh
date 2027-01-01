# as alice: the main window, alone or with sessions to three hosts, closed; what does the process end with?
closew_() { kw "workspace.windowList().filter(w=>(w.resourceClass+'').match(/rustdesk/i) && (w.caption+'').match(/$1/)).forEach(w=>w.closeWindow())"; }
one() { # <mode> <i>
  rustdesk > /tmp/mo.$1.$2 2>&1 & local p=$!; sleep $((3+$2%4)).$(($2%10))
  [ $1 != alone ] && { for a in 10.77.0.1 10.77.0.11 10.77.0.12; do rustdesk --connect $a --password $PW > /dev/null 2>&1 & sleep 2; done; sleep 3; }
  [ $1 = after ] && { closew_ 'Remote Desktop'; sleep 1.$(($2%10)); }
  closew_ '^RustDesk$'; [ $1 = before ] && { sleep 1.$(($2%10)); closew_ 'Remote Desktop'; }
  for j in $(seq 1 16); do kill -0 $p 2>/dev/null || break; sleep 0.5; done
  kill -0 $p 2>/dev/null && { echo -n "still running after 8 s "; kill -9 $p; }; wait $p 2>/dev/null; echo "$1 exit=$? $(tr '\r' '\n' < /tmp/mo.$1.$2 | grep -aoE 'check.fUnicode.|eglMakeCurrent failed|epoxy_get_proc|Start closing|Segm' | sort | uniq -c | tr -s ' \n' ' ')"
}
for m in alone after before; do for i in $(seq 1 ${N:-25}); do one $m $i; done | sort | uniq -c; done
