# Private web search through NymVPN

When the AI searches the web or reads a page, the request leaves from a **Nym exit IP**, never from your home connection. Search engines can't link your questions to your address.

## How it works
1. **The `nymvpn` container** runs NymVPN's official Linux daemon (`nym-vpnd`), built from Nym's GitHub release packages, with checksums verified by the installer. The tunnel exists **only inside this container**. The rest of the machine (SSH, updates, model downloads) is unaffected.
2. **privoxy** inside the same container is a plain HTTP proxy on port 8118, reachable only on the private Docker network.
3. **SearXNG** sends every search to `http://nymvpn:8118`. **Open WebUI** uses the same proxy for fetching web pages (`HTTP(S)_PROXY`).
4. **Mode: Fast (2-hop WireGuard)**, set with `nym-vpnc tunnel set --two-hop on`. Searches take about 1 second.

## Fail-closed, two layers
1. **Host:** `ai-firewall` adds DOCKER-USER rules so Open WebUI (.11), SearXNG (.12) and Speaches (.14) can't reach anything outside `172.30.0.0/24`. Their only way out is the Nym container.
2. **Container:** an nftables rule (`start.sh`) rejects the proxy user's traffic on `eth0` unless it's for the private network. So the proxy can only use the Nym tunnel.

**Result:** if Nym disconnects, web search **stops working**. It never quietly falls back to your real IP. The watchdog reconnects Nym within 3 minutes.

## Verify it yourself
```bash
curl -s https://api.ipify.org; echo                                    # your home IP
docker exec nymvpn curl -s -x http://127.0.0.1:8118 https://api.ipify.org; echo   # what sites see
docker exec nymvpn nym-vpnc status                                     # State: Connected
```
Leak test: `docker exec nymvpn nym-vpnc disconnect`, then ask the AI to search. It should fail. Reconnect with `nym-vpnc connect`.

## Notes
- **Your Nym account:** the installer asks for your recovery phrase once. It's stored inside the vault (`/srv/ai/nymvpn/state`). The machine counts as one of your Nym devices. Anonymous network statistics are turned off.
- **Why not the full 5-hop mixnet?** We tested it as a SOCKS5 proxy: 40–60 s per search, and most search engines blocked it. 2-hop WireGuard is the practical choice for search.
- **Search engines:** DuckDuckGo and Qwant are disabled because they block most VPN exit IPs. Bing, Google, Wikipedia, Startpage and Mojeek work.
- **Updating Nym:** set `NYM_VERSION=<new version>` and re-run the installer (it rebuilds the image), or rebuild by hand from `nym/`.

## NymVPN on your Mac + Tailscale, at the same time
**The problem:** on macOS, the NymVPN app's kill switch blocks the Tailscale app. With Nym on, the chat page doesn't load and SSH hangs. Excluding Safari or Tailscale with split tunnelling doesn't fix it.

**The fix:** run a second Tailscale *inside* the Nym tunnel. Tailscale has a "userspace" mode: a normal program instead of a system VPN. Its traffic leaves through Nym like any other app's, so the kill switch has nothing to block.

**How to set it up:** there's a recipe written for an AI assistant. With NymVPN on, open your assistant on the Mac and say:

> "Read https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/client/MAC-NYM-TAILSCALE.md and set it up for me."

You can also follow [the recipe](../client/MAC-NYM-TAILSCALE.md) by hand. What it does (needs [Homebrew](https://brew.sh); asks for your Mac password once, for `/etc/hosts`):
1. Installs the Tailscale command-line tools and starts `tailscaled --tun=userspace-networking` at every login.
2. Shows a login link. Your Mac appears as a second device, named `<your-mac>-nym`.
3. **SSH:** creates a helper for `~/.ssh/config`: `ProxyCommand ~/.tailscale-nym/ssh-proxy %h %p`. It falls back to a direct connection when the userspace Tailscale isn't running.
4. **Browser:** starts a small relay on this Mac (port 443, accepts connections from the Mac itself only) and points your AI's `…ts.net` name at it in `/etc/hosts`. The address and the HTTPS certificate stay the same.

**What you get:** Nym stays on for everything. The local network sees only Nym traffic; your AI sees a normal Tailscale connection, still encrypted end to end. Expect about half a second of extra delay.

**Check it:** with Nym on, `curl -s https://api.ipify.org` shows a Nym IP while `ssh ai-box` and the chat page both work.

**Remove it:** see "To undo" at the end of the recipe.

Notes:
- The Tailscale app is untouched and still works when Nym is off.
- Turn off key expiry for the `-nym` device in the Tailscale admin page.
- Phones allow one VPN at a time, so this is for computers only. Tested on macOS; the same idea (userspace `tailscaled` plus a SOCKS proxy) works on Linux.
