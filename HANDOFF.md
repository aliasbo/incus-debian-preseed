# Debian 13 unattended install for the Beelink mini PC

## Files
- `preseed.cfg` — installer answers (locale/keyboard/timezone from reference VM `incus-debian` 192.168.8.158: en_US.UTF-8, us/pc105, America/Denver; Debian 13.8)
- `post-install.sh` — runs chrooted in the target; does sudoers/EDITOR, SSH key, LVM VG check, br0 bridge, Incus+Zabbly+web UI
- `post-install.sh.b64` — base64 of the above, injected into the ISO (regenerate with `base64 -w0 post-install.sh > post-install.sh.b64` after editing)
- `id_rsa_oab.pub` — copied from `~/.ssh/`; becomes oalias's authorized_keys
- `make-usb.sh` — builds `debian-13-preseed-amd64-netinst.iso` and optionally dd's it to a USB stick

## Usage (WSL on Windows 11)
```sh
cd ~/projects/incus-debian-preseed
./make-usb.sh
```
This remasters the ISO (needs `xorriso`: `sudo zypper install xorriso`) and writes
`debian-13-preseed-amd64-netinst.iso` to `C:\Users\oalia\Downloads\`.
WSL cannot write USB devices directly — flash the ISO from Windows with
**Rufus (DD mode)** or **Ventoy**, then boot the mini PC from the USB.
The install runs unattended: `auto=true priority=critical file=/cdrom/preseed.cfg`
is baked into the isolinux/grub menus, and `preseed.cfg`, `id_rsa_oab.pub`,
`post-install.sh.b64` sit at the ISO root (verified after each build).

## After install, verify on the mini PC
```sh
vgs                          # vg0 should span both disks
ip -br link                  # br0 present with the NIC enslaved
sudo -n true                 # as oalias: no password
ssh -i ~/.ssh/id_rsa_oab oalias@<minipc-ip>
curl -sk https://127.0.0.1:8443/ui/ | grep -o '<title>.*'   # Incus UI
```

## Notes / things to change
- `preseed.cfg` has the SHA-512 hash of password `oalias` — replace with `openssl passwd -6 <yourpassword>` before real use.
- Hostname is `minipc`, domain `lan`; installer network via DHCP.
- LVM: `partman-auto-lvm/guided_size_max true` builds one VG (`vg0`) over ALL disks; `post-install.sh` additionally pvcreate/vgextend any whole disk not yet in the VG.
- Bridge `br0` uses DHCP on the first non-loop interface, detected at install time (name not hardcoded).
- If you edit `post-install.sh`, regenerate `post-install.sh.b64` and re-run `make-usb.sh`.

## Status / handoff notes
- Last fully verified install: VM 192.168.8.101 — br0 activated with DHCP IP on the
  bridge, ens18 enslaved (br0-ens18), incus on :8443, vg0 over 2 disks,
  90-sudo-group present, post-install.log OK. Cosmetic: an inactive 'Wired
  connection 1' profile file remains on disk but is unbound (no device).
- Fixes already baked into the ISO: gpg/ca-certificates in pkgsel, cdrom apt
  source commented before apt update, grub-installer/bootdev=default,
  partman disk list via early_command (space-separated), single late_command
  with logging to /var/log/post-install.log, NM no-auto-default=* so no
  "Wired connection 1" competes with the bridge slave, NM bridge profiles
  written as .nmconnection files (nmcli unusable in installer chroot).
- Passwords: root and oalias both use the $6$conchitos$... hash in preseed.cfg.
- Known-good recipe values per trixie apbs04: method lvm, guided_size max,
  choose_recipe atomic, bootdev default.
- Open: nothing pending; mini PC (eno1 NIC) not yet installed. Run
  `sudo incus admin init` after first boot.

## Mini PC (Beelink EQ6) — manual install at 192.168.8.119 (was .10)
- Real hardware needed `acpi=off nomodeset` (kernel panics otherwise) — now
  baked into ISO boot args.
- NICs: eno1 (cabled), enp5s0, wlp3s0. netcfg preseed pins eno1; bridge port
  detection uses ethernet type + carrier.
- Manual install used VG `minipc-vg` with separate root/var/swap/srv LVs; the
  preseed `atomic` recipe makes a single root LV in `vg0` — both valid, test
  box keeps atomic. Second disk added via pvcreate+vgextend (post-install.sh
  safety net does the same).
- gpg/ca-certificates were missing on minimal installs — already in pkgsel.
- Final state verified: br0 activated (eno1 slave), incus 7.7 on :8443,
  vg0/minipc-vg 2 PVs, 90-sudo-group drop-in, authorized_keys present.

## EQ6 stability investigation (Dec 2026)
Two independent lockup signatures observed on kernel 6.12.121 with ACPI on:
1. amdgpu DM spinlock deadlock (dm_atomic_destroy_state -> _raw_spin_lock_irqsave)
   when amdgpu is loaded; nomodeset prevents this one.
2. io_uring worker deadlock (__io_commit_cqring_flush -> __wake_up -> spin_lock)
   + "BUG: Bad page state" memory corruption, seen even with nomodeset.
BIOS: AZW EQ/EQ, FP7T108 04/07/2026; ACPI BIOS Error EC0 symbol (harmless).
Only `acpi=off nomodeset` has been stable across all tests. acpi_osi=Windows
mitigates the EC0 warning but does not stop the freezes.
Next test: trixie-backports kernel (6.14+) with acpi_osi=Windows nomodeset.

## EQ6 safe-boot automation (applied on minipc 192.168.8.119)
- /etc/sysctl.d/99-panic.conf: kernel.panic=10, kernel.softlockup_panic=1,
  kernel.hung_task_panic=1 -> any panic/lockup auto-reboots in 10s.
- GRUB default = kernel 6.12.121 with `quiet acpi=off nomodeset` (known stable).
- Test a different kernel safely with one-shot boot:
  `sudo grub-reboot "Advanced options for Debian GNU/Linux>Debian GNU/Linux, with Linux 7.3.4-amd64" && sudo reboot`
  -> boots it once, then falls back to the safe default (also after auto-reboot).
- Result so far: kernel 7.3.4 + acpi=off nomodeset boots; 7.3.4 with
  acpi_osi=Windows nomodeset froze (machine unreachable). Conclusion pending
  longer soak; default remains acpi=off nomodeset.
- 7.3.4 + acpi=noirq + blacklist test also froze (no trace flushed; hard hang).
  kernel.hardlockup_panic=1 added so hard lockups also auto-reboot now.
  GRUB default restored to 6.12.121 + acpi=off nomodeset.
- OVERNIGHT SOAK IN PROGRESS (started 2026-12-16 17:39 MST): kernel 7.3.4 +
  `acpi_osi=Windows idle=poll amd_pstate=active`, amdgpu loaded, ACPI on.
  27+ min clean at last check, 0 lockups. Check uptime + `journalctl -b -p err..emerg`
  tomorrow before declaring it the fix. If clean, candidate minimal fix is
  v7 + `acpi_osi=Windows idle=poll`; then set as GRUB default.

## EQ6 FIX FOUND (2026-12-17): v7 kernel + idle=poll
Overnight soak: 22h57m uptime, 0 lockups, on kernel 7.3.4 (trixie-backports) with
`acpi_osi=Windows idle=poll amd_pstate=active`, ACPI fully on, amdgpu loaded.
Now the GRUB default on minipc. Key ingredient vs earlier freezes: idle=poll
(never enter idle states). Minimal variant to verify: v7 + acpi_osi=Windows
+ idle=poll without amd_pstate=active.
- Minimal variant CONFIRMED (2026-12-17): v7 kernel (7.3.4) + `acpi_osi=Windows
  idle=poll` alone — 21+ min clean, 0 lockups, past the 15-min freeze threshold.
  amd_pstate=active and nomodeset are NOT needed. This is now the GRUB default
  on minipc. FINAL EQ6 FIX: trixie-backports v7 kernel + `acpi_osi=Windows idle=poll`.

## ISO updated for the EQ6 fix (2026-12-17)
post-install.sh now: installs trixie-backports v7 kernel, sets
GRUB_CMDLINE_LINUX_DEFAULT="quiet acpi_osi=Windows idle=poll" (GRUB_DEFAULT=0 ->
newest kernel), writes /etc/sysctl.d/99-panic.conf (auto-reboot on panic/lockup).
Installer boot args keep `acpi=off nomodeset` (needed by the 6.12 installer
kernel on this hardware); the installed system boots v7 with the stable params.
