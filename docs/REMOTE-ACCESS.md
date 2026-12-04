# Remote access: Tailscale, phone and SSH

## Tailscale
The installer runs `tailscale up --accept-dns=false --ssh=false`, then shares the chat page with
`tailscale serve --bg --https=443 http://127.0.0.1:3000`. **Serve** (not Funnel) means only devices logged into **your** tailnet can open it.

- **Disable key expiry** for the AI machine in the Tailscale admin page. Otherwise access silently stops after 180 days.
- Your home can be behind CGNAT (common with fibre ISPs). Tailscale still works, with no port forwarding.
- **Is it safe on hotel Wi‑Fi?** Yes. Traffic is WireGuard-encrypted end to end, plus HTTPS. The Wi‑Fi sees that you use Tailscale, not what you say.

## Using a VPN on your laptop too?
VPN apps with a kill switch (NymVPN, Mullvad…) usually block the Tailscale app. On a Mac, the recipe in `client/MAC-NYM-TAILSCALE.md` runs a second Tailscale inside the VPN tunnel so both work together: see [NYM.md](NYM.md#nymvpn-on-your-mac--tailscale-at-the-same-time).

## Phone (iPhone / Android)
1. Install Tailscale and log in with the same account.
2. Tailscale → Settings → **VPN On Demand** (iOS), so it connects automatically.
3. Open the `https://…ts.net` address in Safari or Chrome → Share → **Add to Home Screen**. It opens full screen, like an app.

Phones allow only one VPN at a time, so Tailscale replaces any other VPN while connected.

## SSH with a key in your password manager (recommended)
With the key in 1Password (or Bitwarden or Secretive), every SSH connection needs your **Touch ID / Face ID**, and the private key never exists as a file.

1. 1Password → New item → **SSH Key** → Generate (Ed25519).
2. 1Password → Settings → Developer → **Use the SSH agent**.
3. Add the public key to the AI machine: `~/.ssh/authorized_keys`.
4. On your Mac, `~/.ssh/config`:
   ```
   Host ai-box
       HostName <tailscale IP of the machine>
       User <your user>
       IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
       IdentityFile ~/.ssh/ai-box.pub      # the PUBLIC key, so SSH picks the right key
       IdentitiesOnly yes
   ```
5. Test `ssh ai-box`. It should ask for Touch ID. Then re-run the installer's hardening step to turn passwords off.

## After a power cut
The vault stays locked by design. From anywhere: `ssh -t ai-box ai-unlock`, then type the passphrase.
Set your BIOS to **"Restore on AC power loss: Power On"** so the machine boots by itself. Consider a **smart plug** to power-cycle it remotely if it ever freezes.
