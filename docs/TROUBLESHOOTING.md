# Troubleshooting

Start with `ai-status`, and `journalctl -t ai-watchdog` for what the watchdog did.

## During installation

| Message | What it means | Fix |
|---|---|---|
| `Could not get lock /var/lib/dpkg/lock` | Ubuntu is installing updates in the background (common right after a fresh install) | Wait 5 minutes, run the installer again |
| `Permission denied` running `./install.sh` | The file lost its "executable" mark (e.g. downloaded as a zip) | Run `bash install.sh` instead |
| `permission denied ... docker.sock` | This user got Docker access during the install; it only applies after logging in again | Log out and back in (the `ai-*` commands also fall back to sudo meanwhile) |
| `sudo needs your password, which an AI can't type` | An AI tried to run the installer | Run the command the AI gives you in your own terminal |
| Blue screen **"Perform MOK management"** after reboot | Secure Boot is on, and the new NVIDIA driver must be approved once | Choose *Enroll MOK* → *Continue* → *Yes*, type the one-time password you chose during the driver install, then *Reboot* |
| `No working NVIDIA driver found` after the reboot | The MOK step was skipped, or the driver didn't build | Run `sudo ubuntu-drivers install` again and reboot, or turn Secure Boot off in the BIOS |
| `Not enough free space` (vault) | The disk is too small for the vault | Free up space, or set a smaller size: `VAULT_SIZE=150 ./setup/vault.sh` (minimum 100) |
| `checksum mismatch` (Nym) | The downloaded Nym package doesn't match Nym's published checksum | Don't bypass this. Retry later; if it persists, report it. |
| `The nymvpn container doesn't exist yet` | `nym-login.sh` was run before the installer reached the Nym step | Finish `install.sh` first, then run `./setup/nym-login.sh` |
| Tailscale prints a link about **HTTPS certificates** | HTTPS isn't enabled yet for your tailnet | Open the link, enable HTTPS, then run `./setup/tailscale.sh` again |
| `ai-lock` says the vault is **still OPEN** | Something is still using `/srv/ai` (e.g. a terminal inside that folder) | `sudo fuser -vm /srv/ai` shows what; close it and run `ai-lock` again |

## While running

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
- **Another VPN on the laptop** (NymVPN, Mullvad…) usually blocks Tailscale. On a Mac, have your AI follow `client/MAC-NYM-TAILSCALE.md` to use both together: see [NYM.md](NYM.md#nymvpn-on-your-mac--tailscale-at-the-same-time). Otherwise turn the VPN off while using the AI.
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
