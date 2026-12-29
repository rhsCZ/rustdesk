. $HOME/w/src/files/lib.sh; guest gnome-shell; get 1.2.0 x86_64.deb; vm 'apt-get install -yq xdotool libvdpau1 >/dev/null 2>&1; pkill -f gnome-control-center'
xs gnome-shell 'gsettings set org.gnome.desktop.session idle-delay 0; gsettings get org.gnome.desktop.interface enable-animations; gsettings set org.gnome.desktop.interface enable-animations true'
xbg gnome-shell 'xterm -bg white -fg black -geometry 190x55+20+40 -e "ls -lR /usr | head -52; sleep 900"'
for V in 1.2.0 nightly; do echo; echo "################ $V"; vm "export DEBIAN_FRONTEND=noninteractive; apt-get install -yq --allow-downgrades /root/$V.deb > /tmp/rd.log 2>&1; echo install=\$?; systemctl stop rustdesk; pkill -x rustdesk; rm -rf /root/.config/rustdesk /home/alice/.config/rustdesk; systemctl restart rustdesk"; sleep 10; opt "" 12 | grep 21118 | cut -c1-60
py bright.py $V-7289; xbg gnome-shell 'gnome-session-quit --logout'; sleep 3; shot $V-7289-local; xs gnome-shell 'xdotool key Escape'; done
