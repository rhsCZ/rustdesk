. files/hand.sh; . files/fix.sh; fixclients
for v in cl_before cl_after; do echo "##### $v: session up in the desktop, then the service is stopped for good"; vm 'systemctl start rustdesk'; vmreboot 40; login_x() { type_ $OSPW; mon "sendkey ret"; sleep 40; }; login_x
  sudo timeout 200 tcpdump -l -i tap0 -nn -tttt 'tcp port 21118 and (tcp[tcpflags] & (tcp-rst|tcp-fin|tcp-syn) != 0)' > $W/td.txt 2>/dev/null &
  CL=$W/$v; export CL; client; sleep 20; cshot $v-up; echo "stop at $(date -u +%T)"; vm 'systemctl stop rustdesk; pkill -9 -f "rustdesk --server"; true' ; sleep 20; cshot $v-20s; sleep 45; cshot $v-65s
  clog 12; sed -E 's/^[0-9-]+ //; s/win.*//; s/seq [0-9:]+,?//' $W/td.txt | grep -E "S\]|F|R" | tail -14; client_stop; sudo pkill tcpdump; done
vm 'systemctl start rustdesk'
