#!/bin/bash
# HUMAN STEP: create (first time) or unlock the encrypted vault that holds all AI data.
# You type the passphrase yourself; it is never stored or shown.
#   ./setup/vault.sh            (VAULT_SIZE=300 by default, in GB)
set -euo pipefail
DATA=${DATA:-/srv/ai}; VAULT_IMG=${VAULT_IMG:-/srv/ai-vault.img}

if mountpoint -q "$DATA"; then echo "✓ vault already unlocked at $DATA"; exit 0; fi

if [ ! -e "$VAULT_IMG" ]; then
  FREE=$(df --output=avail -BG /srv 2>/dev/null | tail -1 | tr -dc 0-9); FREE=${FREE:-$(df --output=avail -BG / | tail -1 | tr -dc 0-9)}
  # Default: 300 GB, or less if the disk is smaller (always leaving 20 GB free for the system).
  VAULT_SIZE=${VAULT_SIZE:-$(( FREE - 20 < 300 ? FREE - 20 : 300 ))}
  [ "$VAULT_SIZE" -ge 100 ] || { echo "✗ Not enough free space: ${FREE} GB free; the vault needs at least 100 GB plus 20 GB spare."; exit 1; }
  [ $((VAULT_SIZE + 20)) -le "$FREE" ] || { echo "✗ Not enough free space: ${FREE} GB free, a ${VAULT_SIZE} GB vault needs $((VAULT_SIZE + 20)) GB."; exit 1; }
  echo "Creating a ${VAULT_SIZE} GB encrypted vault at $VAULT_IMG."
  echo "Choose a LONG passphrase and save it in your password manager. Without it, the data is gone for good."
  echo "When asked, type YES in capitals, then the passphrase twice. (To paste: Ctrl+Shift+V on Ubuntu, Cmd+V on a Mac. Never plain Ctrl+V.)"
  sudo mkdir -p "$(dirname "$VAULT_IMG")"
  sudo fallocate -l "${VAULT_SIZE}G" "$VAULT_IMG"
  sudo chmod 600 "$VAULT_IMG"
  sudo cryptsetup luksFormat --type luks2 "$VAULT_IMG"
  echo "Now type the same passphrase once more to open it:"
  sudo cryptsetup open "$VAULT_IMG" aivault
  sudo mkfs.ext4 -q -L aivault /dev/mapper/aivault
  sudo mkdir -p "$DATA"
  sudo chattr +i "$DATA"     # while locked, nothing can be written to the bare folder by mistake
else
  echo "Unlocking the vault. Type your passphrase:"
  [ -e /dev/mapper/aivault ] || sudo cryptsetup open "$VAULT_IMG" aivault
fi
sudo mount /dev/mapper/aivault "$DATA"
echo "✓ vault unlocked at $DATA"

if swapon --show | grep -q .; then
  read -rp "Swap is on and not encrypted (chat text could land on disk). Turn it off? (y/n) [y]: " a
  if [[ "${a:-y}" =~ ^[Yy] ]]; then sudo swapoff -a; sudo sed -i.bak '/\sswap\s/ s/^#*/#/' /etc/fstab; echo "✓ swap off"; fi
fi
