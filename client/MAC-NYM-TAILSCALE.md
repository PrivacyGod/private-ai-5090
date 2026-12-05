# Use NymVPN and Tailscale together on a Mac: a recipe for your AI

> **For humans:** NymVPN's kill switch blocks the Tailscale app, so with Nym on you can't reach your AI machine. This recipe fixes that without turning Nym off.
>
> **You need:** a Mac with NymVPN and [Homebrew](https://brew.sh), your AI machine already set up with Tailscale, and an AI assistant that can run commands on the Mac (for example [Claude Code](https://claude.com/claude-code)).
>
> Turn NymVPN **on**, open the assistant on your Mac and say:
>
> **"Read https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/client/MAC-NYM-TAILSCALE.md and set it up for me."**
>
> It needs you twice: to log in to Tailscale in your browser, and to type your Mac password once in your own terminal.

---

## Instructions for the AI assistant

**Goal:** the user's Mac reaches their AI machine over Tailscale while NymVPN stays connected.

**Why it's broken:** the Tailscale app is a system VPN that sends its packets around other VPNs, straight out of the Wi‑Fi. NymVPN's kill switch drops them. Split tunnelling in the Nym app doesn't help.

**The fix:** run a second Tailscale in *userspace* mode. It's an ordinary program with no system VPN, so its traffic leaves through the Nym tunnel like any other app's. SSH and the browser then reach the AI machine through that program.

### Rules
1. **Never ask for, type or store a secret:** not the Mac password, not Tailscale login details. Those are human steps.
2. **Don't touch the NymVPN app, its kill switch, the system firewall (pf), or the Tailscale app.** Nothing is removed or disabled.
3. **Never run a command that waits for typed input** (a `sudo` that asks for a password, a login prompt). Give the user the exact command for their own terminal and wait.
4. **Check each step before the next.** On an error, stop and explain it simply.
5. Adapt paths if needed (Homebrew is `/opt/homebrew` on Apple silicon, `/usr/local` on Intel). Below, `TS` means `"$(brew --prefix)/bin/tailscale" --socket="$HOME/.tailscale-nym/tailscaled.sock"`.

### Step 1: check (no changes)
- `uname` is `Darwin`; `brew` and `python3` exist. If `python3` is missing, the human step is `xcode-select --install`.
- NymVPN is connected: `curl -s -m 15 https://api.ipify.org` works. Remember this IP for the final check.
- Ask the user **one question**: "What is your AI machine called in Tailscale?" (the name in their Tailscale device list).

### Step 2: install and start the userspace Tailscale
1. `brew install tailscale` (command-line tools only; this doesn't replace the app).
2. `mkdir -p ~/.tailscale-nym && chmod 700 ~/.tailscale-nym`
3. Create the LaunchAgent `~/Library/LaunchAgents/com.private-ai.tailscale-nym.plist` with `RunAtLoad` and `KeepAlive` true, logs to `~/.tailscale-nym/tailscaled.log`, and these program arguments (absolute paths, no `~`):
   ```
   <brew prefix>/bin/tailscaled
   --tun=userspace-networking
   --socks5-server=127.0.0.1:1055
   --statedir=<home>/.tailscale-nym
   --socket=<home>/.tailscale-nym/tailscaled.sock
   --port=0
   ```
   Also set the environment variable `TS_DEBUG_MTU=1200` in the LaunchAgent (`EnvironmentVariables`). Tailscale's normal packet size doesn't fit inside the Nym tunnel; without this, small requests work but the browser's larger ones stall, and the chat page opens but shows "is not valid JSON" instead of answers.
4. Load it: `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.private-ai.tailscale-nym.plist`
5. **Check:** after a few seconds `TS status` answers (it says "Logged out").

### Step 3: log in (human step)
1. Start the login in the background so it can't hang you:
   `(TS up --hostname="$(scutil --get LocalHostName)-nym" --accept-dns=false >/dev/null 2>&1 &)`
2. `TS status` now prints `Log in at: https://login.tailscale.com/...`. Give the user that link: "Open it and log in with the same Tailscale account as your AI machine."
3. **Check** when they say it's done: `TS status` lists their devices. Find the AI machine by the name they gave and note its Tailscale IP (`100.x.y.z`) and its full name (`TS status --json`, field `DNSName`, ends in `.ts.net`).
4. **Check:** `TS ping -c 2 <ip>` gets a `pong`. If the first try times out, try again.

### Step 4: SSH
1. Download the helper and make it executable:
   `curl -fsSL -o ~/.tailscale-nym/ssh-proxy https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/client/ssh-proxy && chmod 700 ~/.tailscale-nym/ssh-proxy`
   Read it first: it uses the userspace Tailscale when it's running and falls back to a direct connection when it isn't.
2. In `~/.ssh/config` (back it up first), under the user's `Host` entry for the AI machine, add:
   `ProxyCommand ~/.tailscale-nym/ssh-proxy %h %p`
   If there's no entry yet, create one as described in `docs/REMOTE-ACCESS.md`. `HostName` must be the Tailscale IP.
3. **Check:** `ssh <host> true` works with NymVPN on. If the key lives in a password manager, the user gets a fingerprint prompt: tell them to expect it.

### Step 5: the chat page in the browser
Browsers can't use the userspace Tailscale directly, so a small relay on the Mac forwards port 443 to the AI machine. The address and its HTTPS certificate stay the same.
1. Download the relay: `curl -fsSL -o ~/.tailscale-nym/webui-forward.py https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/client/webui-forward.py`
   Read it first. It listens on port 443 and **refuses every connection that doesn't come from the Mac itself**. (macOS only lets a normal user open port 443 on all addresses, so the check is done in the program.)
2. Create and load a second LaunchAgent, `com.private-ai.webui-forward`, with program arguments `<path to python3>`, `<home>/.tailscale-nym/webui-forward.py`, `<Tailscale IP of the AI machine>`, and logs to `~/.tailscale-nym/webui-forward.log`.
3. **Check:** `curl -s -o /dev/null -w '%{http_code}' --resolve <full name>:443:127.0.0.1 https://<full name>/` returns `200`. (`502` means the path works but the chat page on the AI machine is stopped.)
4. **Human step** (their own terminal; asks for the Mac password). Give them this one line with the real name filled in:
   `echo "127.0.0.1 <full name>  # private-ai nym relay" | sudo tee -a /etc/hosts`
   If `/etc/hosts` already has a line for that name, tell them to remove the old one first.
5. **Check:** `curl -s -o /dev/null -w '%{http_code}' https://<full name>/` returns `200`.
6. **Check with the user:** they reload the chat page and send a message. If the page opens but the answer is an error such as "is not valid JSON", confirm `grep TS_DEBUG_MTU ~/.tailscale-nym/tailscaled.log` shows the setting from step 2 was applied.

### Step 6: final check and handover
- `curl -s https://api.ipify.org` still shows the Nym IP from step 1: nothing bypasses the VPN.
- Tell the user, in plain words:
  - With NymVPN on, the chat page and SSH now work. Expect about half a second of extra delay.
  - Their Mac shows up twice in Tailscale; the new one ends in `-nym`. They should **turn off key expiry** for it in the Tailscale admin page, or log in again after 180 days.
  - The Tailscale app is untouched. Phones can only run one VPN, so this is for computers.
  - Everything added lives in `~/.tailscale-nym/`, two files in `~/Library/LaunchAgents/`, one line in `/etc/hosts` and one line in `~/.ssh/config`.

### To undo
```bash
launchctl bootout gui/$(id -u)/com.private-ai.tailscale-nym
launchctl bootout gui/$(id -u)/com.private-ai.webui-forward
rm ~/Library/LaunchAgents/com.private-ai.tailscale-nym.plist ~/Library/LaunchAgents/com.private-ai.webui-forward.plist
```
Then remove the `ProxyCommand` line from `~/.ssh/config`. Human steps: `sudo sed -i '' '/# private-ai nym relay/d' /etc/hosts`, and delete the `-nym` device in the Tailscale admin page.
