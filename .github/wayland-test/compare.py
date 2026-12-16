import os, signal, json, time, subprocess as sp, socket, secrets, hashlib
from pathlib import Path
from PIL import Image
from message_pb2 import Message
root=Path(os.environ['RUNNER_TEMP'])
out=Path('evidence')
cfg=Path(os.environ['XDG_CONFIG_HOME'])/'rustdesk'
pw=secrets.token_hex(16)
(cfg/'RustDesk.toml').write_text("password = '"+pw+"'\n")
(cfg/'RustDesk2.toml').write_text("rendezvous_server = '127.0.0.1:21116'\n[options]\ndirect-server = 'Y'\ncustom-rendezvous-server = '127.0.0.1'\nverification-method = 'use-permanent-password'\n")
def run(kind, flag, name, **env):
    return sp.Popen([root/kind/'rustdesk',flag],stdout=(out/(name+'.log')).open('w'),stderr=sp.STDOUT,start_new_session=True,env=dict(os.environ,**env))
def stop(p):
    try: os.killpg(p.pid,signal.SIGTERM)
    except ProcessLookupError: pass
    try: p.wait(timeout=2)
    except sp.TimeoutExpired:
        os.killpg(p.pid,signal.SIGKILL)
        p.wait()
    time.sleep(.6)
def windows(p):
    tree=json.loads(sp.check_output(['swaymsg','-t','get_tree','-r']))
    def visit(n):
        if n.get('pid')==p.pid and n.get('visible'): yield n
        for c in n['nodes']+n['floating_nodes']: yield from visit(c)
    return list(visit(tree))
def wait_for(fn,timeout=12):
    t=time.monotonic()
    while time.monotonic()-t<timeout:
        if fn(): return True
        time.sleep(.25)
    return False
def gui(kind,name,shell,**env):
    p=run(kind,'--no-server',name,**env)
    try:
        log=out/(name+'.log')
        wait_for(lambda: 'launch args:' in log.read_text(errors='replace') or 'Failed to initialize GLArea' in log.read_text(errors='replace') or p.poll()!=None)
        time.sleep(3)
        ws=windows(p)
        sp.run(['grim',str(out/(name+'.png'))],check=True)
        im=Image.open(out/(name+'.png')).convert('RGB')
        txt=log.read_text(errors='replace')
        boot='launch args:' in txt
        err='No available configurations for the given pixel format' in txt
        colors=len(set(im.getdata()))
        print(name,'alive',p.poll()==None,'visible shells',[w.get('shell') for w in ws],'Dart',boot,'GL format failure',err,'colors',colors,'config queries',txt.count('EGL test:'))
        assert p.poll()==None
        if shell:
            assert any(w.get('shell')==shell for w in ws) and boot and not err and colors>100
        else:
            assert err and not boot
    finally: stop(p)
def read_msg(f):
    h=f.read(1)
    assert h,'closed stream'
    length=int.from_bytes(h+f.read(h[0]&3),'little')>>2
    assert length < 1024*1024
    return Message.FromString(f.read(length))
def connect():
    s=socket.create_connection(('127.0.0.1',21118),timeout=12)
    f=s.makefile('rb')
    m=read_msg(f)
    while not m.HasField('hash'): m=read_msg(f)
    salt=m.hash.salt.encode()
    digest=hashlib.sha256(pw.encode()+salt).digest()
    login=Message()
    lr=login.login_request
    lr.username='127.0.0.1'
    lr.my_id='local-qa'
    lr.my_name='Local test'
    lr.my_platform='Linux'
    lr.version='1.5.5'
    lr.session_id=secrets.randbits(32)
    lr.password=hashlib.sha256(digest+m.hash.challenge.encode()).digest()
    lr.file_transfer.SetInParent()
    packet=login.SerializeToString()
    s.sendall(((len(packet)<<2)|1).to_bytes(2,'little')+packet)
    result=read_msg(f)
    while not result.HasField('login_response'): result=read_msg(f)
    assert result.login_response.HasField('peer_info'),'local login failed'
    f.close()
    return s
def cms():
    return [p for p in Path('/proc').glob('[0-9]*/cmdline') if p.exists() and b'--cm' in p.read_bytes().split(b'\0') and b'/rustdesk\0' in p.read_bytes()]
def cm_ipc():
    return any('ipc_cm' in row and 'LISTEN' in row for row in sp.check_output(['ss','-xln'],text=True).splitlines())
def reconnect(kind,rounds):
    p=run(kind,'--server',kind+'-server')
    try:
        assert wait_for(lambda: ':21118' in sp.check_output(['ss','-lnt'],text=True),30),'no server'
        for i in range(rounds):
            with connect() as s:
                if kind=='before':
                    time.sleep(7)
                else:
                    assert wait_for(cm_ipc,10),'no CM IPC'
                    time.sleep(1)
                count=len(cms())
                print(kind,'loopback file connection',i+1,'accepted, live CM count',count,'CM IPC listener',cm_ipc())
                sp.run(['grim',str(out/(kind+'-cm'+str(i)+'.png'))],check=True)
                if kind=='before': assert count==i+1 and not cm_ipc()
                else: assert count==1 and cm_ipc()
            time.sleep(1)
    finally:
        stop(p)
        time.sleep(1)
        assert len(cms())==0
try:
    gui('before','before',None)
    gui('after','after','xwayland')
    gui('normal','native','xdg_shell')
    gui('after','forced-wayland',None,GDK_BACKEND='wayland')
    gui('after','forced-x11','xwayland',GDK_BACKEND='x11')
    reconnect('before',2)
    reconnect('after',3)
finally:
    for i,path in enumerate(Path.home().rglob('*.log')):
        (out/('rd'+str(i)+'.log')).write_bytes(path.read_bytes())

