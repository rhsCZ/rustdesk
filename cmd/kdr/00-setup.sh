. files/setup.sh; server; setup_kde; fixclients 2>/dev/null; . files/fix.sh; fixclients; ss -ltn | grep -c 2111; tail -3 srv/hbbs.log | cut -c1-160
