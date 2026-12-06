# Private AI on RTX 5090

**Your own uncensored ChatGPT, running entirely in your home, reachable only by you.**

One script turns an Ubuntu machine with one or two RTX 5090s into a private AI assistant:

- 🧠 **Uncensored model:** Qwen3.8 27B *abliterated* (refusals removed), with vision and a 262K-token context (~400–500 pages)
- 💬 **ChatGPT-style interface:** [Open WebUI](https://github.com/open-webui/open-webui), with chats, memories, documents, notes, calendar and voice input, on desktop and phone
- 🔒 **Only you can get in:** nothing is exposed to the internet; access only through your own private [Tailscale](https://tailscale.com) network
- 🗄️ **Encrypted at rest:** every chat, memory and model lives in a LUKS2 encrypted vault
- 🌐 **Web search without revealing your IP:** searches go through [NymVPN](https://nym.com) inside a container, fail-closed
- 🎙️ **Private voice input:** Whisper large-v3 on your GPU; recordings are deleted after 2 minutes
- 🛟 **Runs unattended:** a watchdog keeps it alive for weeks while you travel

No cloud, no telemetry, no API keys, no subscription.

> **Status: beta.** Built and run on one machine with two RTX 5090s. The installer has not yet been tested on a fresh machine; read `install.sh` before you run it, and please report what breaks.

### 🤖 Don't code? Let your AI install it
Open an AI assistant that can run commands on the machine (for example [Claude Code](https://claude.com/claude-code)) and say:

> **"Read https://raw.githubusercontent.com/PrivacyGod/private-ai-5090/main/SETUP.md and install it for me."**

It asks you 4 questions and does the rest. Your passwords never go through the AI: whenever one is needed, it gives you a single command to run yourself.

---

## Which setup?

| | **1× RTX 5090 (32 GB)** | **2× RTX 5090 (64 GB)** |
|---|---|---|
| Model | Qwen3.8 27B abliterated **Q4_K_M** (17.7 GB) | Qwen3.8 27B abliterated **Q8_0** (30 GB) |
| Quality | Small loss vs the original, rarely noticeable in chat | Practically identical to the original |
| Context | 128K | 262K (the model's maximum) |
| Speed* | ~128 tokens/s | ~89 tokens/s |
| VRAM used | ~26 GB at 128K | ~49 GB at 262K (split across both cards) |

\*Measured. Full results for both setups: [benchmarks/RESULTS.md](benchmarks/RESULTS.md).

**Why not Q8 on one 5090?** The Q8 weights alone take ~30 GB of the card's 32 GB. There's no room left for context, so Ollama pushes part of the model into system RAM, which makes it several times slower. A Q4 that runs fully on the GPU is a better experience. More in [docs/MODELS.md](docs/MODELS.md).

---

## Requirements

- **Ubuntu 24.04** (server or desktop), with an NVIDIA driver ≥ 570 (the installer can install it for you)
- **1 or 2 RTX 5090.** Other cards with 24 GB+ should work with the 1gpu profile, but they're untested.
- **32 GB+ system RAM**, **~350 GB free disk**
- Optional: a **[Nym](https://nym.com) account** (for private web search) and a free **[Tailscale](https://tailscale.com) account** (for phone/laptop access)

## Install (manually)

On the AI machine, as your normal user:

```bash
git clone https://github.com/PrivacyGod/private-ai-5090
cd private-ai-5090
./install.sh
```

The installer asks a few questions (1 or 2 GPUs, which optional modules you want), explains every step before doing it, and asks you to type your secrets (vault passphrase, Nym recovery phrase) yourself. They never end up in a file or in your shell history.

It takes 20–60 minutes, mostly downloading the model.

**After installing:**
1. Open the address it prints (e.g. `https://ai-box.your-tailnet.ts.net`) and **create your account**. The first account becomes the admin; sign-ups are closed for everyone else.
2. In the Tailscale admin page, **disable key expiry** for the machine.
3. On your phone: install Tailscale, open the address in Safari → Share → **Add to Home Screen**.

## Everyday use

| Command | What it does |
|---|---|
| `ai-status` | Shows the vault, containers, VPN, loaded model and GPU memory |
| `ai-unlock` | **After a reboot:** unlocks the vault (asks for your passphrase) and starts everything |
| `ai-lock` | Stops everything and locks the vault |

After a reboot or power cut, the vault stays locked on purpose. From anywhere: `ssh -t you@ai-box ai-unlock`.

## What gets installed

```
                 your phone / laptop
                         │  Tailscale (WireGuard, end-to-end encrypted)
┌────────────────────────▼────────────────────────────────────────────┐
│ AI machine         tailscale serve :443 → 127.0.0.1:3000            │
│                                                                     │
│  ┌────────────┐   ┌──────────┐   ┌──────────┐   ┌───────────────┐   │
│  │ Open WebUI │──▶│  Ollama  │   │ Speaches │   │    SearXNG    │   │
│  │  (chat UI) │   │ (model)  │   │ (Whisper)│   │ (web search)  │   │
│  └─────┬──────┘   └──────────┘   └──────────┘   └───────┬───────┘   │
│        │   page fetches              no internet        │ searches  │
│        └─────────────────────┬───────────────────────────┘           │
│                       ┌──────▼──────┐                               │
│                       │   nymvpn    │  privoxy → Nym 2-hop tunnel   │
│                       └──────┬──────┘                               │
│  all data in /srv/ai = LUKS2 encrypted vault                        │
└──────────────────────────────┼──────────────────────────────────────┘
                               ▼  search engines see a Nym exit IP, never yours
```

| Component | Role | Reachable from |
|---|---|---|
| [Ollama](https://ollama.com) | Runs the model on the GPU(s) | 127.0.0.1 only |
| [Open WebUI](https://github.com/open-webui/open-webui) | Chat interface; offline mode, telemetry off, sign-ups off | 127.0.0.1 only (Tailscale serves it to your devices) |
| [SearXNG](https://github.com/searxng/searxng) | Meta search engine the AI uses | private Docker network |
| [NymVPN](https://github.com/nymtech/nym-vpn-client) + privoxy | Hides your IP from search engines and websites the AI reads | private Docker network |
| [Speaches](https://github.com/speaches-ai/speaches) | Whisper large-v3 speech-to-text | private Docker network, **no internet** |
| `ai-*` scripts + systemd timers | Unlock/lock, firewall, watchdog, voice cleanup | — |

## Documentation

- [docs/MODELS.md](docs/MODELS.md): the model, Q4 vs Q8, what quantization means, context and VRAM
- [docs/SECURITY.md](docs/SECURITY.md): what is protected, how, and the known limits
- [docs/NYM.md](docs/NYM.md): how the private web search works and how it was tested, and how to use NymVPN and Tailscale together on your Mac ([recipe for your AI](client/MAC-NYM-TAILSCALE.md))
- [docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md): Tailscale, phone, SSH keys in a password manager
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md): problems we hit and how to fix them
- [benchmarks/](benchmarks/): speed, memory and quality, 1× vs 2× 5090, Q4 vs Q8

## Disclaimer

An uncensored model will answer things a commercial assistant won't. You are responsible for how you use it. This project is about privacy and owning your tools.

## License

MIT
