D=$HOME/rd-wr-clock; P=$D/p.sh; NET=nwrE; SUB=10.89.225
SRV=$(sed -n 1p $D/e2e/remote); RELAY=$(sed -n 2p $D/e2e/remote); KEYFILE=$D/e2e/remote.key
[ -s $D/e2e/pw ] || (umask 077; head -c 9 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 12 > $D/e2e/pw)
PW=$(cat $D/e2e/pw)
app() { echo /work/app-$1/usr/share/rustdesk/rustdesk; }
ftenv() { echo ""; }
X()  { local n=$1; shift; $P exec    --user 1000 -e HOME=/home/ubuntu -e DISPLAY=:99 -e LIBGL_ALWAYS_SOFTWARE=1 $n bash -c "$*"; }
XD() { local n=$1; shift; $P exec -d --user 1000 -e HOME=/home/ubuntu -e DISPLAY=:99 -e LIBGL_ALWAYS_SOFTWARE=1 $n bash -c "$*" >/dev/null; }
R()  { local n=$1; shift; $P exec $n bash -c "$*"; }
IDS=$(cat $D/e2e/id-* 2>/dev/null | tr '\n' '|' | sed 's/|$//')
redact() { sed -E "s/$PW/<pw>/g; s/[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}/<ip>/g; s/(${IDS:-no-id-yet})/<id>/g"; }
live() { X $1 "ps -eo stat,comm | awk '\$2 == \"rustdesk\" && \$1 !~ /^Z/' | wc -l"; }
