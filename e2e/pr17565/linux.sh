#!/bin/bash
# PR 17565 e2e, Linux X11 controller: a real Xorg with xf86-input-libinput and uinput mice, so a
# high-resolution wheel reaches GTK/Flutter as XI2 smooth-scroll eighths, as on the reporter's desktop.
# The host (elsewhere) logs every wheel button it gets; this side logs when each case ran.
# Usage: linux.sh <secret> <out> <base.deb> <pr.deb>
set -euo pipefail
secret=$1 out=$2 base_deb=$3 pr_deb=$4
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out"
log() { echo "$(date -u +%H:%M:%S.%3N) $*" | tee -a "$out/timeline.txt"; }
host_ip=$(sed -n 1p "$secret" | cut -d: -f1)
host_port=$(sed -n 1p "$secret" | cut -d: -f2)
host_pw=$(sed -n 2p "$secret")
echo "$host_ip wheel17565-host.test" | sudo tee -a /etc/hosts >/dev/null
addr="wheel17565-host.test:$host_port"

sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  xserver-xorg-core xserver-xorg-video-dummy xserver-xorg-input-libinput libinput-tools \
  python3-evdev openbox xdotool x11-utils x11-apps xinput imagemagick dbus-x11 >/dev/null
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$base_deb" >/dev/null
sudo modprobe uinput
log "libinput $(libinput --version), xf86-input-libinput $(dpkg-query -W -f '${Version}' xserver-xorg-input-libinput), kernel $(uname -r)"

sudo python3 -u "$here/mouse.py" /tmp/mouse.fifo > "$out/mouse.txt" 2>&1 &
for i in $(seq 50); do grep -q ready "$out/mouse.txt" 2>/dev/null && break; sleep 0.2; done
sudo Xorg :1 -config "$here/xorg.conf" -noreset -nolisten tcp -novtswitch -sharevts -logfile "$out/xorg.log" >/dev/null 2>&1 &
for i in $(seq 50); do DISPLAY=:1 xdpyinfo >/dev/null 2>&1 && break; sleep 0.2; done
export DISPLAY=:1
eval "$(dbus-launch --sh-syntax)"
openbox >/dev/null 2>&1 &
sleep 2
xinput list > "$out/xinput-list.txt"
cat "$out/xinput-list.txt"
mouse() { echo "$1 $2" | sudo tee /tmp/mouse.fifo >/dev/null; for i in $(seq 100); do grep -q "done $1 $2\$" <(tail -1 "$out/mouse.txt") && return; sleep 0.1; done; }

# What libinput reports for one notch of each mouse, to compare with the issue's debug-events.
ev=$(awk '/^N: Name="e2e hires wheel mouse"/{f=1} f&&/^H: Handlers=/{match($0,/event[0-9]+/); print substr($0,RSTART,RLENGTH); exit}' /proc/bus/input/devices)
sudo timeout 4 libinput debug-events --device "/dev/input/$ev" > "$out/libinput-hires.txt" 2>&1 &
sleep 1; mouse hires -1; wait $! || true
ev2=$(awk '/^N: Name="e2e standard wheel mouse"/{f=1} f&&/^H: Handlers=/{match($0,/event[0-9]+/); print substr($0,RSTART,RLENGTH); exit}' /proc/bus/input/devices)
sudo timeout 3 libinput debug-events --device "/dev/input/$ev2" > "$out/libinput-std.txt" 2>&1 &
sleep 1; mouse std -1; wait $! || true
grep -h SCROLL "$out/libinput-hires.txt" "$out/libinput-std.txt" || true

mkdir -p ~/.config/rustdesk
printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n" > ~/.config/rustdesk/RustDesk2.toml
printf "[options]\nenable-check-update = 'N'\n" > ~/.config/rustdesk/RustDesk_local.toml

run_variant() {
  local variant=$1 deb=$2
  sudo dpkg-deb -x "$deb" /
  log "== variant $variant: librustdesk $(md5sum /usr/share/rustdesk/lib/librustdesk.so | cut -c1-12), app.so $(md5sum /usr/share/rustdesk/lib/libapp.so | cut -c1-12)"
  (setsid rustdesk --connect "$addr" --password "$host_pw" > "$out/main-$variant.out" 2>&1 &)
  local w=
  for i in $(seq 60); do w=$(xdotool search --name 'wheel17565-host' 2>/dev/null | head -1) && [ -n "$w" ] && break; sleep 1; done
  sleep 15
  eval "$(xdotool getwindowgeometry --shell "$w")"
  xdotool windowactivate "$w" 2>/dev/null || true
  xdotool mousemove $((X + WIDTH / 2)) $((Y + HEIGHT / 2))
  sleep 2
  xwd -id "$w" -silent | convert xwd:- "$out/session-$variant.png" || true
  for c in "hires -1" "hires 1" "hires -3" "std -3" "std 3"; do
    log "== case $variant ${c// /:} start"
    mouse $c
    sleep 3
    log "== case $variant ${c// /:} end"
    sleep 2
  done
  pkill -x rustdesk || true
  sleep 6
}
run_variant base "$base_deb"
run_variant pr "$pr_deb"
log "== done"
