#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_SRC="$REPO_DIR/sing-box/config.json"

if [[ ! -f "$CONFIG_SRC" ]]; then
  echo "Missing $CONFIG_SRC" >&2
  exit 1
fi

if grep -qE 'YOUR_DMIT_IP|YOUR_DMIT_SNELL_V6_PSK|YOUR_RACK2_IP|YOUR_RACK2_SNELL_V6_PSK' "$CONFIG_SRC"; then
  echo "Please fill in DMIT and rack2 server/port/psk in $CONFIG_SRC first." >&2
  exit 1
fi

echo "==> Validating sing-box config..."
sing-box check -c "$CONFIG_SRC"

echo "==> Installing /etc/sing-box/config.json and systemd DNS drop-in..."
sudo install -d -m 0755 /etc/sing-box /etc/systemd/system/sing-box.service.d
sudo install -o sing-box -g sing-box -m 0600 "$CONFIG_SRC" /etc/sing-box/config.json
sudo install -m 0644 "$REPO_DIR/systemd/sing-box-dns.conf" /etc/systemd/system/sing-box.service.d/10-dns.conf
sudo systemctl daemon-reload

echo "==> Disabling Tailscale Exit Node (keeping Tailscale mesh + split MagicDNS active)..."
sudo tailscale set --exit-node= --accept-dns=true

echo "==> Enabling and starting sing-box.service..."
sudo systemctl enable --now sing-box.service
sudo systemctl restart sing-box.service

sleep 2
echo "==> Service status:"
systemctl --no-pager --lines=10 status sing-box.service

echo ""
echo "==> Verifying connectivity..."
echo -n "Overseas IP (should be DMIT): "
curl -sS --max-time 8 https://api.ipify.org || echo "FAILED"
echo ""
echo -n "Domestic IP (should be local ISP): "
curl -sS --max-time 8 https://myip.ipip.net || echo "FAILED"
echo ""
echo "==> Tailscale status (mesh should stay connected):"
tailscale status | head -n 10
