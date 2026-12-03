#!/bin/bash
# HUMAN STEP: log the nymvpn container into your Nym account and connect.
# Your recovery phrase is typed here, hidden, and stored only inside the encrypted vault.
set -euo pipefail
D="sudo docker"; docker ps >/dev/null 2>&1 && D=docker
$D inspect nymvpn >/dev/null 2>&1 || { echo "✗ The nymvpn container doesn't exist yet. Run ./install.sh first."; exit 1; }
echo "Paste your Nym recovery phrase (it won't show), then press Enter."
echo "(To paste in a terminal: Ctrl+Shift+V on Ubuntu, Cmd+V on a Mac. Never plain Ctrl+V.)"
read -rsp "Nym recovery phrase: " PHRASE; echo
$D exec nymvpn nym-vpnc account set "$PHRASE" >/dev/null; unset PHRASE
$D exec nymvpn nym-vpnc tunnel set --two-hop on >/dev/null
$D exec nymvpn nym-vpnc lan set allow >/dev/null
$D exec nymvpn nym-vpnc network-stats set --enabled off >/dev/null 2>&1 || true
$D exec nymvpn nym-vpnc connect >/dev/null 2>&1 || true
for i in $(seq 1 45); do $D exec nymvpn nym-vpnc status 2>/dev/null | grep -q "^State: Connected" && break; sleep 2; done
if $D exec nymvpn nym-vpnc status 2>/dev/null | grep -q "^State: Connected"; then
  echo "✓ Nym connected."
  echo "  Your home IP:            $(curl -s -m 10 https://api.ipify.org || echo ?)"
  echo "  What search engines see: $($D exec nymvpn curl -s -m 20 -x http://127.0.0.1:8118 https://api.ipify.org || echo ?)"
else
  echo "! Logged in, but not connected yet. Check in a minute: docker exec nymvpn nym-vpnc status"
fi
