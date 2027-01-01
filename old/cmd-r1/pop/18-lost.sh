. files/cm.sh; . files/lost.sh; cp files/rd.py files/ctl.py py/
vm 'dpkg -r rustdesk-unattended-wayland rustdesk >/dev/null 2>&1; DEBIAN_FRONTEND=noninteractive apt-get install -yq --reinstall --allow-downgrades /root/rd.deb >/tmp/rd.log 2>&1; rustdesk --option allow-drm-capture Y'; vmreboot 30; login_q 40; vm 'dpkg -l | grep rustdesk | cut -c1-80; pgrep -af Xwayland | cut -c1-120; grep -h drm /root/.config/rustdesk/RustDesk2.toml'
lost a 5 62 "pkill -9 -u alice -f 'rustdesk --cm\$'"; lost x 8 5 "pkill -9 -x Xwayland"
