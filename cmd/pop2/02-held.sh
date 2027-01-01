. files/cmx.sh; . files/early.sh; export POLL=0.1
for i in 1 2; do
  echo "##### s$i: how long is the card held"; vmreboot 30; vm 'command -v strace >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -yq strace >/dev/null 2>&1; rm -f /root/st.log; systemd-run -q --collect --unit=st strace -f -tt -T -s 80 -e trace=openat,ioctl -o /root/st.log -p $(systemctl show -p MainPID --value rustdesk)'
  ( ctl s$i 50 > $W/early.txt 2>&1 ) & sleep 14; echo "login at $(date -u +%T)"; type_ $OSPW; mon "sendkey ret"; sleep 30; shot s$i-guest; wait; tail -5 $W/early.txt
  vm 'systemctl stop st; grep -nE "dev/dri/card|SET_MASTER|DROP_MASTER|SETMASTER|DROPMASTER|0x1e\)|0x1f\)|0x64, 0x1e|0x64, 0x1f" /root/st.log | tail -40 | cut -c1-170'
done
