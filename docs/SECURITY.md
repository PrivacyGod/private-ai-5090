# Security and privacy

## Threat model
**Protected against:**
- **Anyone on the internet:** nothing listens on a public address. Even the AI web page is only served inside your Tailscale network.
- **Other devices on your home network:** the firewall blocks everything except SSH from the LAN, and SSH accepts keys only.
- **Hotel, café or work Wi‑Fi:** your devices reach the AI through Tailscale (WireGuard). The Wi‑Fi sees encrypted traffic to Tailscale, not what you ask or what the AI answers.
- **Search engines and websites the AI reads:** they see a Nym exit IP, never your home IP.
- **Theft of the machine or its disk:** all AI data is in a LUKS2 vault. Powered off or after a reboot, it's unreadable without your passphrase.
- **Telemetry:** Open WebUI runs in offline mode with telemetry off. Voice input has no internet access at all.

**Not protected against (be honest with yourself):**
- **Someone with root on the machine while the vault is unlocked.** They can read everything, so guard your SSH keys.
- **Your own devices being compromised.** If your phone or laptop is hacked, the attacker sees what you see.
- **The operating system disk is not encrypted** (only the AI data). Secure Boot is up to you.
- **Tailscale (the company)** knows which of your devices are online and when they connect. It can't see the content.

## What the installer does
| Measure | Why |
|---|---|
| Services bound to `127.0.0.1` | Never reachable from your network directly |
| `tailscale serve` (not Funnel) | The web page is visible only to your own tailnet devices, over HTTPS |
| ufw: deny incoming; SSH from LAN + `tailscale0`; 443 on `tailscale0` | No open ports for anyone else |
| SSH: keys only, no root, `AllowUsers <you>` | Passwords can't be guessed if there are none |
| LUKS2 vault at `/srv/ai`; mount point `chattr +i` | Data encrypted at rest; nothing can land unencrypted in the folder while it's locked |
| Swap off (optional) | Unencrypted swap could leak chat text to disk |
| Egress firewall (`ai-firewall`, DOCKER-USER chain) | Open WebUI, SearXNG and Speaches can't reach the internet directly. Only the Nym container can. |
| nft lock inside the Nym container | Even the proxy can't bypass the tunnel. If Nym drops, searches fail instead of leaking. |
| Voice recordings deleted after 2 min | Open WebUI keeps them by default |
| Sign-ups off | Nobody else can make an account, even inside your tailnet |
| No automatic reboots, NVIDIA driver excluded from auto-updates | Keeps it up while you're away (see TROUBLESHOOTING) |

## Recommended extras
- **Keep your SSH key in a password manager with biometrics** (1Password, Bitwarden or Secretive). Every SSH login then needs your fingerprint or Face ID, and the private key never sits in a file. See [REMOTE-ACCESS.md](REMOTE-ACCESS.md).
- **Tailnet Lock**, and remove old devices from your tailnet.
- **Back up the vault**, encrypted, somewhere else. A dead SSD otherwise means losing every chat and memory.
- **Ollama still has internet access** (to download models). If you want, block it with `iptables -I DOCKER-USER -s 172.30.0.10 ! -d 172.30.0.0/24 -j DROP` and remove the rule only when you pull a model.
