setup_kde() { # RS/RK: rendezvous server and key of the guest
  host https://dl.fedoraproject.org/pub/fedora/linux/releases/45/Cloud/x86_64/images/Fedora-Cloud-Base-Generic-45-1.4.x86_64.qcow2
  vmsh <<'X'
for i in 1 2; do dnf -y install --skip-unavailable --setopt=install_weak_deps=False sddm sddm-wayland-plasma plasma-workspace plasma-desktop plasma-workspace-wayland kwin konsole xdg-desktop-portal-kde pipewire pipewire-pulseaudio wireplumber mesa-dri-drivers mesa-libEGL mesa-libGLES gdb systemd-coredump procps-ng iproute psmisc fuse3 xorg-x11-server-Xwayland google-noto-sans-fonts dejavu-sans-fonts > /tmp/dnf.log 2>&1; echo dnf=$?; done; tail -3 /tmp/dnf.log
rpm -q sddm plasma-workspace kwin mesa-dri-drivers; systemctl enable sddm || systemctl enable plasmalogin; systemctl set-default graphical.target; systemctl disable --now firewalld 2>/dev/null; true
X
  vmcp rd.rpm root@$G:/root/; tar cf ov.tar -C cl usr/share/rustdesk; vmcp ov.tar root@$G:/root/
  vm 'dnf -y install /root/rd.rpm > /tmp/rd.log 2>&1; echo rustdesk=$?; tar xf /root/ov.tar -C /; restorecon -R /usr/share/rustdesk; cmp <(tar xOf /root/ov.tar usr/share/rustdesk/lib/librustdesk.so) /usr/share/rustdesk/lib/librustdesk.so && echo "same library as the deb"; systemctl enable --now rustdesk; systemctl is-active rustdesk'
  vmreboot 45; rdopts; vmreboot 45; state; shot greeter1
}
setup_pop() {
  host https://cloud-images.ubuntu.com/releases/noble/release/ubuntu-24.04-server-cloudimg-amd64.img
  vmcp files/pop.asc root@$G:/etc/apt/keyrings/pop.asc
  vmsh <<'X'
printf 'Types: deb\nURIs: https://apt.pop-os.org/release\nSuites: noble\nComponents: main\nSigned-By: /etc/apt/keyrings/pop.asc\n' > /etc/apt/sources.list.d/pop.sources
printf 'Package: *\nPin: release o=pop-os-release\nPin-Priority: 1001\n' > /etc/apt/preferences.d/pop
export DEBIAN_FRONTEND=noninteractive; apt-get update 2>&1 | tail -3
for i in 1 2; do apt-get install -yq cosmic-session cosmic-greeter greetd libgl1-mesa-dri libegl-mesa0 pipewire wireplumber systemd-coredump gdb cosmic-term psmisc > /tmp/apt.log 2>&1; echo apt=$?; done; tail -3 /tmp/apt.log
dpkg -l cosmic-comp cosmic-greeter cosmic-session greetd libegl-mesa0 | awk '/^ii/{print $2,$3}'
X
  vmcp rd.deb root@$G:/root/; vm 'DEBIAN_FRONTEND=noninteractive apt-get install -yq /root/rd.deb > /tmp/rd.log 2>&1; echo rustdesk=$?; systemctl set-default graphical.target'
  vmreboot 45; rdopts; vmreboot 45; state; shot greeter1
}
server() { # hbbs and hbbr on the runner; sets RS, RK
  mkdir -p srv; cd srv; curl -fsSLo s.zip https://github.com/rustdesk/rustdesk-server/releases/download/1.1.16/rustdesk-server-linux-amd64.zip
  echo "0565c41affe6c3f409b0bddfaf5a24ccbf3f64f5f8e3fec250b69a0d5f6bdbcf  s.zip" | sha256sum -c; unzip -qo s.zip; B=$(dirname $(find . -name hbbs | head -1)); chmod +x $B/*
  (setsid $B/hbbs -r 10.77.0.1:21117 > hbbs.log 2>&1 &); sleep 2; (setsid $B/hbbr > hbbr.log 2>&1 &); sleep 2; ss -ltnp | grep -c "2111[5-9]"; cd ..
  export RS=10.77.0.1 RK=$(cat srv/id_ed25519.pub); echo "RS=$RS RK=$RK" > rs.env
}
