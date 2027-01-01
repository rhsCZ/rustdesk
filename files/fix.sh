# client trees: cl = release files as published (master), cl_* = same with the libapp.so of the last good build job
fixclients() {
  local i r; command rm -rf $W/apps; for i in $(seq 120); do r=$(gh run list -R rustdesk/rustdesk -b e2e/cosmic-build -s success -L 1 --json databaseId --jq '.[0].databaseId // 0'); [ ${r:-0} -gt 53108068743 ] && gh run download $r -R rustdesk/rustdesk -n apps -D $W/apps && break; sleep 20; done; echo "clients of run $r"
  for v in before first after; do d=$W/cl_$v; [ -d $d ] || cp -a $W/cl $d; cp $W/apps/$v.so $d/usr/share/rustdesk/lib/libapp.so || return 1; echo "$v $(sha256sum $d/usr/share/rustdesk/lib/libapp.so | cut -c1-16)"; done
  [ $(sha256sum $W/cl_*/usr/share/rustdesk/lib/libapp.so | cut -c1-64 | sort -u | wc -l) = 3 ] || { echo "the client trees are not different"; return 1; }
}
