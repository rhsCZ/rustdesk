. files/cm.sh; . files/mainwin.sh; mainwin_setup; sed -n '1,/^"\$@"/p' /tmp/mw.sh | grep -v '^"\$@"' > /tmp/mo2.sh; cat files/mo.sh >> /tmp/mo2.sh; vmcp /tmp/mo2.sh root@$G:/tmp/; vm 'chmod a+r /tmp/mo2.sh; loginctl list-sessions | grep alice; head -3 /tmp/env.sh | cut -c1-50'
t=$(vm 'date "+%F %T"'); vm 'systemctl stop rustdesk; sleep 2; pkill -u alice -x rustdesk; true'
vm 'runuser -u alice -- bash /tmp/mo2.sh'; vm "coredumpctl list --no-pager --since '$t' 2>/dev/null | tail -12; coredumpctl info --no-pager --since '$t' 2>/dev/null | grep -E 'Command Line|Signal|thread|#[0-9]+ ' | cut -c1-130 | head -90"
vm 'systemctl start rustdesk'
