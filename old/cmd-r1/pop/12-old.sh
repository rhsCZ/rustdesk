. files/cm.sh; . files/gap.sh; . files/exitcm.sh; cp files/rd.py files/ctl.py py/
vers() { vm 'dpkg -l | grep -i rustdesk | cut -c1-90; grep -aoE "connection.rs:(2872|3065)" -r /home/alice/.local/share/logs/RustDesk/server/*CURRENT* | sort | uniq -c; sha256sum /usr/share/rustdesk/lib/librustdesk.so | cut -c1-12'; }
old151; vmreboot 30; login_q 40; vers; cmgap una151; cmexit una151 30; vers
vm 'dpkg -r rustdesk-unattended-wayland rustdesk >/dev/null 2>&1'; old151 _ ""; vm 'dpkg -l | grep -i rustdesk | cut -c1-90'; vmreboot 30; login_q 40; cmloop std151 12 9; shot std151; vers; cmexit std151 30
vm 'dpkg -r rustdesk-unattended-wayland rustdesk >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -yq --reinstall --allow-downgrades /root/rd.deb >/tmp/rd.log 2>&1; echo master again=$?'; vmreboot 30
