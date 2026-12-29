# mouse2.py: where the pointer goes on each display, and where the host says it is
import act, message_pb2 as pb, sys
c = act.connect()
if c:
    c.send(pb.Message(misc=pb.Misc(option=pb.OptionMessage(show_remote_cursor=pb.OptionMessage.Yes)))); c.hold(3); ds = [(d.x, d.y, d.width, d.height, d.name, d.scale) for d in c.info.displays]; print('  displays', ds)
    for i, (x, y, w, h, *_ ) in enumerate(ds):
        n = len(c.data) if i != c.info.current_display else 0
        if i != c.info.current_display: c.send(pb.Message(misc=pb.Misc(switch_display=pb.SwitchDisplay(display=i))))
        c.hold(3)
        for fx, fy in ((0.1, 0.1), (0.5, 0.5), (0.9, 0.8)):
            X, Y = int(x + w * fx), int(y + h * fy); c.cursor = None; c.mouse(0, X, Y, 1.2)
            print('  display %d: sent %s, pointer at %s, host reports %s' % (i, (X, Y), act.box("xdotool getmouselocation").split(' screen')[0].strip(), c.cursor))
        c.pic('%s-d%d' % (sys.argv[1], i), n)
    # the local user moves the pointer: what is sent for drawing it on the controlling side
    for i, (x, y, w, h, *_ ) in enumerate(ds):
        X, Y = x + w // 3, y + h // 2; act.time.sleep(1.5); c.cursor = None; act.box('xdotool mousemove %d %d' % (X, Y)); c.hold(1.5); print('  moved on the host to', (X, Y), 'host reports', c.cursor)
    c.close()
