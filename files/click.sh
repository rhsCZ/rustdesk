# clickcase <tag> <word>: m-mode login, then click the button whose text starts with <word> as soon as the reset dialog is there
clickcase() {
  echo "##### $1 click '$2'"; vmreboot 40; watcher; client; sleep 22; mover & local mp=$!; cl_type
  local i x; for i in $(seq 1 60); do DISPLAY=:1 import -window root $W/s.png; x=$(tesseract $W/s.png - --psm 11 2>/dev/null | grep -c "reset by peer\|eset by p"); [ "$x" != 0 ] && break; done
  kill $mp; [ "$x" = 0 ] && { echo "no reset dialog"; cshot $1-none; client_stop; return; }
  xy=$(tesseract $W/s.png - --psm 11 tsv 2>/dev/null | awk -F'\t' -v w="$2" '$12==w {print int($7+$9/2), int($8+$10/2)}' | tail -1); echo "dialog after $i looks, button at $xy"; cp $W/s.png $O/c-$1-dialog.png
  DISPLAY=:1 xdotool mousemove $xy click 1; sleep 1; cshot $1-1s; sleep 7; cshot $1-8s; sleep 15; cshot $1-23s; clog 12; client_stop
}
