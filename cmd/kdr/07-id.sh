. files/idtest.sh; n=6; for m in q q m c q q; do n=$((n+1)); handid R${n}after after relay $m; [ $n -le 10 ] && handid R${n}before before relay $m; done
