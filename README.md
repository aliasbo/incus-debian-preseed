# incus-debian-preseed

Unattended Debian 13 (trixie) installer for the Beelink mini PC, pre-configured
for Incus: LVM VG across all disks, NetworkManager bridge `br0` on the primary
NIC, user `oalias` with SSH key + passwordless sudo, Incus + web UI from the
Zabbly repo on `:8443`.

## Quickstart

```sh
cd ~/projects/incus-debian-preseed
./make-usb.sh                          # netinst -> debian-13.8.0-amd64-netinst-preseed.iso
./make-usb.sh debian-13.8.0-amd64-DVD-1.iso   # full DVD variant (offline packages)
```

Flash `debian-13-preseed-amd64-netinst.iso` to a USB stick from Windows
(Rufus DD mode or Ventoy), boot the target, install runs unattended.

## Files

| File | Purpose |
|---|---|
| `preseed.cfg` | d-i answers; verified against Debian trixie apbs04 |
| `post-install.sh` | chrooted post-install (sudoers, ssh key, LVM check, NM bridge, Incus) |
| `post-install.sh.b64` | generated: `base64 -w0 post-install.sh > post-install.sh.b64` |
| `id_rsa_oab.pub` | SSH public key injected for oalias |
| `make-usb.sh` | remasters the netinst ISO (preseed + boot args baked in) |
| `HANDOFF.md` | current state / context summary for agents and humans |
| `AGENTS.md` | conventions for AI agents working in this repo |

## After install

```sh
sudo incus admin init                 # storage pool + network
sudo incus config trust add --name browser   # then open https://<ip>:8443/ui/
```

Verify checklist: `vgs` (both disks in vg0), `nmcli con show` (br0 activated,
slave on NIC), `sudo -n true` as oalias, ssh with id_rsa_oab, UI on 8443.
