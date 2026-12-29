. $HOME/w/src/files/lib.sh; guest gnome-shell; vm 'printf "[Unit]\nAfter=graphical.target\n" >/dev/null; pkill -x xterm'
xs gnome-shell 'gsettings set org.gnome.desktop.screensaver lock-enabled false; gsettings set org.gnome.desktop.session idle-delay 0'; vm 'loginctl unlock-sessions'; sleep 3; xs gnome-shell 'gdbus call --session --dest org.gnome.ScreenSaver --object-path /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.SetActive false'; sleep 2
xbg gnome-shell 'xterm -fa Monospace -fs 11 -bg white -fg black -geometry 130x40+90+60 -e "ls -lR /usr | head -38; sleep 900"'
for V in 1.2.0 nightly; do echo; echo "################ $V"; vm "export DEBIAN_FRONTEND=noninteractive; apt-get install -yq --allow-downgrades /root/$V.deb > /tmp/rd.log 2>&1; echo install=\$?"; vmsh <<X
systemctl stop rustdesk; pkill -x rustdesk; sleep 1; rm -rf /root/.config/rustdesk /home/alice/.config/rustdesk; mkdir -p /root/.config/rustdesk /home/alice/.config/rustdesk
for h in /root /home/alice; do printf "password = '$RDPW'\n" > \$h/.config/rustdesk/RustDesk.toml; printf "[options]\ncustom-rendezvous-server = '127.0.0.1'\ndirect-server = 'Y'\nallow-auto-update = 'N'\nverification-method = 'use-permanent-password'\n" > \$h/.config/rustdesk/RustDesk2.toml; done; chown -R alice: /home/alice/.config/rustdesk
systemctl restart rustdesk; sleep 14; ss -ltnp | grep 21118 | cut -c1-80; pgrep -af "[r]ustdesk --"
X
py bright.py $V-7289; xbg gnome-shell 'gnome-session-quit --logout'; sleep 3; shot $V-7289-local; xs gnome-shell 'xdotool key Escape'; done
