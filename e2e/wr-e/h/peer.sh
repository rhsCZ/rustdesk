#!/bin/bash
# peer.sh NAME LASTOCTET ID -> container with Xvfb + openbox, RustDesk config written, nothing started.
# The public rendezvous names resolve to this container itself, so a configuration mistake cannot reach them.
. $(dirname $0)/env.sh
NAME=$1; IP=$SUB.$2; ID=$3
KEY=$(cat $KEYFILE)
$P ps -aq --filter "name=^$NAME\$" | xargs -r $P rm -f -t 0 >/dev/null 2>&1
$P run -d --name $NAME --hostname $NAME --network $NET --ip $IP --cap-add=NET_RAW,NET_ADMIN --shm-size=512m \
  --add-host rs-ny.rustdesk.com:127.0.0.1 --add-host rs-sg.rustdesk.com:127.0.0.1 --add-host rs-cn.rustdesk.com:127.0.0.1 --add-host rs-ph.rustdesk.com:127.0.0.1 \
  --add-host api.rustdesk.com:127.0.0.1 --add-host admin.rustdesk.com:127.0.0.1 \
  -v $D:/work -v $D/e2e/loginctl:/usr/bin/loginctl:ro rdwre sleep infinity >/dev/null
X $NAME "
C=\$HOME/.config/rustdesk; mkdir -p \$C \$HOME/logs
printf \"id = '$ID'\npassword = '$PW'\n\" > \$C/RustDesk.toml
printf \"rendezvous_server = ''\nnat_type = 0\nserial = 0\n\n[options]\ncustom-rendezvous-server = '$SRV'\nrelay-server = '$RELAY'\nkey = '$KEY'\nverification-method = 'use-permanent-password'\napprove-mode = 'password'\nenable-lan-discovery = 'N'\nenable-check-update = 'N'\nenable-hwcodec = 'N'\n\" > \$C/RustDesk2.toml
(Xvfb :99 -screen 0 1280x800x24 -nolisten tcp > /dev/null 2>&1 &)
sleep 1
(openbox > /dev/null 2>&1 &)
"
echo $ID > $D/e2e/id-$NAME
echo "$NAME up"
