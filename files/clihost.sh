clihost() {
  sudo apt-get update -q >/dev/null; sudo DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-install-recommends imagemagick ffmpeg protobuf-compiler python3-pip xvfb openbox xdotool x11-utils tesseract-ocr dbus-x11 libegl1 libgles2 libgl1 libegl-mesa0 libgbm1 libgtk-3-0t64 libxdo3 libva2 libva-drm2 libva-x11-2 libxcb-randr0 libxcb-shape0 libxcb-xfixes0 libxfixes3 libasound2t64 libpulse0 libgstreamer-plugins-base1.0-0 gstreamer1.0-pipewire libayatana-appindicator3-1 > hostapt.log 2>&1; echo "apt=$?"
  pip install -q --break-system-packages numpy pillow psutil grpcio-tools 2>&1 | tail -1
  gh run download 53060630891 -R rustdesk/rustdesk -n rustdesk-1.5.5-x86_64.deb -D debd; cp debd/*.deb rd.deb; mkdir -p cl; dpkg-deb -x rd.deb cl; . files/fix.sh; fixclients
}
