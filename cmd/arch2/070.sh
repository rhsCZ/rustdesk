. $HOME/w/src/files/lib.sh; guest xfwm4; V=nightly; vm "pacman -U --noconfirm /root/nightly.pkg.tar.zst 2>&1 | tail -1"; vm "systemctl restart rustdesk"; sleep 8; opt "" 12 | grep 21118 | cut -c1-60
xs xfwm4 'xrandr --output Virtual-2 --off; xrandr --output Virtual-1 --panning 0x0; xrandr --output Virtual-1 --mode 1280x800 --scale 1x1 --pos 0x0; xrandr --fb 4000x2000; xrandr | head -3'
lay() { echo; echo "## $V: $1"; xs xfwm4 "xrandr $2; sleep 3; xrandr --listmonitors; xrandr | head -1"; T=100 py mouse2.py $V-$3; shot $V-$3-head0; }
lay "two 1280x800 side by side" "--output Virtual-1 --panning 0x0 --mode 1280x800 --pos 0x0 --scale 1x1 --primary --output Virtual-2 --mode 1280x800 --pos 1280x0 --scale 1x1" plain
lay "second one left of the primary and lower" "--output Virtual-1 --panning 0x0 --mode 1280x800 --pos 1024x0 --primary --output Virtual-2 --mode 1024x768 --pos 0x200" left
lay "second one scaled 1.5" "--fb 4000x2000 --output Virtual-1 --panning 0x0 --mode 1280x800 --pos 0x0 --primary --output Virtual-2 --mode 1280x800 --scale 1.5x1.5 --pos 1280x0" scaled
