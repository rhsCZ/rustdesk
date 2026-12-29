. $HOME/w/src/files/lib.sh; guest gnome-shell; vm 'apt-get install -yq x11-utils xdotool >/dev/null 2>&1'
for V in 1.2.2 nightly; do echo; echo "################ $V"; vm "export DEBIAN_FRONTEND=noninteractive; apt-get install -yq --allow-downgrades /root/$V.deb > /tmp/rd.log 2>&1; echo install=\$?; systemctl stop rustdesk; pkill -x rustdesk; rm -rf /root/.config/rustdesk /home/alice/.config/rustdesk; systemctl restart rustdesk"; sleep 10; opt "" 12 | grep 21118 | cut -c1-60
( sleep 5; shot $V-5565-login; sleep 17; shot $V-5565-chat ) & py chat.py; wait; sleep 8; done
