#!/bin/bash
# macOS: use NymVPN and Tailscale at the same time.
#
# The NymVPN app's kill switch blocks the Tailscale app, so your AI is unreachable while Nym is on.
# This script adds a second, "userspace" Tailscale that runs INSIDE the Nym tunnel:
#   - it's a normal program (no system VPN), so its traffic goes through Nym like any other app
#   - SSH reaches your AI machine through it
#   - a small local relay lets your browser open the chat page through it
# Nothing is removed. The Tailscale app keeps working when Nym is off.
#
#   ./mac-nym-tailscale.sh              install
#   ./mac-nym-tailscale.sh uninstall    remove everything this script added
set -euo pipefail
[ "$(uname)" = Darwin ] || { echo "This script is for macOS."; exit 1; }

D=$HOME/.tailscale-nym
SOCK=$D/tailscaled.sock
LA=$HOME/Library/LaunchAgents
L1=com.private-ai.tailscale-nym
L2=com.private-ai.webui-forward
U=gui/$(id -u)
ts(){ "$(brew --prefix)/bin/tailscale" --socket="$SOCK" "$@"; }

if [ "${1:-}" = uninstall ]; then
  launchctl bootout "$U/$L1" 2>/dev/null || true
  launchctl bootout "$U/$L2" 2>/dev/null || true
  rm -f "$LA/$L1.plist" "$LA/$L2.plist"
  if grep -q "# private-ai nym relay" /etc/hosts; then
    echo "Removing the line this script added to /etc/hosts (asks for your Mac password)."
    sudo sed -i '' '/# private-ai nym relay/d' /etc/hosts
  fi
  echo "Removed. Also delete the extra device in the Tailscale admin page, remove the ProxyCommand line"
  echo "from ~/.ssh/config if you added it, and delete $D if you don't plan to reinstall."
  exit 0
fi

command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
python3 -c '' 2>/dev/null || { echo "python3 is missing. Run: xcode-select --install   (then run this script again)"; exit 1; }

echo "== 1/5 Installing the Tailscale command-line tools"
[ -x "$(brew --prefix)/bin/tailscaled" ] || brew install tailscale

echo "== 2/5 Starting a userspace Tailscale (starts by itself at every login)"
mkdir -p "$D" "$LA"; chmod 700 "$D"
plist(){ # plist <label> <log name> <program arguments...>
  local label=$1 log=$2; shift 2
  { echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo "<plist version=\"1.0\"><dict><key>Label</key><string>$label</string><key>ProgramArguments</key><array>"
    for a in "$@"; do echo "<string>$a</string>"; done
    echo "</array><key>RunAtLoad</key><true/><key>KeepAlive</key><true/>"
    echo "<key>StandardOutPath</key><string>$D/$log.log</string><key>StandardErrorPath</key><string>$D/$log.log</string></dict></plist>"
  } > "$LA/$label.plist"
  launchctl bootout "$U/$label" 2>/dev/null || true
  launchctl bootstrap "$U" "$LA/$label.plist"
}
plist $L1 tailscaled "$(brew --prefix)/bin/tailscaled" --tun=userspace-networking --socks5-server=127.0.0.1:1055 \
  --statedir="$D" --socket="$SOCK" --port=0
for i in $(seq 1 20); do [ -S "$SOCK" ] && ts status >/dev/null 2>&1 && break; ts status 2>&1 | grep -q "Logged out\|NeedsLogin" && break; sleep 1; done

echo "== 3/5 Logging in"
echo "A link appears below. Open it and log in with the SAME Tailscale account as your AI machine."
ts up --hostname="$(scutil --get LocalHostName 2>/dev/null || echo mac)-nym" --accept-dns=false

echo "== 4/5 Which machine is your AI?"
ts status | awk '$4=="linux"{print "   " $2 "   (" $1 ")"}'
read -rp "Type its name from the list above: " NAME
read -r IP FQDN < <(ts status --json | python3 -c '
import json, sys
name = sys.argv[1].lower()
for p in json.load(sys.stdin).get("Peer", {}).values():
    if p.get("HostName", "").lower() == name or p.get("DNSName", "").split(".")[0].lower() == name:
        print(p["TailscaleIPs"][0], p["DNSName"].rstrip(".")); break
' "$NAME") || true
[ -n "${IP:-}" ] || { echo "No machine called '$NAME' in your tailnet."; exit 1; }
ts ping -c 2 --timeout 10s "$IP" || { echo "Could not reach $NAME. Is it on?"; exit 1; }

echo "== 5/5 SSH helper and browser relay"
cat > "$D/ssh-proxy" <<'EOS'
#!/bin/bash
# ProxyCommand: reach the AI machine through the userspace Tailscale (works inside NymVPN).
# Falls back to a direct connection if that Tailscale isn't running.
T=$(command -v tailscale || echo /opt/homebrew/bin/tailscale); S=$HOME/.tailscale-nym/tailscaled.sock
if [ -S "$S" ] && "$T" --socket="$S" status >/dev/null 2>&1; then exec "$T" --socket="$S" nc "$1" "$2"; fi
exec nc "$1" "$2"
EOS
cat > "$D/webui-forward.py" <<'EOS'
#!/usr/bin/env python3
"""Relay port 443 on this Mac to the AI machine's chat page, through the userspace Tailscale SOCKS5 proxy."""
import asyncio, ipaddress, struct, sys
TARGET, PORT, SOCKS = sys.argv[1], 443, ("127.0.0.1", 1055)

async def pipe(r, w):
    try:
        while data := await r.read(65536):
            w.write(data); await w.drain()
    except Exception:
        pass
    finally:
        try: w.close()
        except Exception: pass

async def handle(cr, cw):
    # macOS only lets a normal user open port 443 on all addresses, so refuse anything that isn't this Mac itself.
    if cw.get_extra_info("peername")[0] not in ("127.0.0.1", "::1"):
        cw.close(); return
    try:
        sr, sw = await asyncio.wait_for(asyncio.open_connection(*SOCKS), 10)
        sw.write(b"\x05\x01\x00"); await sw.drain()
        await sr.readexactly(2)
        sw.write(b"\x05\x01\x00\x01" + ipaddress.ip_address(TARGET).packed + struct.pack(">H", PORT)); await sw.drain()
        if (await asyncio.wait_for(sr.readexactly(10), 30))[1] != 0:
            raise OSError("socks connect failed")
    except Exception:
        cw.close(); return
    await asyncio.gather(pipe(cr, sw), pipe(sr, cw))

async def main():
    async with await asyncio.start_server(handle, "0.0.0.0", 443) as srv:
        await srv.serve_forever()
asyncio.run(main())
EOS
chmod 700 "$D/ssh-proxy" "$D/webui-forward.py"
plist $L2 webui-forward "$(command -v python3)" "$D/webui-forward.py" "$IP"

echo "Pointing $FQDN at the local relay in /etc/hosts (asks for your Mac password)."
sudo sed -i '' "/[[:space:]]$FQDN/d" /etc/hosts
echo "127.0.0.1 $FQDN  # private-ai nym relay" | sudo tee -a /etc/hosts >/dev/null

cat <<EOT

Done. With NymVPN on:
  Chat page:  https://$FQDN
  SSH:        add this line under your AI machine's "Host" entry in ~/.ssh/config:
                  ProxyCommand ~/.tailscale-nym/ssh-proxy %h %p

Still to do by you: in the Tailscale admin page, turn off key expiry for the new "-nym" device,
or you'll have to log in again after 180 days.
EOT
