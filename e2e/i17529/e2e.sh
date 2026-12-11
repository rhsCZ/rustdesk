#!/bin/bash
# Issue 17529 e2e round 3.
# 1. Receive: the Linux host on 31220 copies a PNG every 45 s. A macOS controller, first 1.5.5 and then the PR build,
#    logs what lands on its pasteboard and pastes it into an NSTextView and into TextEdit.
# 2. Send: the PR build connects in turn to three Linux hosts (master, 42a0a5809, PR head) and copies a screenshot,
#    a valid TIFF with a broken PNG, a TIFF and a PNG of different size in separate items, and a 16-bit PNG over
#    16 MiB with its TIFF, then text. A text copy separates the images so the hosts log each one.
set -u
SECRET=$1; T=$2; OUT=$3
D=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
HOSTPW=$(sed -n 2p "$SECRET")
echo "$(sed -n 1p "$SECRET") i17529-host.test" | sudo tee -a /etc/hosts >/dev/null
ts() { python3 -c 'import datetime; print(datetime.datetime.now(datetime.timezone.utc).strftime("%H:%M:%S.%f")[:-3])'; }
log() { echo "$(ts) $*" | tee -a "$OUT/timeline.txt"; }
pb() {
  osascript -l JavaScript -e '
ObjC.import("AppKit");
var p = $.NSPasteboard.generalPasteboard, items = p.pasteboardItems, r = ["items=" + items.count];
for (var i = 0; i < items.count; i++) {
  var t = items.objectAtIndex(i).types, a = [];
  for (var j = 0; j < t.count; j++) a.push(t.objectAtIndex(j).js);
  r.push("[" + a.join(",") + "]");
}
r.push("NSImage objects=" + p.readObjectsForClassesOptions($([$.NSImage]), $({})).count);
r.join(" ")' 2>&1
}
tvpaste() {
  osascript -l JavaScript -e '
ObjC.import("AppKit");
$.NSApplication.sharedApplication;
var tv = $.NSTextView.alloc.initWithFrame($.NSMakeRect(0, 0, 400, 400));
tv.setRichText(true); tv.setImportsGraphics(true);
tv.readSelectionFromPasteboard($.NSPasteboard.generalPasteboard);
"NSTextView paste: attachments=" + (tv.textStorage.string.js.split("￼").length - 1)' 2>&1
}
tiff() {
  osascript -l JavaScript -e '
ObjC.import("AppKit");
var p = $.NSPasteboard.generalPasteboard, d = p.dataForType("public.tiff"), t = p.types, a = [];
for (var j = 0; j < t.count; j++) a.push(t.objectAtIndex(j).js);
var r = d.isNil() ? null : $.NSBitmapImageRep.imageRepWithData(d);
"pasteboard types: " + a.join(",") + "; dataForType(public.tiff): " + (d.isNil() ? "nil" : (r.isNil() ? "undecodable" : r.pixelsWide + "x" + r.pixelsHigh))' 2>&1
}
change() { osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSPasteboard.generalPasteboard.changeCount' 2>&1; }
has_image() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var p=$.NSPasteboard.generalPasteboard; (p.availableTypeFromArray($(["public.png","public.tiff"])).isNil() ? "no" : "yes")' 2>&1; }
wait_image() {
  local last end c
  last=$(change); end=$((SECONDS + 150))
  while [ $SECONDS -lt $end ]; do
    c=$(change)
    if [ "$c" != "$last" ]; then
      last=$c; sleep 1
      [ "$(has_image)" = yes ] && return 0
    fi
    sleep 0.5
  done
  return 1
}
textedit_paste() {
  open -a TextEdit
  sleep 4
  osascript -e 'tell application "System Events" to keystroke "v" using command down' 2>&1
  sleep 4
  screencapture -x "$OUT/$1-textedit.png" 2>/dev/null || true
  killall TextEdit 2>/dev/null
  sleep 2
}

python3 - "$T/big16.png" <<'PY'
import os, struct, sys, zlib
w = h = 1800
raw = b"".join(b"\0" + os.urandom(w * 6) for _ in range(h))
def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
ihdr = struct.pack(">IIBBBBB", w, h, 16, 2, 0, 0, 0)
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
PY

C="$HOME/Library/Preferences/com.carriez.RustDesk"
mkdir -p "$C"
printf "[options]\ncustom-rendezvous-server = '127.0.0.1:1'\nenable-lan-discovery = 'N'\n" > "$C/RustDesk2.toml"
printf "[options]\nenable-check-update = 'N'\n" > "$C/RustDesk_local.toml"

receive() {
  local name=$1 app=$2
  log "== receive, $name: connect to the copying host"
  printf "before-$name" | pbcopy
  "$T/$app/RustDesk.app/Contents/MacOS/RustDesk" --connect "i17529-host.test:31220" --password "$HOSTPW" > "$OUT/rustdesk-recv-$name.log" 2>&1 &
  sleep 30
  screencapture -x "$OUT/recv-$name-session.png" 2>/dev/null || true
  if wait_image; then
    log "   $name received an image: $(pb)"
    log "   $name $(tvpaste)"
    log "   $name $(tiff)"
    textedit_paste "recv-$name"
    log "   $name TextEdit paste: see recv-$name-textedit.png"
  else
    log "   $name: no image within 150 s"
  fi
  pkill -f "$app/RustDesk.app/Contents/MacOS/RustDesk"
  sleep 5
}

sep() {
  log "   text sep-$1"
  printf "sep-$1" | pbcopy
  sleep 8
}

send() {
  local host=$1 port=$2
  log "== send to host $host"
  printf "before-$host" | pbcopy
  "$T/pr/RustDesk.app/Contents/MacOS/RustDesk" --connect "i17529-host.test:$port" --password "$HOSTPW" > "$OUT/rustdesk-send-$host.log" 2>&1 &
  sleep 30
  screencapture -x "$OUT/send-$host-session.png" 2>/dev/null || true
  log "   a: screenshot"
  screencapture -c -x -R 100,100,320,200
  log "      pasteboard: $(pb)"
  sleep 12
  sep 1
  log "   b: $(osascript -l JavaScript "$D/craft.js" broken 2>&1)"
  log "      pasteboard: $(pb)"
  sleep 12
  sep 2
  log "   c: $(osascript -l JavaScript "$D/craft.js" split 2>&1)"
  log "      pasteboard: $(pb)"
  sleep 12
  sep 3
  log "   d: $(osascript -l JavaScript "$D/craft.js" big "$T/big16.png" 2>&1)"
  log "      pasteboard: $(pb)"
  sleep 60
  log "   e: text after-big-$host"
  printf "after-big-$host" | pbcopy
  sleep 20
  pkill -f pr/RustDesk.app/Contents/MacOS/RustDesk
  sleep 5
}

receive base rel
receive pr pr
send master 31218
send 42a0a5809 31219
send head 31221
log done
