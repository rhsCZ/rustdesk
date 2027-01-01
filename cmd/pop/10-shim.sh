. files/early.sh; cp files/ctl.py files/rd.py py/; export POLL=0.1
gcc -shared -fPIC -O1 -o shim.so files/shim.c -ldl && vmcp shim.so root@$G:/root/
vm 'mkdir -p /etc/systemd/system/rustdesk.service.d; printf "[Service]\nEnvironment=LD_PRELOAD=/root/shim.so\n" > /etc/systemd/system/rustdesk.service.d/shim.conf; systemctl daemon-reload'
for i in 1 2 3 4 5 6; do early s$i 1 | grep -vE "^ .*(magic|rcu)" ; vm 'grep -c shim.so /proc/$(systemctl show -p MainPID --value rustdesk)/maps; journalctl -b -u rustdesk --no-pager | grep -c "shim: dropped"'; done
vm 'rm /etc/systemd/system/rustdesk.service.d/shim.conf; systemctl daemon-reload'
for i in 1 2 3; do early o$i 1 | grep -vE "^ .*(magic|rcu)"; done
