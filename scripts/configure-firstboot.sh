#!/usr/bin/env bash
# Configure first-boot provisioning in a mounted Gentoo ARMv6 root filesystem.
# Usage: bash scripts/configure-firstboot.sh /path/to/rootfs
set -Eeuo pipefail
ROOT=${1:?root filesystem required}
[[ -d "$ROOT/etc" ]] || { echo "Invalid root filesystem: $ROOT" >&2; exit 1; }

mkdir -p "$ROOT/usr/local/sbin" "$ROOT/etc/init.d" \
  "$ROOT/etc/runlevels/boot" "$ROOT/etc/runlevels/default" \
  "$ROOT/etc/conf.d" "$ROOT/etc/wpa_supplicant" "$ROOT/etc/ssh/sshd_config.d"

# OpenRC service arguments. net.ifnames=0 makes the wireless interface wlan0.
cat > "$ROOT/etc/conf.d/wpa_supplicant" <<'WPA_ARGS'
wpa_supplicant_args="-B -i wlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf"
WPA_ARGS
chmod 0644 "$ROOT/etc/conf.d/wpa_supplicant"

# Always create a valid, credential-free baseline WPA configuration.
# First-boot provisioning will atomically replace it when /boot/wpa_supplicant.conf exists.
# Do not overwrite an existing nonempty configuration when rebuilding a rootfs.
if [[ ! -s "$ROOT/etc/wpa_supplicant/wpa_supplicant.conf" ]]; then
  cat > "$ROOT/etc/wpa_supplicant/wpa_supplicant.conf" <<'WPA_BASE'
ctrl_interface=/var/run/wpa_supplicant
update_config=1
country=PK
WPA_BASE
fi
chmod 0600 "$ROOT/etc/wpa_supplicant/wpa_supplicant.conf"

# Root password SSH login. Main sshd_config must include sshd_config.d.
# OpenSSH uses first-obtained values, so explicit main-file settings are
# also adjusted to avoid a preceding conflicting directive.
SSHD="$ROOT/etc/ssh/sshd_config"
if [[ -f "$SSHD" ]]; then
  cp -p "$SSHD" "$SSHD.rpi-original"
  # Change active global settings before the first Match block, preserving
  # Match-specific settings. Remove duplicate global directives.
  python3 - "$SSHD" <<'PY'
from pathlib import Path
import re, sys
p = Path(sys.argv[1]); lines = p.read_text().splitlines(keepends=True)
seen = set(); out = []
for line in lines:
    if re.match(r'^\s*Match\s+', line, re.I):
        break
    m = re.match(r'^\s*(PermitRootLogin|PasswordAuthentication)\s+', line, re.I)
    if m:
        key = m.group(1).lower()
        if key not in seen:
            out.append(m.group(1) + ' yes\n'); seen.add(key)
    else:
        out.append(line)
# Retain the remaining Match sections verbatim.
# Recalculate the first Match position independently of rewritten line count.
idx = next((i for i, x in enumerate(lines) if re.match(r'^\s*Match\s+', x, re.I)), len(lines))
for key in ('PermitRootLogin', 'PasswordAuthentication'):
    if key.lower() not in seen:
        out.append(key + ' yes\n')
out.extend(lines[idx:])
p.write_text(''.join(out))
PY
fi
# Drop-in is retained for explicit documentation and environments where
# the main file includes it. Do not rely on the drop-in alone.
cat > "$ROOT/etc/ssh/sshd_config.d/99-rpi-root-login.conf" <<'SSH_DROPIN'
PermitRootLogin yes
PasswordAuthentication yes
SSH_DROPIN
chmod 0644 "$ROOT/etc/ssh/sshd_config.d/99-rpi-root-login.conf"

cat > "$ROOT/usr/local/sbin/rpi-firstboot" <<'FIRSTBOOT'
#!/bin/sh
# Executed in OpenRC boot runlevel after /boot has mounted.
set -u
log() { printf 'rpi-firstboot: %s\n' "$*"; }

if [ -s /boot/root-password.sha512 ]; then
    hash=$(head -n 1 /boot/root-password.sha512 | tr -d '\r\n')
    case "$hash" in
        \$6\$*)
            if usermod -p "$hash" root; then
                rm -f /boot/root-password.sha512
                log 'Root password installed'
            else
                log 'ERROR: root password installation failed'
            fi ;;
        *) log 'ERROR: expected a SHA512-crypt root password hash' ;;
    esac
fi

# A user may provide a complete WPA configuration on the FAT boot partition.
# Repeating this on any subsequent boot replaces the saved configuration.
SOURCE=/boot/wpa_supplicant.conf
TARGET=/etc/wpa_supplicant/wpa_supplicant.conf
[ -e "$SOURCE" ] || exit 0
if [ ! -f "$SOURCE" ] || [ -L "$SOURCE" ] || [ ! -s "$SOURCE" ]; then
    log 'ERROR: boot WPA configuration is missing, empty, or not a regular file'
    exit 0
fi

# Sanity-check the supplied file before replacing a working configuration.
# This is not a full wpa_supplicant syntax validator.
if ! grep -Eq '^[[:space:]]*network[[:space:]]*=' "$SOURCE" ||
   ! grep -Eq '^[[:space:]]*ssid[[:space:]]*=' "$SOURCE" ||
   ! grep -Eq '^[[:space:]]*(psk|key_mgmt)[[:space:]]*=' "$SOURCE"; then
    log 'ERROR: no usable network block, SSID, or authentication setting; keeping boot file'
    exit 0
fi

mkdir -p /etc/wpa_supplicant
umask 077
TMP=$(mktemp /etc/wpa_supplicant/.wpa_supplicant.conf.XXXXXX) || exit 1
if ! cp "$SOURCE" "$TMP"; then
    rm -f "$TMP"
    log 'ERROR: could not copy WPA configuration; retaining boot file'
    exit 1
fi
chmod 0600 "$TMP"
# Atomic replacement keeps the old configuration intact if copying fails.
if mv -f "$TMP" "$TARGET"; then
    if rm -f "$SOURCE"; then
        log 'WPA configuration imported; boot copy deleted'
    else
        log 'WARNING: imported WPA configuration but could not delete boot copy'
    fi
else
    rm -f "$TMP"
    log 'ERROR: WPA configuration replacement failed'
    exit 1
fi
# This service runs before the default runlevel, where wpa_supplicant starts.
# When changing networks on an already-running system, reboot after placing
# the new file in /boot; the next boot imports it before WPA authentication.

FIRSTBOOT
chmod 0755 "$ROOT/usr/local/sbin/rpi-firstboot"

cat > "$ROOT/etc/init.d/rpi-firstboot" <<'OPENRC'
#!/sbin/openrc-run
description="Provision root password and Wi-Fi from FAT boot partition"
depend() {
    need localmount
    before wpa_supplicant dhcpcd sshd
}
start() {
    ebegin "Raspberry Pi first-boot provisioning"
    /usr/local/sbin/rpi-firstboot
    eend $?
}
OPENRC
chmod 0755 "$ROOT/etc/init.d/rpi-firstboot"
ln -sfn /etc/init.d/rpi-firstboot "$ROOT/etc/runlevels/boot/rpi-firstboot"

# install-arm-packages.sh enables sshd, dhcpcd and wpa_supplicant after emerge.
# If this script is run on an already-provisioned rootfs, enable available ones.
for svc in sshd dhcpcd wpa_supplicant; do
  if [[ -x "$ROOT/etc/init.d/$svc" ]]; then
    ln -sfn "/etc/init.d/$svc" "$ROOT/etc/runlevels/default/$svc"
  fi
done

echo 'First-boot provisioning configured: SSH root/password and WPA import from /boot/wpa_supplicant.conf.'
