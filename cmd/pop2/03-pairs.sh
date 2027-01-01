vm 'grep -nE -A0 "SET_MASTER" /root/st.log | head -20 | cut -c1-150; python3 - <<P
import re
L=[l for l in open("/root/st.log",errors="replace")]
last={}
for l in L:
    p=l.split(None,2)
    if len(p)<3: continue
    if "SET_MASTER" in l and "= 0" in l: last[p[0]]=p[1]; print("held from",p[1],"pid",p[0])
    if "DROP_MASTER" in l and p[0] in last: print("   dropped",p[1],"pid",p[0]); del last[p[0]]
    if p[0] in last and "openat" in l and "card0" in l: print("   Mesa opens card0",p[1])
P'
