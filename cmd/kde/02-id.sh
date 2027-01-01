. files/idtest.sh; for i in 1 2 3; do for v in before after; do case $i in 1) m=m;; 2) m=c;; 3) m=q;; esac; handid d$i$v $v direct $m; done; done
