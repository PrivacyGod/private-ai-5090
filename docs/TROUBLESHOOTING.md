# Troubleshooting

Start with `ai-status`, and `journalctl -t ai-watchdog` for what the watchdog did.

### GPU containers fail: `nvml error: driver/library version mismatch`
An automatic update installed new NVIDIA driver files while the old driver was still loaded. Every GPU container that restarts after that fails, and the watchdog can't fix it. The installer now excludes the driver from automatic updates, but if it happens:
```bash
sudo touch /run/ai-locked
docker stop open-webui speaches ollama
sudo systemctl stop nvidia-persistenced
sudo rmmod nvidia_uvm nvidia_drm nvidia_modeset nvidia
sudo modprobe -a nvidia nvidia_uvm nvidia_modeset nvidia_drm
sudo systemctl start nvidia-persistenced
sudo rm /run/ai-locked && ai-unlock
```
Or simply reboot, then `ai-unlock`.

### The page doesn't load on my laptop
- Is Tailscale connected? Is the machine online in the Tailscale app?
- **Another VPN on the laptop** (NymVPN, Mullvad…) usually blocks Tailscale. Turn it off. See [NYM.md](NYM.md#nymvpn-on-your-laptop--tailscale).
- "DNS address could not be found": the other VPN replaced your DNS. Workaround: add `100.x.y.z your-machine.your-tailnet.ts.net` to `/etc/hosts`.

### "Model does not support chat"
You picked the embedding model (`qwen3-embedding:4b`). Pick the Qwen3.8 model, and hide the embedding one in Admin → Settings → Models.

### Web search returns nothing
`docker exec nymvpn nym-vpnc status` should say Connected. If you've enabled DuckDuckGo or Qwant in `settings.yml`, turn them off again: they block VPN IPs.

### Wrong password, even though it's right
- In a Linux terminal on a Mac, **Ctrl+V inserts an invisible character**. Paste with Cmd+V.
- Phone autofill may have saved an old password, or one with a leading space. Keep one clean entry in your password manager.

### First answer is slow
The first request after loading takes 10–20 s while the GPU warms up. After that, the first word comes in ~0.1 s. The model stays loaded (`OLLAMA_KEEP_ALIVE=-1`).

### Model downloads are very slow
Model files are 18–55 GB. Over Wi‑Fi this can take hours; use ethernet if you can.

### Open WebUI settings don't change after editing the environment
Open WebUI saves its settings in its database on first start. After that, change them in **Admin → Settings**, or set `ENABLE_PERSISTENT_CONFIG=false`.
