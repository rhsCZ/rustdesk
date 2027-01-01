. files/cm.sh; . files/gap.sh
vm 'dpkg -l | grep -i rustdesk | cut -c1-90; sha256sum /usr/share/rustdesk/lib/librustdesk.so | cut -c1-12'; sha256sum cl/usr/share/rustdesk/lib/librustdesk.so | cut -c1-12
cmgap now
vm 'dpkg -r rustdesk-unattended-wayland rustdesk >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -yq --reinstall /root/rd.deb >/tmp/rd.log 2>&1; echo master=$?; sha256sum /usr/share/rustdesk/lib/librustdesk.so | cut -c1-12; grep -E "direct|drm" /root/.config/rustdesk/RustDesk2.toml'
vmreboot 30; login_q 40; state | grep -v Name=root; cmgap master
