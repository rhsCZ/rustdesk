. files/cm.sh; . files/exitcm.sh; cp files/rd.py files/ctl.py py/
gcc -shared -fPIC -O1 -o exitshim.so files/exitshim.c -ldl || { echo "no shim"; return; }
vm 'DEBIAN_FRONTEND=noninteractive dpkg -r rustdesk-unattended-wayland rustdesk >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -yq --reinstall --allow-downgrades /root/rd.deb >/tmp/rd.log 2>&1; dpkg -l | grep rustdesk | cut -c1-80'; vmreboot 30; login_q 40
vmcp exitshim.so root@$G:/usr/local/lib/exitshim.so; vm 'chmod 755 /usr/local/lib/exitshim.so; echo /usr/local/lib/exitshim.so > /etc/ld.so.preload'
cmexit shim 30; vm 'journalctl -b --no-pager | grep -c "shim: _exit"; rm /etc/ld.so.preload; pgrep -af "rustdesk --cm"'
