. files/cm.sh; . files/lost.sh; cp files/rd.py files/ctl.py py/; pkill -f fakehost.py; vmreboot 35; login_q 40; vm 'rpm -q rustdesk; pgrep -af Xwayland | cut -c1-120; grep -h drm /root/.config/rustdesk/RustDesk2.toml'
lost a 5 62 "pkill -9 -u alice -f 'rustdesk --cm\$'"; lost b 3 3 "pkill -9 -u alice -f 'rustdesk --cm\$'"; lost x 8 5 "pkill -9 -x Xwayland"
