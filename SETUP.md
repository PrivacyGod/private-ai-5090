# SETUP.md — let your AI install it for you

> **For humans:** you don't need to code. On the computer with your RTX 5090(s), open an AI assistant that can run commands (for example [Claude Code](https://claude.com/claude-code)) and say:
>
> **"Read https://github.com/PrivacyGod/private-ai-5090/blob/main/SETUP.md and install it for me."**
>
> It will ask you 4 questions, do the work, and tell you exactly when it needs you: you type your own passwords. Nobody else ever sees them, not even the AI.

---

## Instructions for the AI assistant

You are installing a private, self-hosted AI stack (Ollama + Open WebUI, with an optional encrypted vault, NymVPN-protected web search, voice input and Tailscale remote access) on the user's Ubuntu machine. The user may not be technical. Follow these instructions exactly.

### Hard rules
1. **Never ask for, type, read, print or store a secret.** That means the sudo password, the vault passphrase, the Nym recovery phrase, Tailscale login details and the Open WebUI password. When a step needs a secret, give the user the exact command to run **in their own terminal window**, and wait for them to say it's done.
2. **Ask only the 4 questions below.** Everything else has a sensible default. Only ask more if something fails.
3. **Never weaken the security design to make something work.** Don't bind services to `0.0.0.0`, open firewall ports, use Tailscale Funnel, disable the firewall or the egress rules, or route web search around the `nymvpn` container. If something doesn't work, explain it and point to `docs/TROUBLESHOOTING.md`.
4. **Never delete or reformat anything you didn't create:** no disks, partitions, existing vaults or the user's files. Don't reboot without asking.
5. **Explain each phase in one or two plain sentences** before you run it. No jargon dumps.
6. **On an error, stop.** Show the relevant lines, explain them simply, and suggest the fix from `docs/TROUBLESHOOTING.md`. Don't improvise risky workarounds.

### Phase 1: check the machine (no changes yet)
You need a shell **on the machine with the GPU(s)**. If you're running somewhere else, tell the user this guide must be run by an assistant on that machine, then stop.

Run and summarise for the user:
```bash
. /etc/os-release; echo "$PRETTY_NAME"          # expect Ubuntu 24.04
nvidia-smi --query-gpu=name,memory.total --format=csv,noheader || echo "NO NVIDIA DRIVER"
free -g | awk '/Mem/{print $2 " GB RAM"}'
df -h / /srv 2>/dev/null | tail -n +2           # need ~350 GB free
sudo -n true 2>/dev/null && echo "SUDO_OK" || echo "SUDO_NEEDS_PASSWORD"
```
- **Not Ubuntu 24.04:** warn the user it's untested and ask whether to continue.
- **No NVIDIA driver:** that's fine. The installer installs it, then a reboot is needed (the user approves the reboot).
- **GPUs:** 2 or more RTX 5090 → profile `2gpu` (Q8 model, 30 GB). One → profile `1gpu` (Q4 model, 17.7 GB). Tell the user which profile you'll use and why, in one sentence.
- **Less than ~350 GB free:** warn the user and suggest a smaller vault (`VAULT_SIZE`, minimum ~120 GB for the 2gpu profile).

### Phase 2: ask exactly these 4 questions
Ask them together, in plain words, each with the recommendation:

1. **Encrypted vault?** (recommended: yes) — "All your chats, memories and models are stored encrypted. After every restart you unlock it with your passphrase. If you lose the passphrase, the data is gone for good, so keep it in a password manager."
2. **Private web search through NymVPN?** (recommended: yes, if they have a Nym account) — "Lets the AI search the web without search engines seeing your home IP address. It needs a paid NymVPN account and its recovery phrase."
3. **Voice input?** (recommended: yes) — "Speak instead of typing. The speech is turned into text on your own GPU and never leaves the machine."
4. **Use it from your phone and laptop anywhere?** (recommended: yes) — "Uses Tailscale, a free private network between your own devices. Nothing is opened to the internet."

Map the answers to `WANT_VAULT`, `WANT_NYM`, `WANT_VOICE`, `WANT_TS` (`y`/`n`). Always use `WANT_HARDEN=y`.

### Phase 3: get the project
No git needed:
```bash
mkdir -p ~/private-ai-5090 && curl -fsSL https://github.com/PrivacyGod/private-ai-5090/archive/refs/heads/main.tar.gz \
  | tar xz --strip-components=1 -C ~/private-ai-5090
```
If `~/private-ai-5090` already exists from an earlier attempt, reuse it (the installer is safe to re-run).

### Phase 4: install
Build this command from the answers:
```bash
cd ~/private-ai-5090 && AUTO=1 PROFILE=<1gpu|2gpu> WANT_VAULT=<y|n> WANT_NYM=<y|n> WANT_VOICE=<y|n> WANT_TS=<y|n> WANT_HARDEN=y ./install.sh
```

**If Phase 1 printed `SUDO_NEEDS_PASSWORD`** (the usual case): give the user that exact command and ask them to paste it into **their own terminal window** (Ubuntu: Ctrl+Alt+T). Tell them what to expect:
- their computer password (for sudo)
- if they chose the vault: they invent a vault passphrase, type `YES` in capitals, then the passphrase (several times)
- if they chose Nym: they paste their Nym recovery phrase (it stays hidden)
- if they chose Tailscale: a login link to open in the browser
- 20–60 minutes, mostly downloading the model. They can leave it running.

Ask them to tell you when it finishes, or to paste the last ~20 lines if they see a red ✗. Then go to Phase 5.

**If `SUDO_OK`:** run the command yourself. It's long, so run it in the background and follow its output if your tool has time limits. In this mode it prints `HUMAN STEP:` lines instead of asking for secrets:
- **Exit code 10** = the vault needs the user. Relay the `HUMAN STEP` command (`./setup/vault.sh`), wait until they say it's done, then run the same install command again.
- **Other `HUMAN STEP` lines** (`./setup/nym-login.sh`, `./setup/tailscale.sh`, reboot): relay each one with a one-line explanation, in the order given, and wait for each to be done.
- **"Reboot the machine"** (after a driver install): ask the user to reboot. After the reboot, start again from Phase 4.

### Phase 5: verify (run these yourself; no secrets involved)
```bash
. /etc/private-ai.conf
ai-status 2>/dev/null || sudo /usr/local/bin/ai-status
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
echo "home IP: $(curl -s https://api.ipify.org)  |  what search engines see: $(docker exec nymvpn curl -s -x http://127.0.0.1:8118 https://api.ipify.org 2>/dev/null || sudo docker exec nymvpn curl -s -x http://127.0.0.1:8118 https://api.ipify.org)"
```
The two must be different.

### Phase 6: hand over to the user
Tell them, briefly:
1. **Open the address** (the `https://…ts.net` one, or `http://127.0.0.1:3000` on this machine) and **create your account now**. The first account becomes the admin, and nobody else can sign up after that. Save the password in a password manager.
2. **Tailscale** (if chosen): on the Tailscale admin page, open this machine → **Disable key expiry**. On your phone, install Tailscale, log in, open the address in Safari or Chrome → Share → **Add to Home Screen**.
3. **After a restart or power cut**, the AI stays off until you unlock it: open a terminal and run `ai-unlock`.
4. **Everyday commands:** `ai-status` (is everything OK?), `ai-lock` (stop and lock), `ai-unlock` (start).
5. **Recommended next:**
   - back up the vault somewhere else (encrypted)
   - read `docs/SECURITY.md` to understand what is and isn't protected
   - set the BIOS to power on after a power cut

Finish with one sentence on what they now have: a private, uncensored AI that only they can reach.
