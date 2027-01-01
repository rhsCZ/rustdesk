# client trees: cl = release files as published, clb / cla = same with libapp.so built without / with the change
fixclients() {
  [ -d $W/apps ] || gh run download 53077244136 -R rustdesk/rustdesk -n apps -D $W/apps
  for v in before after; do d=$W/cl_$v; [ -d $d ] || { cp -a $W/cl $d; cp $W/apps/$v.so $d/usr/share/rustdesk/lib/libapp.so; }; sha256sum $d/usr/share/rustdesk/lib/libapp.so | cut -c1-16; done
}
