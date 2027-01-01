# client trees: cl = release files as published (master), cl_* = same with the libapp.so of the build job
fixclients() {
  local i; for i in $(seq 90); do [ -e $W/apps/after.so ] && break; gh run download 53108068743 -R rustdesk/rustdesk -n apps -D $W/apps 2>/dev/null || sleep 20; done
  for v in before first after; do d=$W/cl_$v; [ -d $d ] || { cp -a $W/cl $d; cp $W/apps/$v.so $d/usr/share/rustdesk/lib/libapp.so; }; echo "$v $(sha256sum $d/usr/share/rustdesk/lib/libapp.so | cut -c1-16)"; done
}
