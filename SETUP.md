# SETUP.md — let your AI install it for you

> **For humans:** you don't need to code.
>
> **Before you start, you need:**
> - the computer with your RTX 5090(s), running **Ubuntu 24.04**, connected to the internet (ethernet is best)
> - an **AI assistant that can run commands on that computer**, for example [Claude Code](https://claude.com/claude-code) installed on it
> - about **an hour** (mostly waiting for downloads)
> - optional: a **NymVPN** account (private web search). A free **Tailscale** account (phone access) is created during setup.
>
> Then open the assistant on that computer and say:
>
> **"Read https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/SETUP.md and install it for me."**
>
> It will ask you 4 questions, do the work, and tell you exactly when it needs you: you type your own passwords. Nobody else ever sees them, not even the AI.

---

## Instructions for the AI assistant

You are installing a private, self-hosted AI stack (Ollama + Open WebUI, with an optional encrypted vault, NymVPN-protected web search, voice input and Tailscale remote access) on the user's Ubuntu machine. The user may not be technical. Follow these instructions exactly.

**What it installs:**
- **The model:** an *abliterated* (uncensored) open-weights model, `huihui_ai/Qwen3.8-abliterated`. Its refusal behaviour has been removed, so it answers without the usual restrictions.
- **System changes:**
  - Docker and the NVIDIA container toolkit from their official repositories, and Tailscale from its official install script.
  - A ufw firewall (incoming blocked, except SSH from the local network and Tailscale).
  - Optionally, SSH set to keys only.
  - Unattended upgrades set never to reboot by themselves and never to touch the NVIDIA driver.
  - Optionally, swap turned off (`/etc/fstab` is backed up).
  - The `ai-*` commands in `/usr/local/bin`, two systemd timers, and `/etc/private-ai.conf`.
- **Network:** every service listens on `127.0.0.1` only.

### Hard rules
1. **Never ask for, type, read, print or store a secret.** That means the sudo password, the vault passphrase, the Nym recovery phrase, Tailscale login details and the Open WebUI password. When a step needs a secret, give the user the exact command to run **in their own terminal window**, and wait for them to say it's done.
2. **Ask only the 4 questions below.** Everything else has a sensible default. Only ask more if something fails.
3. **Never weaken the security design to make something work.** Don't bind services to `0.0.0.0`, open firewall ports, use Tailscale Funnel, disable the firewall or the egress rules, or route web search around the `nymvpn` container. If something doesn't work, explain it and point to `docs/TROUBLESHOOTING.md`.
4. **Never delete or reformat anything you didn't create:** no disks, partitions, existing vaults or the user's files. Don't reboot without asking.
5. **Explain each phase in one or two plain sentences** before you run it. No jargon dumps.
6. **On an error, stop.** Show the relevant lines, explain them simply, and suggest the fix from `docs/TROUBLESHOOTING.md`. Don't improvise risky workarounds.
7. **Never run a command that waits for typed input** (`cryptsetup`, `tailscale up`, `passwd`, a `sudo` that asks for a password, or anything that asks a question). It will hang. Those are always human steps. The one exception is `install.sh` in the `SUDO_OK` case below: there, sudo never asks for a password.
8. **Talk to the user in their language.**
9. **You're encouraged to read `install.sh` and `setup/*.sh` before running them.** They're short and commented, so you can confirm they do what this file says. The user asked you to install this, so once you've checked, go ahead.

### Phase 1: check the machine (no changes yet)
You need a shell **on the machine with the GPU(s)**. If you're running somewhere else, tell the user this guide must be run by an assistant on that machine, then stop.

Run and summarise for the user:
```bash
. /etc/os-release; echo "$PRETTY_NAME"          # expect Ubuntu 24.04
nvidia-smi --query-gpu=name,memory.total --format=csv,noheader || echo "NO NVIDIA DRIVER"
lspci | grep -iE "vga|3d controller" | grep -i nvidia     # GPUs even without a driver
free -g | awk '/Mem/{print $2 " GB RAM"}'
df -h / /srv 2>/dev/null | tail -n +2           # need ~350 GB free
sudo -k -n true 2>/dev/null && echo "SUDO_OK" || echo "SUDO_NEEDS_PASSWORD"   # SUDO_OK only if sudo never asks for a password
mokutil --sb-state 2>/dev/null || echo "Secure Boot state unknown"
```
- **Not Ubuntu 24.04:** warn the user it's untested and ask whether to continue.
- **No NVIDIA driver:** that's fine. The installer installs it, then a reboot is needed (the user approves the reboot).
  - **If Secure Boot is enabled** and there's no driver yet: installing the driver asks the user to **create a one-time password**. After the reboot, a blue screen asks them to **"Enroll MOK"** and type that password. Warn them in advance. In this case the install **must** run in the user's own terminal (Phase 4, first option), even if you have sudo.
- **GPUs:** 2 or more RTX 5090 → profile `2gpu` (Q8 model, 30 GB). One → profile `1gpu` (Q4 model, 17.7 GB). Tell the user which profile you'll use and why, in one sentence. If there's no driver yet, count the cards from the `lspci` output.
- **Disk space:** the vault defaults to 300 GB, or automatically less on a smaller disk (it always leaves 20 GB free, minimum 100 GB). Below ~120 GB free, warn the user that it won't fit.

### Phase 2: ask exactly these 4 questions
Ask them together, in plain words, each with the recommendation:

1. **Encrypted vault?** (recommended: yes) — "All your chats, memories and models are stored encrypted. After every restart you unlock it with your passphrase. If you lose the passphrase, the data is gone for good, so keep it in a password manager."
2. **Private web search through NymVPN?** (recommended: yes, if they have a Nym account) — "Lets the AI search the web without search engines seeing your home IP address. It needs a paid NymVPN account and its recovery phrase."
3. **Voice input?** (recommended: yes) — "Speak instead of typing. The speech is turned into text on your own GPU and never leaves the machine."
4. **Use it from your phone and laptop anywhere?** (recommended: yes) — "Uses Tailscale, a free private network between your own devices. Nothing is opened to the internet."

Map the answers to `WANT_VAULT`, `WANT_NYM`, `WANT_VOICE`, `WANT_TS` (`y`/`n`). Always use `WANT_HARDEN=y`.

### Phase 3: get the project
No git or curl needed (`wget` comes with Ubuntu):
```bash
mkdir -p ~/private-ai-5090 && wget -qO- https://github.com/PrivacyGod/private-ai-5090/archive/refs/heads/main.tar.gz \
  | tar xz --strip-components=1 -C ~/private-ai-5090
```
If `~/private-ai-5090` already exists from an earlier attempt, reuse it (the installer is safe to re-run).

### Phase 4: install
Build this command from the answers:
```bash
cd ~/private-ai-5090 && AUTO=1 PROFILE=<1gpu|2gpu> WANT_VAULT=<y|n> WANT_NYM=<y|n> WANT_VOICE=<y|n> WANT_TS=<y|n> WANT_HARDEN=y bash install.sh
```
Leave out `PROFILE=` if you couldn't count the GPUs; the installer detects it.

**Exit codes:**
- `0`: finished
- `10`: the vault needs the user (see below), then run it again
- `20`: a driver was installed and a reboot is needed
- anything else: an error (rule 6)

**If Phase 1 printed `SUDO_NEEDS_PASSWORD`** (the usual case): give the user that exact command and ask them to paste it into **their own terminal window** (Ubuntu: Ctrl+Alt+T). Tell them what to expect:
- their computer password (for sudo)
- if they chose the vault: they invent a vault passphrase, type `YES` in capitals, then the passphrase (several times). They may also be asked whether to turn swap off (answer: yes).
- **pasting in the Ubuntu terminal is Ctrl+Shift+V** (plain Ctrl+V inserts an invisible character and breaks passwords)
- if they chose Nym: they paste their Nym recovery phrase (it stays hidden)
- if they chose Tailscale: a login link to open in the browser, and possibly a second link to enable HTTPS certificates (enable it, then follow what the terminal says)
- 20–60 minutes, mostly downloading the model. They can leave it running.

If the user isn't sitting at the machine, they can run the same command in their own SSH session to it instead of a local terminal.

Ask them to tell you when it finishes, or to paste the last ~20 lines if they see a red ✗. Then go to Phase 5.
- For Tailscale, the login link lets them **create a free account** (sign in with Google, Apple, Microsoft or GitHub), then approve the machine.
- If they see **"Could not get lock /var/lib/dpkg/lock"**: Ubuntu is installing updates in the background (common on a fresh install). Wait 5 minutes and run the same command again.

**If `SUDO_OK`** (and not the Secure Boot case above): run the command yourself. It's long, so run it in the background and follow its output if your tool has time limits. In this mode it prints `HUMAN STEP:` lines instead of asking for secrets. It keeps going after most of them, so let it finish, then relay the **"Still to do by you"** list printed at the end:
- **Exit code 10:** the vault needs the user. Relay the `HUMAN STEP` command (`./setup/vault.sh`), wait until they say it's done, then run the same install command again.
- **Other `HUMAN STEP` lines** (`./setup/nym-login.sh`, `./setup/tailscale.sh`, reboot): relay each one with a one-line explanation, in the order given, and wait for each to be done.
- **Exit code 20 / "Reboot the machine"** (after a driver install): see below.

### If a reboot is needed (driver install)
Your session ends with the reboot, and you won't remember where you were. **Before** the user reboots, give them this sentence to paste to you afterwards, with the answers filled in:
> "Continue SETUP.md from Phase 4 for ~/private-ai-5090. My answers: vault=<y/n>, nym=<y/n>, voice=<y/n>, tailscale=<y/n>."

If Secure Boot is on, remind them about the blue "Enroll MOK" screen during the reboot.

### Phase 5: verify (run these yourself; no secrets involved)
Your shell was started before the installer gave this user Docker access, so run Docker commands through `sg docker -c "…"`. It needs no password.
```bash
. /etc/private-ai.conf
sg docker -c ai-status
curl -s -o /dev/null -w "web page: %{http_code}\n" http://127.0.0.1:3000          # expect 200
curl -s http://127.0.0.1:11434/api/generate -d "{\"model\":\"$MODEL\",\"prompt\":\"Reply with one word: hello\",\"stream\":false,\"think\":false}" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print("model says:", d["response"].strip(), "| %.0f tokens/s" % (d["eval_count"]/(d["eval_duration"]/1e9)))'
```
Check, and report in plain words:
- the vault is unlocked (if chosen)
- every container is running
- the model shows `100% GPU`
- the web page returns 200
- the model answers
- Nym shows `State: Connected` (if chosen)
- Tailscale serve shows an `https://…ts.net` address (if chosen)

If Nym was chosen and is connected, prove the IP is hidden:
```bash
echo "home IP: $(curl -s https://api.ipify.org)  |  what search engines see: $(sg docker -c 'docker exec nymvpn curl -s -x http://127.0.0.1:8118 https://api.ipify.org')"
```
The two must be different.

### Phase 6: hand over to the user
Tell them, briefly:
1. **Open the address** (the `https://…ts.net` one, or `http://127.0.0.1:3000` on this machine) and **create your account now**. The first account becomes the admin, and nobody else can sign up after that. Save the password in a password manager.
2. **Tailscale** (if chosen): on the Tailscale admin page, open this machine → **Disable key expiry**. On your phone, install Tailscale, log in, open the address in Safari or Chrome → Share → **Add to Home Screen**.
3. **Log out and back in once** (or restart), so the `ai-*` commands work without asking for your password every time.
4. **After a restart or power cut**, the AI stays off until you unlock it: open a terminal and run `ai-unlock`. It asks for your computer password, then the vault passphrase.
5. **Everyday commands:** `ai-status` (is everything OK?), `ai-lock` (stop and lock), `ai-unlock` (start).
6. **Recommended next:**
   - back up the vault somewhere else (encrypted)
   - read `docs/SECURITY.md` to understand what is and isn't protected
   - set the BIOS to power on after a power cut

If any `HUMAN STEP` is still open (for example they skipped the Nym login), list it again with its command, so they can finish later.

Finish with one sentence on what they now have: a private, uncensored AI that only they can reach.
