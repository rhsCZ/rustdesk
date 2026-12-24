#!/bin/bash
# lg.sh mark NAME | new NAME [regex] : remember the size of every RustDesk log of this user / print what was written since
M=$HOME/logs/.mark-$2
files() { find $HOME/logs $HOME/.local/share/logs/RustDesk -name '*.log' 2>/dev/null; }
case $1 in
mark) files | while read -r f; do echo "$(stat -c %s "$f") $f"; done > $M;;
new) files | while read -r f; do s=$(awk -v f="$f" '{p=$0; sub(/^[0-9]+ /,"",p); if (p==f) print $1}' $M 2>/dev/null | head -1); tail -c +$(( ${s:-0} + 1 )) "$f"; done | if [ -n "$3" ]; then grep -a -E "$3"; else cat; fi;;
esac
true
