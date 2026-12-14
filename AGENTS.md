# AGENTS.md — conventions for AI agents in this repo

- After editing `post-install.sh`, regenerate the encoded copy:
  `base64 -w0 post-install.sh > post-install.sh.b64`
- After any change, rebuild the ISO: `./make-usb.sh` (requires `xorriso`;
  output goes to `/mnt/c/Users/oalia/Downloads/` because this runs under WSL —
  flash the USB from Windows, WSL cannot dd to USB).
- Never commit `*.iso`, `build/`, or `post-install.sh.b64` (see `.gitignore`).
- Preseed syntax must stay consistent with the official Debian trixie doc:
  https://www.debian.org/releases/stable/amd64/apbs04.en.html
- Boot args baked into the ISO: `auto=true priority=critical file=/cdrom/preseed.cfg`
- Test every ISO change in a VM (2 disks) before using it on the mini PC.
- Passwords: both root and oalias currently use the hash in preseed.cfg
  (see HANDOFF.md) — change before any non-test use.
- Do not modify `/etc/sudoers` on target systems; use the `90-sudo-group` drop-in.
