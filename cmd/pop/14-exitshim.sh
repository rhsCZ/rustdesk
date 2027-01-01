. files/cm.sh; . files/exitcm.sh; cp files/rd.py files/ctl.py py/; vmreboot 30; login_q 40
gcc -shared -fPIC -O1 -o exitshim.so files/exitshim.c -ldl && vmcp exitshim.so root@$G:/usr/local/lib/exitshim.so; vm 'chmod 755 /usr/local/lib/exitshim.so; echo /usr/local/lib/exitshim.so > /etc/ld.so.preload'
cmexit shim 30; vm 'journalctl -b --no-pager | grep -c "shim: _exit"; rm /etc/ld.so.preload'
cmexit plain 30
