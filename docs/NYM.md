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

## NymVPN on your laptop + Tailscale
On macOS, the NymVPN app's kill switch blocks Tailscale traffic, so the AI page won't load while Nym is on. App-based split tunnelling (excluding Safari/Tailscale) didn't fix it in our tests. You don't need Nym on the laptop for the AI: Tailscale already encrypts laptop ↔ AI, and the AI's searches go through Nym on the server anyway. Turn the laptop VPN off while using the AI, or use your phone.
