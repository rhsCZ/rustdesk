cat > files/m1.py <<'P'
exec(open("files/menu.py").read())
prepare("after", False); h = Host("rst", None, 1); connect(); wait(lambda: h.logins, 60); time.sleep(5)
shot("m1-start"); click(670, 197); time.sleep(1.5); shot("m1-bar")
for i, x in enumerate((577, 613, 649, 685, 721)):
    click(x, 215); time.sleep(1.2); shot("m1-icon%d" % i); key("Escape"); time.sleep(0.8); shot("m1-esc%d" % i)
h.now.set(); time.sleep(1.5); shot("m1-after-reset"); time.sleep(8); print(h.since(T0)); h.listen(False); kill_all()
P
python3 files/m1.py out $W/cl_before $W/cl_after
