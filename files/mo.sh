# as alice: main window alone, started and closed n times; what does the process end with?
closew_() { kw "workspace.windowList().filter(w=>(w.resourceClass+'').match(/rustdesk/i) && (w.caption+'').match(/^RustDesk$/)).forEach(w=>w.closeWindow())"; }
for i in $(seq 1 ${N:-40}); do
  rustdesk > /tmp/mo.$i 2>&1 & p=$!; sleep $((3+i%4)).$((i%10)); closew_; for j in $(seq 1 16); do kill -0 $p 2>/dev/null || break; sleep 0.5; done
  kill -0 $p 2>/dev/null && { echo "still running after 8 s"; kill -9 $p; }; wait $p 2>/dev/null; echo "exit=$? $(tr '\r' '\n' < /tmp/mo.$i | grep -aoE 'check.fUnicode.|eglMakeCurrent failed|epoxy_get_proc|Start closing|Segm' | sort | uniq -c | tr -s ' \n' ' ')"
done | sort | uniq -c
