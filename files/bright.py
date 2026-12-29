# bright.py: the picture before, during and after a system dialog of GNOME Shell
import act, sys
t = sys.argv[1]; c = act.connect()
if c:
    print('  displays', [(d.width, d.height) for d in c.info.displays]); c.hold(4); c.pic(t + '-a')
    act.box('setsid gnome-session-quit --logout >/dev/null 2>&1 </dev/null &', timeout=8); c.hold(5); c.pic(t + '-b')
    act.box('xdotool key Escape'); c.hold(4); c.pic(t + '-c'); c.close()
