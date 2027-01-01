. files/idtest.sh; fixclients && { n=0; for m in m q m c q; do n=$((n+1)); handid ip$n after ip $m; done; }
