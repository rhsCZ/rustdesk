. files/cmx.sh; sed -i 's/disable_audio=pb.OptionMessage.Yes)/disable_audio=pb.OptionMessage.Yes, enable_file_transfer=pb.OptionMessage.Yes)/' py/rd.py; grep -c "enable_file_transfer=pb" py/rd.py
vm 'echo "core dumps of rustdesk, all: $(coredumpctl list --no-pager | grep -c "rustdesk$\|rustdesk ")"; coredumpctl list --no-pager | grep SIG | awk "{print \$3}" | cut -c1-5 | sort | uniq -c'
for v in before after; do
  swaplib $v; cat > $W/py/one.py <<'P'
import rd, sys
a = rd.Conn(); a.log_in(); print('up', a.hold(float(sys.argv[1])), flush=True); a.close()
P
  PYTHONPATH=$W/py python3 $W/py/one.py 14 & sleep 9; snap "$v: session with the file clipboard" | grep -E "^--|cm:|fuse"; vm 'mount | grep -i "fuse" | grep -v fusectl; pkill -9 -u alice -f "rustdesk --server"'; wait; sleep 4; snap "$v: after --server was killed" | grep -E "^--|cm:|fuse"; vm 'mount | grep -i "fuse" | grep -v fusectl'
  PYTHONPATH=$W/py python3 $W/py/one.py 9 & sleep 6; snap "$v: next session" | grep -E "^--|cm:|fuse"; wait; sleep 4; snap "$v: after its normal end" | grep -E "^--|cm:|fuse"
done
