. files/idtest.sh; for i in 4 5 6; do for v in before after; do case $i in 4) m=m;; 5) m=m;; 6) m=c;; esac; handid d$i$v $v direct $m; done; done
