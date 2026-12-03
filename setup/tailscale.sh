#!/bin/bash
# HUMAN STEP: join this machine to your Tailscale network and share the chat page with your own devices only.
# It prints a login link: open it, sign in, approve the machine.
set -euo pipefail
command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --accept-dns=false --ssh=false
sudo ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH via Tailscale' >/dev/null
sudo ufw allow in on tailscale0 to any port 443 proto tcp comment 'Open WebUI via Tailscale' >/dev/null
echo "If a link appears below about HTTPS certificates, open it and enable HTTPS for your tailnet, then re-run this script."
sudo tailscale serve --bg --https=443 http://127.0.0.1:3000
DNS=$(tailscale status --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
echo "✓ Your private AI address: https://$DNS"
echo "  Next: in the Tailscale admin page, open this machine → Disable key expiry."
