set -euo pipefail
umask 077
mkdir -p evidence
cat > "$RUNNER_TEMP/sway.conf" <<EOF
output * resolution 1280x800
xwayland force
default_border none
for_window [class=".*"] floating enable
for_window [app_id=".*"] floating enable
exec sh -c 'echo \$DISPLAY > $RUNNER_TEMP/display'
EOF
sway -c "$RUNNER_TEMP/sway.conf" >evidence/sway.log 2>&1 &
trap 'swaymsg exit >/dev/null 2>&1 || true' EXIT
for i in $(seq 1 100); do
  if [[ -s $RUNNER_TEMP/display ]]; then break; fi
  sleep .1
done
export SWAYSOCK="$(find "$XDG_RUNTIME_DIR" -name 'sway-ipc*.sock' | head -1)"
export WAYLAND_DISPLAY="$(basename "$(find "$XDG_RUNTIME_DIR" -type s -name 'wayland-*' | head -1)")"
export DISPLAY="$(cat "$RUNNER_TEMP/display")"
xdpyinfo >/dev/null
swaymsg -t get_version | head -8
protoc -I libs/base/protos --python_out=.github/wayland-test libs/base/protos/message.proto
export HOME="$RUNNER_TEMP/rd-home"
export XDG_CONFIG_HOME=$HOME/.config
export XDG_DATA_HOME=$HOME/.local/share
mkdir -p "$XDG_CONFIG_HOME/rustdesk"
unset GDK_BACKEND
/usr/bin/python3 -u .github/wayland-test/compare.py
