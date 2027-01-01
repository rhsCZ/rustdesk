. files/idtest.sh
pwcheck() { PYTHONPATH=$W/py timeout 40 python3 -c 'import rd; a=rd.Conn(); a.log_in(); print("password ok"); a.close()' 2>&1 | tail -1; }
vm 'sed -E "s/^(password|salt|key_pair|enc_id).*/\1 .../" /root/.config/rustdesk/RustDesk.toml | head -8; sed -E "s/^(password|salt|key_pair|enc_id).*/\1 .../" /var/lib/sddm/.config/rustdesk/RustDesk.toml | head -8'; pwcheck
RS=10.77.0.1; rdopts; pwcheck; vmreboot 40; pwcheck
for i in 1 2 3; do for v in before after; do case $i in 1) m=m;; 2) m=c;; 3) m=q;; esac; handid R$i$v $v relay $m; done; done
