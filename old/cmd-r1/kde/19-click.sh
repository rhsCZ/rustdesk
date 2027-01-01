. files/hand.sh; . files/fix.sh; fixclients; CL=$W/cl_after
fastclick() { # <tag> <x> : click 0.5 s after the dialog is up
  echo "##### $1 at $2"; vm 'systemctl start rustdesk' ; vmreboot 40; watcher
  sudo timeout 120 tcpdump -l -i tap0 -nn -tttt 'tcp port 21118 and (tcp[tcpflags] & (tcp-rst|tcp-fin|tcp-syn) != 0)' > $W/td.txt 2>/dev/null &
  client; sleep 22; mover & local mp=$! c; cl_type
  for i in $(seq 1 200); do c=$(DISPLAY=:1 import -window root -crop 1x1+755+572 -depth 8 txt:- | grep -oE '#[0-9A-F]{6}' | tail -1); [ "$c" = "#0071FF" ] && break; done
  kill $mp; echo "blue button '$c' at $(date -u +%T.%3N)"; sleep 0.3; DISPLAY=:1 xdotool mousemove $2 579 click 1; echo "clicked $(date -u +%T.%3N)"; sleep 12; cshot $1-12s
  sed -E 's/^[0-9-]+ //; s/win.*//; s/seq [0-9:]+,?//' $W/td.txt | tail -8; clog 8; client_stop; sudo pkill tcpdump
}
fastclick r1 781; fastclick r2 651
