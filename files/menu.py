import sys
exec(open("files/drv.py").read().split('if __name__ == "__main__":')[0])
def key(*k): run(["env", "DISPLAY=:1", "xdotool", "key"] + list(k))
def typ(t): run(["env", "DISPLAY=:1", "xdotool", "type", "--delay", "60", t])
