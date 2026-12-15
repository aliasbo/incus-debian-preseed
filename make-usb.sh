#!/bin/bash
# Build a fully unattended Debian 13 installer ISO (runs under WSL).
# - uses the already-downloaded netinst ISO in this directory
# - injects preseed.cfg, id_rsa_oab.pub and post-install.sh.b64 at the ISO root
# - bakes "auto=true priority=critical file=/cdrom/preseed.cfg" into the
#   isolinux and grub boot menus so no keypresses are needed
# - writes the remastered ISO to the Windows Downloads folder, ready to be
#   flashed to USB with Rufus (dd mode) or Ventoy from Windows 11
#
# Usage:  ./make-usb.sh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$DIR/build"
# source ISO: pass as $1, default to the netinst in this directory
SRC_ISO="${1:-$DIR/debian-13.8.0-amd64-netinst.iso}"
BASE="$(basename "$SRC_ISO" .iso)"
OUT_ISO="/mnt/c/Users/oalia/Downloads/${BASE}-preseed.iso"
# acpi=off nomodeset: Beelink EQ6 kernel-panics during install without these
# (persists into installed GRUB via d-i, which is desired on this hardware)
BOOT_ARGS="auto=true priority=critical file=/cdrom/preseed.cfg acpi=off nomodeset"

command -v xorriso >/dev/null || { echo "need xorriso: sudo zypper install xorriso"; exit 1; }
[ -f "$SRC_ISO" ] || { echo "missing $SRC_ISO (copy it from /mnt/c/Users/oalia/Downloads/)"; exit 1; }

rm -rf "$WORK"; mkdir -p "$WORK"

# extract boot menu configs (append/linux lines live in txt/gtk variants + grub)
for f in isolinux.cfg txt.cfg gtk.cfg adtxt.cfg adgtk.cfg adspk.cfg adspkgtk.cfg; do
    xorriso -osirrox on -indev "$SRC_ISO" -extract "/isolinux/$f" "$WORK/$f" 2>/dev/null || true
done
xorriso -osirrox on -indev "$SRC_ISO" -extract /boot/grub/grub.cfg "$WORK/grub.cfg" 2>/dev/null || true
[ -f "$WORK/txt.cfg" ] || { echo "txt.cfg not found in ISO"; exit 1; }
[ -f "$WORK/grub.cfg" ] || { echo "grub.cfg not found in ISO"; exit 1; }

# force auto-boot: stock ISO has "timeout 0" = wait forever for a keypress
sed -i "s/^timeout 0/timeout 10/" "$WORK/isolinux.cfg"   # 1s, then boot default entry
sed -i "s|^set theme=.*|set timeout=1\nset default=1\n&|" "$WORK/grub.cfg"  # grub: 1s, text Install entry
# default to the TEXT "Install" entry, not "Graphical install" (graphical menu
# hangs/black-screens on some mini PC GPUs)
sed -i "s/^default vesamenu.c32/default install/" "$WORK/isolinux.cfg"
grep -q "^timeout 10" "$WORK/isolinux.cfg" || { echo "isolinux timeout patch failed"; exit 1; }
grep -q "^set timeout=1" "$WORK/grub.cfg" || { echo "grub timeout patch failed"; exit 1; }
grep -q "^default install" "$WORK/isolinux.cfg" || { echo "isolinux default patch failed"; exit 1; }
grep -q "^set default=1" "$WORK/grub.cfg" || { echo "grub default patch failed"; exit 1; }

# insert boot args before the "---" separator on every kernel line
for f in "$WORK"/txt.cfg "$WORK"/gtk.cfg "$WORK"/adtxt.cfg "$WORK"/adgtk.cfg "$WORK"/adspk.cfg "$WORK"/adspkgtk.cfg "$WORK"/grub.cfg; do
    [ -f "$f" ] && sed -i "s| --- | $BOOT_ARGS --- |g" "$f"
done
grep -q "$BOOT_ARGS" "$WORK/txt.cfg" || { echo "isolinux txt patch failed"; exit 1; }
grep -q "$BOOT_ARGS" "$WORK/grub.cfg" || { echo "grub patch failed"; exit 1; }

# base64 of the post-install script (regenerate if post-install.sh changed)
base64 -w0 "$DIR/post-install.sh" > "$WORK/post-install.sh.b64"

# remaster: copy original ISO, preserving its boot setup, replace configs,
# add our files at the root
rc=0
rm -f "$OUT_ISO"
# note: -map overwrites existing files; do NOT precede it with -rm (greedy arg list)
xorriso -indev "$SRC_ISO" -outdev "$OUT_ISO" \
    -boot_image any replay \
    -map "$WORK/grub.cfg" /boot/grub/grub.cfg \
    -map "$WORK/isolinux.cfg" /isolinux/isolinux.cfg \
    -map "$WORK/txt.cfg" /isolinux/txt.cfg \
    -map "$WORK/gtk.cfg" /isolinux/gtk.cfg \
    -map "$DIR/preseed.cfg" /preseed.cfg \
    -map "$DIR/id_rsa_oab.pub" /id_rsa_oab.pub \
    -map "$WORK/post-install.sh.b64" /post-install.sh.b64 || rc=$?
# (advanced-menu cfgs ad*.cfg are intentionally left unpatched; the default
#  boot entry uses txt.cfg/gtk.cfg, which are patched above)
# xorriso exits 5 on SORRY-severity notes even when the image is written fine
[ "$rc" -eq 0 ] || [ "$rc" -eq 5 ] || { echo "xorriso failed rc=$rc"; exit "$rc"; }
[ -s "$OUT_ISO" ] || { echo "output ISO missing"; exit 1; }

# verify our files landed at the ISO root and boot args are patched in
xorriso -indev "$OUT_ISO" -ls / 2>/dev/null | grep -q preseed.cfg || { echo "preseed.cfg missing in output ISO"; exit 1; }
xorriso -osirrox on -indev "$OUT_ISO" -extract /boot/grub/grub.cfg "$WORK/check-grub.cfg" 2>/dev/null
grep -q "$BOOT_ARGS" "$WORK/check-grub.cfg" || { echo "boot args missing in output grub.cfg"; exit 1; }

echo "Built: $OUT_ISO"
echo "Flash it to the USB stick from Windows 11 with Rufus (DD mode) or Ventoy."
echo "Then boot the mini PC from the USB - the install runs unattended."
