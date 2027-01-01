. files/setup.sh; setup_kde; . files/fix.sh; fixclients; pip install -q --break-system-packages numpy pillow psutil grpcio-tools 2>&1 | tail -1
