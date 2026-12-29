. $HOME/w/src/files/lib.sh; guest xfwm4; V=nightly
xs xfwm4 'xset s off -dpms'; xbg xfwm4 'pkill -x xterm; xterm -geometry 60x20+100+100 & xterm -geometry 60x20+1400+300 & sleep 1500'; sleep 3
lay() { echo; echo "## $V: $1"; xs xfwm4 "xrandr $2; sleep 3; xrandr --listmonitors; xrandr | head -1"; T=100 py mouse2.py $V-$3; shot $V-$3-head0; }
vm 'systemctl restart rustdesk; sleep 10; ss -ltnp | grep -c 21118'
lay "two 1280x800 side by side" "--output Virtual-1 --mode 1280x800 --pos 0x0 --scale 1x1 --primary --output Virtual-2 --mode 1280x800 --pos 1280x0 --scale 1x1" plain
lay "second one left of the primary and lower" "--output Virtual-1 --mode 1280x800 --pos 1024x0 --primary --output Virtual-2 --mode 1024x768 --pos 0x200" left
xs xfwm4 'xrandr --output Virtual-2 --off; xrandr --fb 4000x2000'
lay "second one scaled 1.5" "--fb 4000x2000 --output Virtual-1 --mode 1280x800 --pos 0x0 --primary --output Virtual-2 --mode 1280x800 --scale 1.5x1.5 --pos 1280x0" scaled
lay "a viewport: 1600x1000 shown on 1280x800" "--output Virtual-2 --off --output Virtual-1 --mode 1280x800 --scale-from 1600x1000 --pos 0x0" viewport
lay "panning in 2560x1440" "--output Virtual-1 --mode 1280x800 --scale 1x1 --panning 2560x1440" panning
sleep 2; vm 'systemctl restart rustdesk'
