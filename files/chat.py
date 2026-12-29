# chat.py: the connection manager window after a login, and after a chat message
import act, message_pb2 as pb, sys, time
c = act.connect(); t0 = time.time()
def state(tag):
    print('  %4.1f s %s:' % (time.time() - t0, tag), act.box('for w in $(xdotool search --name "RustDesk$" 2>/dev/null); do echo "$(xdotool getwindowname $w) $(xwininfo -id $w | grep -E "Map State|geometry" | tr -s " " | tr "\\n" " ") $(xprop -id $w WM_STATE | grep "window state") $(xprop -id $w _NET_WM_STATE)"; done').strip().replace('\n', ' | ')[:300])
if c:
    for i in range(3): c.hold(1.2); state('after login')
    c.hold(5); state('after login')
    c.send(pb.Message(misc=pb.Misc(chat_message=pb.ChatMessage(text='hello from the other side')))); c.hold(3); state('after a chat message'); act.box('touch /tmp/chatshot'); c.hold(9); state('after a chat message')
    c.close()
