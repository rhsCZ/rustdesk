#!/bin/bash
# lopt.sh NAME webrtc|default|k=v ... -> RustDesk_local.toml of that container's user
. $(dirname $0)/env.sh
NAME=$1; shift
case "$1" in
webrtc) set -- enable-webrtc=Y enable-udp-punch=N enable-ipv6-punch=N enable-tcp-punch=N;;
default) set --;;
esac
BODY="[options]"; for kv in "$@"; do BODY="$BODY\n${kv%%=*} = '${kv#*=}'"; done
X $NAME "printf \"$BODY\n\" > \$HOME/.config/rustdesk/RustDesk_local.toml; tr '\n' ' ' < \$HOME/.config/rustdesk/RustDesk_local.toml"; echo
