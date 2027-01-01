cat > m1.py <<'P'
exec(open("files/menu.py").read())
prepare("after", False); h = Host("rst", None, 1); connect(); wait(lambda: h.logins, 60); time.sleep(5)
click(670, 197); time.sleep(1.5); shot("m1-bar")
h.now.set(); time.sleep(1.5); shot("m1-after-reset"); time.sleep(8); print(h.since(T0)); h.listen(False); kill_all()
P
python3 m1.py out $W/cl_before $W/cl_after
