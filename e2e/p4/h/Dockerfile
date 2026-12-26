FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl python3 python3-xlib procps iproute2 iputils-ping sudo \
 xvfb xclip x11-utils xdotool wmctrl openbox dbus-x11 imagemagick libgl1-mesa-dri libegl1 libgles2 \
 libgtk-3-0t64 libxcb-randr0 libxdo3 libxfixes3 libxcb-shape0 libxcb-xfixes0 libasound2t64 libva2 libva-drm2 libva-x11-2 libvdpau1 libpulse0 \
 libgstreamer-plugins-base1.0-0 gstreamer1.0-pipewire libxtst6 libxrandr2 libvpx9 libyuv0 libopus0 libaom3 libpam0g \
 && rm -rf /var/lib/apt/lists/*
