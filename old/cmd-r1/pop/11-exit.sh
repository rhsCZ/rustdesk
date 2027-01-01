. files/cm.sh; . files/exitcm.sh; cp files/rd.py files/ctl.py py/; vmreboot 30; login_q 40; state | grep -v Name=root; cmexit cosmic 30
