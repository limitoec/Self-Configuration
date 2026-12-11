#!/usr/bin/env bash
set -euo pipefail

EXIT_NODE="${1:-rack2}"

echo "==> Stopping sing-box.service..."
sudo systemctl stop sing-box.service || true

echo "==> Restoring Tailscale Exit Node ($EXIT_NODE)..."
sudo tailscale set --exit-node="$EXIT_NODE" --accept-dns=true

echo "==> Done. Current Tailscale status:"
tailscale status | head -n 10
