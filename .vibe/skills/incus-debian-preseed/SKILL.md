---
name: incus-debian-preseed
description: Load when working on the incus-debian-preseed project (unattended Debian 13 + Incus installer for the Beelink mini PC) — rebuilding the preseed ISO, editing post-install steps, or reviewing install state.
---

# incus-debian-preseed

Build and maintain the unattended Debian 13 installer ISO for the mini PC.

## Workflow
1. Read `README.md` and `AGENTS.md` in the project root first.
2. Edit `preseed.cfg` (d-i answers) and/or `post-install.sh` (target-side setup).
3. Regenerate the encoded script: `base64 -w0 post-install.sh > post-install.sh.b64`
4. Rebuild the ISO: `./make-usb.sh` (output: `/mnt/c/Users/oalia/Downloads/debian-13-preseed-amd64-netinst.iso`)
5. Test in a 2-disk VM before using on hardware; check `/var/log/post-install.log`
   on the installed VM for post-install failures.

## Gotchas
- `partman-auto/disk` must be a space-separated device list (set via early_command).
- `nmcli` cannot run in the installer chroot — write `.nmconnection` files instead.
- The installer's `deb cdrom:` source breaks `apt-get update` in the target —
  post-install.sh comments it out.
- Never commit ISOs or `build/` (see `.gitignore`).

## Key files
- `preseed.cfg` — installer answers (syntax per trixie apbs04)
- `post-install.sh` — sudoers, ssh key, LVM, NM bridge br0, Incus+Zabbly on :8443
- `make-usb.sh` — ISO remaster (preseed + auto boot args baked in)
- `HANDOFF.md` — current verified state and open items
