set -euo pipefail
umask 077
app=$1/rustdesk
label=$2
export LANG=C.UTF-8 GTK_IM_MODULE=fcitx XMODIFIERS=@im=fcitx GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 XDG_SESSION_TYPE=x11
export XDG_RUNTIME_DIR=$(mktemp -d)
export XDG_CONFIG_HOME=$HOME/.config
dir=$(mktemp -d)
pw=$(openssl rand -hex 12)
mkdir -p ~/.config/{rustdesk,fcitx5}
cat > ~/.config/fcitx5/profile <<'PROFILE'
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=pinyin

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=pinyin
Layout=

[GroupOrder]
0=Default
PROFILE
printf "password = '%s'\n" "$pw" > ~/.config/rustdesk/RustDesk.toml
cat > ~/.config/rustdesk/RustDesk2.toml <<'CONFIG'
[options]
direct-server = 'Y'
custom-rendezvous-server = '127.0.0.1'
enable-terminal = 'Y'
enable-lan-discovery = 'N'
verification-method = 'use-permanent-password'
CONFIG
diagnose() {
  if [ "$?" != 0 ]; then
    echo "RustDesk processes $(pgrep -cx rustdesk || true)"
    for pattern in 'TerminalModel' 'TerminalPage' 'Password Wrong' 'No permission' 'Failed to' 'Connection Error' 'authorized' 'open terminal' 'Terminal opened' 'error while loading' 'undefined symbol' 'exception' 'panic' 'terminal service'; do
      echo "Occurrences of $pattern $(grep -rioh "$pattern" "$dir" ~/.local/share/logs/RustDesk 2>/dev/null | wc -l)"
    done
    xdotool search --onlyvisible --name . getwindowname %@ 2>/dev/null | sed -E 's/[^[:space:]]*[0-9][^[:space:]]*/***/g' | head -15
  fi
}
trap diagnose EXIT
openbox >"$dir/wm" 2>&1 &
fcitx5 -D >"$dir/fcitx" 2>&1 &
sleep 2
"$app" --server >"$dir/server" 2>&1 &
for i in {1..40}; do
  if ss -ltn | grep -q ':21118 '; then break; fi
  sleep .5
done
ss -ltn | grep -q ':21118 ' || { echo 'server not ready'; exit 1; }
echo 'direct server ready'
"$app" --terminal 127.0.0.1:21118 --password "$pw" >"$dir/client" 2>&1 &
for i in {1..70}; do
  term=$(xdotool search --onlyvisible --name 'Terminal|127\.0\.0\.1' 2>/dev/null | tail -1 || true)
  if [[ -n "$term" ]]; then break; fi
  sleep .5
done
test -n "$term" || { echo 'terminal window missing'; exit 1; }
echo 'terminal window opened'
sleep 5
xdotool windowactivate --sync "$term"
xdotool mousemove --window "$term" 220 180 click 1
sleep 1
fcitx5-remote -c
sleep .5
capture=/tmp/rd-input-$label
xdotool type --delay 95 "clear && cat > $capture"
sleep .4
xdotool key Return
sleep 1
test -f "$capture" || { echo 'shell input not ready'; exit 1; }
echo 'remote PTY accepted command'
fcitx5-remote -o
fcitx5-remote -s pinyin
sleep 1
fcitx5-remote -n
[[ "$(fcitx5-remote -n)" = pinyin ]]
for word in nihao nihao weishenme ni; do
  xdotool type --delay 110 "$word"
  sleep .3
  xdotool key space
  sleep .5
  xdotool key Return
  sleep .3
done
fcitx5-remote -c
sleep .5
xdotool mousemove --window "$term" 390 300
sleep .3
import -window "$term" -crop 475x200+0+0 png:- | openssl smime -encrypt -aes256 -binary -outform DER -out /tmp/rd-terminal-$label.enc .github/screen.crt
xdotool type --delay 35 'apple111'
sleep .4
xdotool key Return
printf 'copy' | xclip -selection clipboard
sleep .3
xdotool click --repeat 2 --delay 120 3
sleep .6
xdotool key Return
sleep .4
xdotool key ctrl+shift+v
sleep .3
xdotool key ctrl+shift+v
sleep .4
xdotool key Return
sleep .4
xdotool type --delay 10 'kkkkkkkkkkkkkkkk'
sleep .3
xdotool key Return
xset r on
xset r rate 250 32
sleep .3
xdotool keydown k
sleep 1.25
xdotool keyup k
sleep .4
xdotool key Return
sleep .4
for i in {1..6}; do
  xdotool type --delay 35 'apple111'
  xdotool key Return
  sleep .3
done
xdotool key Return
sleep .4
xdotool key ctrl+d
sleep .5
python3 - "$capture" "$label" <<'PY'
import sys, pathlib
s=pathlib.Path(sys.argv[1]).read_text()
lines=s.splitlines()
want=['你好','你好','为什么','你','apple111','copycopy','copycopy','k'*16]
for i,(text,line) in enumerate(zip(want,lines)):
    print(f'input {text}: {line.count(text)} occurrences, {len(line)} chars')
print('line count',len(lines))
print('first inputs', [(l if set(l) <= set('你好为什么aple1coyk') else 'other') for l in lines[:9]])
burst=lines[9:]
print('immediate enter lines',[(l if set(l) <= set('aple1') else 'other') for l in burst])
print('immediate enter chars correct:', ''.join(burst)=='apple111'*6)

if sys.argv[2]=='baseline':
    assert any(x.count(t)>1 for t,x in zip(want[:4],lines)), 'did not reproduce'
    print('Reproduced duplicate Chinese commit on master')
else:
    assert lines[:len(want)]==want, 'unexpected shell input'
    assert len(lines)>=len(want)+1
    repeated=lines[len(want)]
    print('Held key chars (32 Hz)',len(repeated))
    assert set(repeated)=={'k'} and 24<=len(repeated)<=42, 'auto repeat incomplete'
    assert ''.join(burst)=='apple111'*6, 'unexpected immediate enter sequence'
    print('All input matched in peer shell')
PY
