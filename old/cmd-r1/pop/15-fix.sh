. files/hand.sh; . files/fix.sh; fixclients; vm 'dpkg -l | grep -i rustdesk | cut -c1-90; systemctl is-active rustdesk'
CL=$W/cl_before BOOT=30 hand b1 m; for i in 1 2 3; do CL=$W/cl_after BOOT=30 hand a$i q; done; for i in 1 2; do CL=$W/cl_after BOOT=30 hand am$i m; done
