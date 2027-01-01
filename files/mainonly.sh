# mainonly <tag> <n>: the main window alone, closed while it is busy drawing; the process must end without a core dump
mainonly() {
  local t=$(vm 'date "+%F %T"') i; for i in $(seq 1 $2); do
    mw "eval '(setsid rustdesk > /tmp/mo$i.out 2>&1; echo exit=\$? >> /tmp/mo$i.out) & sleep $((4+i%3)).$((i%10)); closew ^RustDesk$; sleep 2'"
    vm "pkill -x rustdesk -u alice && echo '  still there: $i'; tr '\\r' '\\n' < /tmp/mo$i.out | grep -aE 'exit=|fatal|fUni|epoxy|Start clos|GLib|Gtk|CRIT' | sort | uniq -c | tr '\\n' ';' | cut -c1-250; echo"
  done | sort | uniq -c | sort -rn | head -20
  vm "coredumpctl list --no-pager --since '$t' 2>/dev/null | tail -5"
}
