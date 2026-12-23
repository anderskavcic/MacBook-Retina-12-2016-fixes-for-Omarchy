#!/bin/bash
#
# Apply MacBook9,1 snappiness & battery optimizations on Omarchy 4.6.2+:
#   1. Switch zram0 compression from zstd to lower-latency lzo-rle (next reboot)
#   2. Make FaceTime HD camera (facetimehd) on-demand via `macbook91-camera`
#   3. Disable unused CUPS and Avahi services (leaves Tailscale & 1Password untouched)
#   4. Disable AT-SPI accessibility bridge for next login (~/.config/uwsm/env.d/)

set -euo pipefail

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

echo "==> Installing lzo-rle zram override..."
sudo install -Dm644 "$repo_dir/conf/96-macbook91-zram.conf" \
  /etc/systemd/zram-generator.conf.d/96-macbook91-zram.conf

echo "==> Installing on-demand FaceTime HD camera config & helper..."
sudo install -Dm644 "$repo_dir/conf/macbook91-facetimehd-ondemand.conf" \
  /etc/modprobe.d/macbook91-facetimehd-ondemand.conf
sudo install -Dm755 "$repo_dir/tools/macbook91-camera" \
  /usr/local/bin/macbook91-camera
/usr/local/bin/macbook91-camera off

echo "==> Disabling unused CUPS and Avahi services..."
sudo systemctl disable --now cups.socket cups.service avahi-daemon.socket avahi-daemon.service 2>/dev/null || true

echo "==> Disabling AT-SPI accessibility bridge for next login..."
mkdir -p "$HOME/.config/uwsm/env.d"
printf 'export NO_AT_BRIDGE=1\n' >"$HOME/.config/uwsm/env.d/20-macbook91-perf"
chmod 0644 "$HOME/.config/uwsm/env.d/20-macbook91-perf"

echo
echo "Done! Summary:"
/usr/local/bin/macbook91-camera status
echo "Note: lzo-rle zram and NO_AT_BRIDGE=1 take effect on next reboot."
