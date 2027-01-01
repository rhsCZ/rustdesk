. files/hand.sh; . files/fix.sh; fixclients; pkill -f fakehost.py
vm 'systemctl start rustdesk'
CL=$W/cl_before BOOT=40 hand b1 c; CL=$W/cl_before BOOT=40 hand b2 m
for i in 1 2 3; do CL=$W/cl_after BOOT=40 hand a$i c; CL=$W/cl_after BOOT=40 hand am$i m; done
