. files/cm.sh; . files/mainwin.sh; . files/mainonly.sh; mainwin_setup; vm 'loginctl list-sessions | grep alice; ls -l /tmp/env.sh'; vmcp /tmp/mainclose.sh root@$G:/tmp/ 2>/dev/null; vm 'bash /tmp/mainclose.sh > /dev/null 2>&1; cat /tmp/env.sh | cut -c1-60'; vm 'chmod a+r /tmp/env.sh'
mainonly mo 40
