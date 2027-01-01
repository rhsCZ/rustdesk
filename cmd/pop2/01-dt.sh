cp files/ctl.py files/rd.py py/; . files/cmx.sh; . files/early.sh; export POLL=0.1; [ -d $W/drmtap ] || gh run download $DTRUN -R rustdesk/rustdesk -n drmtap -D $W/drmtap
swapdrm orig; for i in 1 2 3; do early o$i 1; done
swapdrm after; for i in 1 2 3 4 5 6; do early a$i 1; done
