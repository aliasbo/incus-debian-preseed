#!/bin/sh
# Post-install script for the Beelink mini PC. Runs chrooted in the target
# via: in-target /tmp/post-install.sh   (staged by preseed late_command)
set -e

# --- Item 2: sudo + EDITOR (drop-in only; never touch /etc/sudoers itself) -----
echo '%sudo ALL=(ALL:ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-sudo-group
echo 'Defaults:%sudo env_keep += "EDITOR"' >> /etc/sudoers.d/90-sudo-group
chmod 0440 /etc/sudoers.d/90-sudo-group
echo 'export EDITOR=/usr/bin/vi' >> /home/oalias/.bashrc

# --- SSH key for oalias -------------------------------------------------------
mv /home/oalias/.ssh/authorized_keys.new /home/oalias/.ssh/authorized_keys
chmod 700 /home/oalias/.ssh
chmod 600 /home/oalias/.ssh/authorized_keys
chown -R oalias:oalias /home/oalias/.ssh

# --- Item 3a: ensure the second disk is in the VG ------------------------------
# partman-auto-lvm with guided_size_max already builds one VG over all disks.
# This is a safety net: pvcreate + vgextend any disk that is not yet in vg0.
for disk in /dev/sd? /dev/nvme?n?; do
    [ -b "$disk" ] || continue
    # skip disks already used by the VG or holding the running root
    if pvs --noheadings -o pv_name 2>/dev/null | grep -q "^$disk"; then
        continue
    fi
    if pvdisplay "$disk" >/dev/null 2>&1; then
        vgextend vg0 "$disk" || true
    else
        # only touch whole disks that contain no partitions
        if [ -z "$(lsblk -no NAME "$disk" | tail -n +2)" ]; then
            pvcreate "$disk" && vgextend vg0 "$disk" || true
        fi
    fi
done

# --- Item 3b: bridge br0 via NetworkManager on the primary NIC ----------------
# Pick the wired NIC that has link (mini PC has 2x ethernet + 1x wireless;
# VMs have ens18). type=1 means ethernet; carrier=1 means cable connected.
IFACE=""
for n in /sys/class/net/*; do
    n=$(basename "$n")
    [ "$n" = "lo" ] && continue
    if [ "$(cat /sys/class/net/$n/type 2>/dev/null)" = "1" ] && [ "$(cat /sys/class/net/$n/carrier 2>/dev/null)" = "1" ]; then
        IFACE=$n; break
    fi
done
# fallback: first non-lo interface
[ -n "$IFACE" ] || IFACE=$(ip -o link show | awk -F': ' '$2 != "lo" {print $2; exit}')
# keep ifupdown out of the way: only loopback, no physical NIC stanza
cat > /etc/network/interfaces <<EOF
source /etc/network/interfaces.d/*
auto lo
iface lo inet loopback
EOF
rm -f /etc/network/interfaces.d/br0
# write NM connection profiles directly (nmcli needs a running daemon, which
# does not exist inside the installer chroot)
mkdir -p /etc/NetworkManager/system-connections
# fixed UUIDs so the slave can reference the bridge via controller=
BR0_UUID="595a1bbc-9091-3e01-8b3f-2fe5802ebb2c"
SLAVE_UUID="054ff046-9cf3-4588-b794-8aef830927fb"
# bridge profile (NM-native keyfile format, as written by nmtui)
cat > /etc/NetworkManager/system-connections/br0.nmconnection <<EOF
[connection]
id=br0
uuid=$BR0_UUID
type=bridge
interface-name=br0

[bridge]
stp=false

[ipv4]
method=auto

[ipv6]
method=auto
EOF
# slave profile: controller= (not legacy master=) + port-type=bridge + [bridge-port]
cat > "/etc/NetworkManager/system-connections/br0-$IFACE.nmconnection" <<EOF
[connection]
id=br0-$IFACE
uuid=$SLAVE_UUID
type=ethernet
controller=$BR0_UUID
interface-name=$IFACE
port-type=bridge

[ethernet]

[bridge-port]
EOF
chmod 600 /etc/NetworkManager/system-connections/*.nmconnection 2>/dev/null
chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null
# the installer leaves a "Wired connection 1" ethernet profile on disk, which
# grabs the NIC (and the DHCP lease) instead of our bridge slave; remove every
# ethernet profile that is not enslaved (no master=) to a bridge
for f in /etc/NetworkManager/system-connections/*; do
    [ -f "$f" ] || continue
    if grep -q '^type=802-3-ethernet' "$f" && ! grep -q '^master=' "$f"; then
        rm -f "$f"
    fi
done
# also stop NM from auto-creating default wired profiles at runtime
cat > /etc/NetworkManager/conf.d/99-no-auto-default.conf <<EOF
[main]
no-auto-default=*
EOF

# --- Item 3c: Incus + web UI from the Zabbly repo (as on 192.168.8.154) --------
# neutralize the installer's cdrom apt source (it has no Release file in the
# installed system and makes `apt-get update` exit 100)
sed -i 's/^deb cdrom:/#deb cdrom:/' /etc/apt/sources.list
mkdir -p /etc/apt/keyrings
wget -qO- https://pkgs.zabbly.com/key.asc | gpg --batch --yes --dearmor -o /etc/apt/keyrings/zabbly.asc
cat > /etc/apt/sources.list.d/zabbly-incus-stable.sources <<EOF
Enabled: yes
Types: deb
URIs: https://pkgs.zabbly.com/incus/stable
Suites: $(. /etc/os-release && echo "${VERSION_CODENAME}")
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/zabbly.asc
EOF
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y incus incus-ui-canonical

# chroot-safe: enable services (starting them needs a running systemd, so
# defer the https_address setting to a oneshot unit at first boot)
systemctl enable incus incus.socket
cat > /etc/systemd/system/incus-setup.service <<'UNIT'
[Unit]
Description=Configure Incus HTTPS listener
After=incus.service
[Service]
Type=oneshot
ExecStart=/usr/bin/incus config set core.https_address=:8443
[Install]
WantedBy=multi-user.target
UNIT
systemctl enable incus-setup.service

# --- EQ6 stability fix: backports v7 kernel + idle=poll boot params -------------
# The 6.12 installer/stock kernel freezes this machine with ACPI on (amdgpu and
# io_uring lockups). Kernel 7.x + `acpi_osi=Windows idle=poll` was stable 22h+.
echo "deb http://deb.debian.org/debian trixie-backports main" > /etc/apt/sources.list.d/backports.list
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq -t trixie-backports linux-image-amd64
sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="quiet acpi_osi=Windows idle=poll"/' /etc/default/grub
sed -i 's/^GRUB_DEFAULT=.*/GRUB_DEFAULT=0/' /etc/default/grub   # newest kernel (7.x) first
update-grub
# auto-reboot 10s after any panic/lockup
cat > /etc/sysctl.d/99-panic.conf <<'EOF'
kernel.panic=10
kernel.softlockup_panic=1
kernel.hung_task_panic=1
kernel.hardlockup_panic=1
EOF
sysctl --system >/dev/null

echo "post-install.sh completed OK"
