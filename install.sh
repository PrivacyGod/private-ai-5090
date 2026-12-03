#!/bin/bash
# Private AI on RTX 5090 — installer
# https://github.com/PrivacyGod/private-ai-5090
#
# Installs a private, uncensored ChatGPT-style assistant on Ubuntu 24.04:
#   Ollama (model server) + Open WebUI (chat interface), and optionally:
#   encrypted vault, private web search through NymVPN, voice input (Whisper), Tailscale remote access.
#
# Run as your normal user (not root), on the machine with the GPU(s):
#   git clone https://github.com/PrivacyGod/private-ai-5090 && cd private-ai-5090 && ./install.sh
#
# Every step explains what it does before doing it. Re-running is safe: containers are recreated,
# existing data and models are kept.

set -euo pipefail
cd "$(dirname "$0")"
REPO_DIR=$(pwd)

NYM_VERSION=${NYM_VERSION:-2026.16.0}
NET=homeai
SUBNET=172.30.0.0/24

# ---------- helpers ----------
bold(){ printf '\n\033[1m%s\033[0m\n' "$*"; }
say(){ printf '  %s\n' "$*"; }
warn(){ printf '\033[33m  ! %s\033[0m\n' "$*"; }
die(){ printf '\033[31m  ✗ %s\033[0m\n' "$*"; exit 1; }
ok(){ printf '\033[32m  ✓ %s\033[0m\n' "$*"; }
ask(){ # ask "question" default -> echoes answer
  local a; read -rp "  $1 [$2]: " a; echo "${a:-$2}"; }
yes_no(){ # yes_no "question" y|n -> returns 0 for yes
  local a; a=$(ask "$1 (y/n)" "$2"); [[ "$a" =~ ^[Yy] ]]; }
step(){ bold "== Step $1: $2"; shift 2; for l in "$@"; do say "$l"; done; }
ctr(){ # ctr name [docker run args...]: (re)create a container on the private network
  local name=$1; shift
  sudo docker rm -f "$name" >/dev/null 2>&1 || true
  sudo docker run -d --name "$name" --restart no --network "$NET" "$@" >/dev/null
  ok "container $name running"; }

# ---------- preflight ----------
bold "Private AI on RTX 5090 — installer"
[ "$EUID" -eq 0 ] && die "Run as your normal user (the script uses sudo when needed), not as root."
. /etc/os-release
[ "${ID:-}" = ubuntu ] || warn "Tested on Ubuntu 24.04 only. You're on ${PRETTY_NAME:-unknown}."
sudo -v || die "This user needs sudo rights."

if ! command -v nvidia-smi >/dev/null || ! nvidia-smi >/dev/null 2>&1; then
  warn "No working NVIDIA driver found."
  say "RTX 50-series cards need the open driver, version 570 or newer."
  if yes_no "Install the recommended driver now? (you'll need to reboot and run this script again)" y; then
    sudo apt-get update && sudo apt-get install -y ubuntu-drivers-common
    sudo ubuntu-drivers install
    ok "Driver installed. Reboot (sudo reboot), then run ./install.sh again."
  fi
  exit 1
fi

GPUS=$(nvidia-smi --query-gpu=name --format=csv,noheader | wc -l)
VRAM=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | awk '{s+=$1} END {print int(s/1024)}')
ok "Found $GPUS GPU(s), ${VRAM} GB VRAM in total:"
nvidia-smi --query-gpu=index,name,memory.total --format=csv,noheader | sed 's/^/      /'

# ---------- choices ----------
bold "== Choose your setup"
DEFAULT_PROFILE=1gpu; [ "$GPUS" -ge 2 ] && [ "$VRAM" -ge 60 ] && DEFAULT_PROFILE=2gpu
say "1gpu = one RTX 5090 (32 GB): Qwen3.8 27B abliterated, Q4  (17.7 GB, fast, small quality loss)"
say "2gpu = two RTX 5090 (64 GB): Qwen3.8 27B abliterated, Q8  (30 GB, near-original quality)"
PROFILE=$(ask "Profile (1gpu/2gpu)" "$DEFAULT_PROFILE")
[[ "$PROFILE" =~ ^(1gpu|2gpu)$ ]] || die "Profile must be 1gpu or 2gpu."

say ""
say "Optional modules (recommended: all yes):"
VAULT=n; yes_no "Encrypted vault for all AI data (chats, memories, models)?" y && VAULT=y
NYM=n;   yes_no "Private web search through NymVPN? (needs a Nym account + its recovery phrase)" y && NYM=y
VOICE=n; yes_no "Voice input (Whisper large-v3 on the GPU, audio never leaves the machine)?" y && VOICE=y
TS=n;    yes_no "Tailscale, to use it from your phone/laptop anywhere?" y && TS=y
HARDEN=n; yes_no "Harden the machine (firewall, SSH keys only, no auto reboots, no driver auto-updates)?" y && HARDEN=y

if [ "$PROFILE" = 2gpu ]; then
  MODEL=huihui_ai/Qwen3.8-abliterated:27b-q8_0; CONTEXT=262144; WHISPER_COMPUTE=float16
else
  MODEL=huihui_ai/Qwen3.8-abliterated:27b
  # Q4 at the full 262K context uses ~28 GB. With Whisper on the same card, use 128K to leave room.
  if [ "$VOICE" = y ]; then CONTEXT=131072; WHISPER_COMPUTE=int8_float16; else CONTEXT=262144; WHISPER_COMPUTE=float16; fi
fi
MODEL=${MODEL_OVERRIDE:-$MODEL}; CONTEXT=${CONTEXT_OVERRIDE:-$CONTEXT}
EMBED_MODEL=qwen3-embedding:4b
WHISPER_MODEL=Systran/faster-whisper-large-v3
DATA=/srv/ai
VAULT_IMG=/srv/ai-vault.img

bold "== Summary"
say "Model:    $MODEL  (context $CONTEXT tokens)"
say "Vault:    $VAULT   Nym search: $NYM   Voice: $VOICE   Tailscale: $TS   Hardening: $HARDEN"
yes_no "Start the installation?" y || exit 0

# ---------- 1. packages ----------
step 1 "System packages, Docker and the NVIDIA container toolkit" \
  "Docker runs each piece in its own container. The NVIDIA toolkit lets containers use the GPUs."
sudo apt-get update -q
sudo apt-get install -y -q docker.io cryptsetup ufw curl ca-certificates gnupg python3 openssl iptables
if ! dpkg -s nvidia-container-toolkit >/dev/null 2>&1; then
  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
    | sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
    | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
    | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null
  sudo apt-get update -q && sudo apt-get install -y -q nvidia-container-toolkit
fi
sudo nvidia-ctk runtime configure --runtime=docker >/dev/null
sudo systemctl restart docker
sudo usermod -aG docker "$USER"
sudo docker run --rm --gpus all ubuntu:24.04 nvidia-smi -L >/dev/null && ok "containers can see the GPUs"

# ---------- 2. hardening ----------
if [ "$HARDEN" = y ]; then
  step 2 "Hardening" \
    "- No automatic reboots: a reboot would lock the vault and take the AI offline while you're away." \
    "- NVIDIA driver excluded from automatic updates: an update while the old driver is loaded breaks every GPU container until reboot." \
    "- Firewall: block all incoming connections except SSH from your home network (and Tailscale)."
  echo 'Unattended-Upgrade::Automatic-Reboot "false";' | sudo tee /etc/apt/apt.conf.d/52-no-auto-reboot >/dev/null
  printf '%s\n' 'Unattended-Upgrade::Package-Blacklist {' '    "nvidia-";' '    "libnvidia-";' '};' \
    | sudo tee /etc/apt/apt.conf.d/53-no-nvidia-auto-upgrade >/dev/null
  ok "no auto reboots, no driver auto-updates (security updates still install)"

  IFACE=$(ip route show default | awk '{print $5; exit}')
  CIDR=$(ip -o -f inet addr show "$IFACE" | awk '{print $4; exit}')
  LAN=$(python3 -c "import ipaddress,sys;print(ipaddress.ip_interface(sys.argv[1]).network)" "$CIDR")
  sudo ufw default deny incoming >/dev/null
  sudo ufw default allow outgoing >/dev/null
  sudo ufw allow from "$LAN" to any port 22 proto tcp comment 'SSH from home LAN' >/dev/null
  if [ -n "${SSH_CLIENT:-}" ]; then   # never lock out the session running this script
    sudo ufw allow from "${SSH_CLIENT%% *}" to any port 22 proto tcp comment 'SSH from installer session' >/dev/null
  fi
  sudo ufw --force enable >/dev/null
  ok "firewall on: SSH allowed from $LAN only"

  if [ -s "$HOME/.ssh/authorized_keys" ]; then
    say "SSH: password login and root login will be turned off. Only SSH keys for user '$USER' will work."
    if yes_no "Make sure your key login works BEFORE saying yes. Apply?" y; then
      printf '%s\n' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PermitRootLogin no' \
        'PubkeyAuthentication yes' "AllowUsers $USER" | sudo tee /etc/ssh/sshd_config.d/00-hardening.conf >/dev/null
      sudo sshd -t && sudo systemctl reload ssh && ok "SSH: keys only"
    fi
  else
    warn "No SSH key in ~/.ssh/authorized_keys, so SSH stays as it is. See docs/REMOTE-ACCESS.md to add one (e.g. stored in 1Password)."
  fi
fi

# ---------- 3. vault ----------
if [ "$VAULT" = y ] && [ ! -e "$VAULT_IMG" ]; then
  FREE=$(df --output=avail -BG /srv | tail -1 | tr -dc 0-9)
  step 3 "Encrypted vault" \
    "All AI data goes into an encrypted file (LUKS2). Without your passphrase it's unreadable," \
    "even if someone takes the disk. After every reboot you unlock it with: ai-unlock" \
    "Free space on /srv: ${FREE} GB. Models need ~20-35 GB each; chats are small."
  SIZE=$(ask "Vault size in GB" 300)
  [ "$SIZE" -lt "$FREE" ] || die "Not enough free space."
  sudo fallocate -l "${SIZE}G" "$VAULT_IMG"
  sudo chmod 600 "$VAULT_IMG"
  say "Now choose the vault passphrase. Use a long one and store it in your password manager."
  say "Type YES (capitals) when asked, then the passphrase twice. Paste with Cmd+V / Ctrl+Shift+V, never Ctrl+V."
  sudo cryptsetup luksFormat --type luks2 "$VAULT_IMG"
  sudo cryptsetup open "$VAULT_IMG" aivault
  sudo mkfs.ext4 -q -L aivault /dev/mapper/aivault
  sudo mkdir -p "$DATA"
  sudo chattr +i "$DATA"   # while locked, nothing can be written to the bare folder by mistake
  sudo mount /dev/mapper/aivault "$DATA"
  ok "vault created and unlocked at $DATA"
  if swapon --show | grep -q .; then
    say "Swap is on. Swap is not encrypted, so chat text in memory could end up on disk in clear."
    if yes_no "Turn swap off? (fine with 32 GB+ RAM)" y; then
      sudo swapoff -a
      sudo sed -i.bak '/\sswap\s/ s/^#*/#/' /etc/fstab
      ok "swap off"
    fi
  fi
elif [ "$VAULT" = y ]; then
  if ! mountpoint -q "$DATA"; then
    say "Vault exists. Unlock it:"
    [ -e /dev/mapper/aivault ] || sudo cryptsetup open "$VAULT_IMG" aivault
    sudo mount /dev/mapper/aivault "$DATA"
  fi
  ok "vault unlocked at $DATA"
else
  sudo mkdir -p "$DATA"
  warn "No vault: AI data in $DATA is NOT encrypted."
fi

# ---------- config + scripts ----------
yn(){ [ "$1" = y ] && echo yes || echo no; }
sudo tee /etc/private-ai.conf >/dev/null <<EOF
# Written by install.sh — see private-ai.conf.example for explanations
PROFILE=$PROFILE
DATA=$DATA
VAULT=$(yn $VAULT)
VAULT_IMG=$VAULT_IMG
NYM=$(yn $NYM)
VOICE=$(yn $VOICE)
TAILSCALE=$(yn $TS)
MODEL=$MODEL
CONTEXT=$CONTEXT
EMBED_MODEL=$EMBED_MODEL
WHISPER_MODEL=$WHISPER_MODEL
WHISPER_COMPUTE=$WHISPER_COMPUTE
EOF
sudo install -m 755 bin/ai-* /usr/local/bin/
sudo docker network inspect "$NET" >/dev/null 2>&1 || sudo docker network create --subnet "$SUBNET" "$NET" >/dev/null
ok "private Docker network $NET ($SUBNET)"

# ---------- 4. ollama ----------
step 4 "Ollama (runs the model) and the model download" \
  "Listens only on 127.0.0.1, never on your network. The model stays loaded in GPU memory." \
  "Download: ~$([ "$PROFILE" = 2gpu ] && echo 30 || echo 18) GB for the chat model + 2.5 GB for document search."
sudo mkdir -p "$DATA/ollama"
ctr ollama --gpus all --ip 172.30.0.10 -v "$DATA/ollama:/root/.ollama" -p 127.0.0.1:11434:11434 \
  -e OLLAMA_KEEP_ALIVE=-1 -e OLLAMA_CONTEXT_LENGTH="$CONTEXT" -e OLLAMA_MAX_LOADED_MODELS=3 \
  -e OLLAMA_FLASH_ATTENTION=1 ollama/ollama:latest
sleep 3
sudo docker exec ollama ollama pull "$MODEL"
sudo docker exec ollama ollama pull "$EMBED_MODEL"
ok "models downloaded"

# ---------- 5. voice ----------
if [ "$VOICE" = y ]; then
  step 5 "Voice input (Speaches + Whisper large-v3)" \
    "Downloads the Whisper model once (~3 GB). After that the container is cut off from the internet," \
    "so your recordings can't leave the machine."
  sudo mkdir -p "$DATA/speaches/hf" && sudo chown -R 1000:1000 "$DATA/speaches"
  ctr speaches --gpus all --ip 172.30.0.14 -v "$DATA/speaches/hf:/home/ubuntu/.cache/huggingface/hub" \
    -e STT_MODEL_TTL=-1 -e WHISPER__TTL=-1 -e WHISPER__COMPUTE_TYPE="$WHISPER_COMPUTE" \
    ghcr.io/speaches-ai/speaches:latest-cuda
  for i in $(seq 1 30); do sudo docker exec speaches curl -sf http://localhost:8000/health >/dev/null 2>&1 && break; sleep 3; done
  sudo docker exec speaches curl -s -m 1800 -X POST "http://localhost:8000/v1/models/$WHISPER_MODEL" >/dev/null
  ok "Whisper model downloaded"
fi

# From here on, Open WebUI / SearXNG / Speaches can only reach the private network.
sudo /usr/local/bin/ai-firewall
ok "egress firewall on: only the nymvpn container can reach the internet for searches"

# ---------- 6. nym ----------
if [ "$NYM" = y ]; then
  step 6 "NymVPN container (hides your home IP from search engines)" \
    "Downloads NymVPN $NYM_VERSION from Nym's official GitHub releases and checks the files against" \
    "Nym's published checksums. The VPN runs only inside this container; the rest of the machine is unaffected."
  BUILD=$(mktemp -d)
  cp nym/Dockerfile nym/start.sh nym/privoxy.conf "$BUILD/"
  B=https://github.com/nymtech/nym-vpn-client/releases/download/nym-vpn-v$NYM_VERSION
  curl -fsSL -o "$BUILD/checksums.txt" "$B/checksums.txt"
  for p in nym-vpnd nym-vpnc; do
    f=${p}_${NYM_VERSION}_amd64.deb
    curl -fsSL -o "$BUILD/$f" "$B/$f"
    want=$(grep -F "$f" "$BUILD/checksums.txt" | awk '{print $1}' | head -1)
    got=$(sha256sum "$BUILD/$f" | awk '{print $1}')
    [ -n "$want" ] && [ "$want" = "$got" ] || die "checksum mismatch for $f, stopping."
  done
  ok "Nym packages verified"
  sudo docker build -q -t "local/nymvpn:$NYM_VERSION" "$BUILD" >/dev/null
  rm -rf "$BUILD"
  sudo mkdir -p "$DATA/nymvpn/state" "$DATA/nymvpn/etc"
  ctr nymvpn --ip 172.30.0.13 --cap-add NET_ADMIN --device /dev/net/tun \
    -v "$DATA/nymvpn/state:/var/lib/nym-vpnd" -v "$DATA/nymvpn/etc:/etc/nym" "local/nymvpn:$NYM_VERSION"
  for i in $(seq 1 30); do sudo docker exec nymvpn nym-vpnc status >/dev/null 2>&1 && break; sleep 2; done

  if yes_no "Log in to your Nym account now? (n if this machine is already logged in from an earlier run)" y; then
    say "Paste your Nym recovery phrase below (it won't show)."
    say "It's stored only inside the vault. Use Cmd+V / Ctrl+Shift+V to paste."
    read -rsp "  Nym recovery phrase: " PHRASE; echo
    sudo docker exec nymvpn nym-vpnc account set "$PHRASE" >/dev/null; unset PHRASE
  fi
  sudo docker exec nymvpn nym-vpnc tunnel set --two-hop on >/dev/null   # "Fast" mode: 2-hop WireGuard
  sudo docker exec nymvpn nym-vpnc lan set allow >/dev/null            # let the AI containers reach the proxy
  sudo docker exec nymvpn nym-vpnc network-stats set --enabled off >/dev/null 2>&1 || true
  sudo docker exec nymvpn nym-vpnc connect >/dev/null 2>&1 || true
  for i in $(seq 1 45); do sudo docker exec nymvpn nym-vpnc status 2>/dev/null | grep -q "^State: Connected" && break; sleep 2; done
  if sudo docker exec nymvpn nym-vpnc status 2>/dev/null | grep -q "^State: Connected"; then
    HOME_IP=$(curl -s -m 10 https://api.ipify.org || echo "?")
    EXIT_IP=$(sudo docker exec nymvpn curl -s -m 20 -x http://127.0.0.1:8118 https://api.ipify.org || echo "?")
    ok "Nym connected. Your home IP: $HOME_IP — what search engines see: $EXIT_IP"
  else
    warn "Nym didn't connect yet. Check later with: docker exec nymvpn nym-vpnc status"
  fi

  step 7 "SearXNG (private search engine for the AI)"
  sudo mkdir -p "$DATA/searxng"
  sed "s/__SECRET__/$(openssl rand -hex 32)/" searxng/settings.yml.template | sudo tee "$DATA/searxng/settings.yml" >/dev/null
  ctr searxng --ip 172.30.0.12 -v "$DATA/searxng:/etc/searxng" -p 127.0.0.1:8888:8080 searxng/searxng:latest
fi

# ---------- 8. open webui ----------
step 8 "Open WebUI (the chat interface)" \
  "Offline mode, telemetry off, sign-ups off (the first account you create becomes the admin)."
sudo mkdir -p "$DATA/open-webui"
WEBUI_ENV=(-e OLLAMA_BASE_URL=http://ollama:11434 -e OFFLINE_MODE=true -e HF_HUB_OFFLINE=1
  -e ENABLE_SIGNUP=false -e ANONYMIZED_TELEMETRY=false -e DO_NOT_TRACK=true -e SCARF_NO_ANALYTICS=true
  -e DEFAULT_MODELS="$MODEL" -e RAG_EMBEDDING_ENGINE=ollama -e RAG_EMBEDDING_MODEL="$EMBED_MODEL")
if [ "$NYM" = y ]; then
  P=http://nymvpn:8118; NP=ollama,searxng,speaches,nymvpn,localhost,127.0.0.1,$SUBNET
  WEBUI_ENV+=(-e HTTP_PROXY=$P -e HTTPS_PROXY=$P -e http_proxy=$P -e https_proxy=$P -e NO_PROXY=$NP -e no_proxy=$NP
    -e ENABLE_WEB_SEARCH=true -e WEB_SEARCH_ENGINE=searxng -e WEB_SEARCH_TRUST_ENV=true
    -e "SEARXNG_QUERY_URL=http://searxng:8080/search?q=<query>")
fi
if [ "$VOICE" = y ]; then
  WEBUI_ENV+=(-e AUDIO_STT_ENGINE=openai -e AUDIO_STT_OPENAI_API_BASE_URL=http://speaches:8000/v1
    -e AUDIO_STT_OPENAI_API_KEY=none -e AUDIO_STT_MODEL="$WHISPER_MODEL")
fi
ctr open-webui --ip 172.30.0.11 -v "$DATA/open-webui:/app/backend/data" -p 127.0.0.1:3000:8080 \
  "${WEBUI_ENV[@]}" ghcr.io/open-webui/open-webui:main

# ---------- 9. self-healing ----------
step 9 "Watchdog and voice-recording cleanup" \
  "Every 3 minutes: re-apply the firewall, restart anything that stopped, reconnect Nym, reload the model."
sudo install -m 644 systemd/*.service systemd/*.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now ai-watchdog.timer >/dev/null 2>&1
[ "$VOICE" = y ] && sudo systemctl enable --now ai-purge-voice.timer >/dev/null 2>&1
ok "timers enabled"

# ---------- 10. tailscale ----------
URL="http://127.0.0.1:3000 (on this machine, or through an SSH tunnel)"
if [ "$TS" = y ]; then
  step 10 "Tailscale (private access from your phone and laptop)" \
    "Your devices join a private encrypted network. The chat is shared ONLY inside it (tailscale serve)," \
    "never on the public internet. Open the login link it prints, then come back here."
  command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
  sudo tailscale up --accept-dns=false --ssh=false
  sudo ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH via Tailscale' >/dev/null
  sudo ufw allow in on tailscale0 to any port 443 proto tcp comment 'Open WebUI via Tailscale' >/dev/null
  say "If asked, enable HTTPS certificates for your tailnet at the link shown."
  sudo tailscale serve --bg --https=443 http://127.0.0.1:3000
  DNS=$(tailscale status --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
  URL="https://$DNS"
fi

# ---------- done ----------
bold "== Loading the model into GPU memory (first time takes a minute)"
sudo /usr/local/bin/ai-preload || true

bold "== Done!"
say "Open: $URL"
say "1. Create your account there. The first account becomes the admin; nobody else can sign up."
[ "$TS" = y ] && say "2. In the Tailscale admin page: this machine → Disable key expiry (so access never silently stops)."
say "3. Log out and back in (or reboot) so you can run docker without sudo."
say "4. Everyday commands: ai-status · ai-lock (stop + lock) · ai-unlock (after a reboot)"
say "Read docs/SECURITY.md and docs/REMOTE-ACCESS.md next."
