. files/cm.sh; . files/mainwin.sh; awake; vmreboot 35; login_q 40; vmcp /tmp/mainclose.sh root@$G:/tmp/; vm 'bash /tmp/mainclose.sh >/dev/null'; mainwin_setup; pgrep -f "[r]ustdesk --server" >/dev/null || runner_host
vm 'systemctl stop rustdesk; sleep 1; pgrep -af "[r]ustdesk" | cut -c1-90'
mw "eval '(setsid rustdesk > /tmp/gui.out 2>&1 &) ; sleep 12'"; shot gui0; wins
for a in 10.77.0.1 10.77.0.11 10.77.0.12; do mw "eval '(setsid rustdesk --connect $a --password $RDPW >> /tmp/gui.out 2>&1 &) ; sleep 6'"; done; sleep 6
wins; shot gui1; vm 'pgrep -u alice -af "[r]ustdesk" | sed "s/--password.*//"; tail -5 /tmp/gui.out | cut -c1-200'
