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
# First-boot provisioning will atomically replace it when /boot/wifi.conf exists.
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

# An existing connection is preserved unless a new wifi.conf is supplied.
[ -f /boot/wifi.conf ] || exit 0
if ! command -v wpa_passphrase >/dev/null 2>&1; then
    log 'ERROR: wpa_passphrase missing; retaining wifi.conf for retry'
    exit 0
fi
# Parse data, never source credentials as shell code.
ssid=$(sed -n 's/^SSID=//p' /boot/wifi.conf | head -n 1)
psk=$(sed -n 's/^PSK=//p' /boot/wifi.conf | head -n 1)
if [ -z "$ssid" ] || [ "${#psk}" -lt 8 ] || [ "${#psk}" -gt 63 ]; then
    log 'ERROR: SSID missing or WPA2 passphrase not 8-63 characters'
    exit 0
fi
mkdir -p /etc/wpa_supplicant
umask 077
tmp=$(mktemp /etc/wpa_supplicant/.wpa_supplicant.conf.XXXXXX) || exit 1
if printf '%s\n' "$psk" | wpa_passphrase "$ssid" > "$tmp"; then
    # Remove the plaintext #psk comment and insert tested global settings.
    sed -i '/^[[:space:]]*#psk=/d' "$tmp"
    if [ -s "$tmp" ] && grep -q '^[[:space:]]*psk=' "$tmp"; then
        sed -i '1i ctrl_interface=/var/run/wpa_supplicant\nupdate_config=1\ncountry=PK' "$tmp"
        chmod 0600 "$tmp"
        mv -f "$tmp" /etc/wpa_supplicant/wpa_supplicant.conf
        if rm -f /boot/wifi.conf; then
            log 'Wi-Fi configured; plaintext boot credentials removed'
        else
            log 'WARNING: unable to remove plaintext boot credentials'
        fi
    else
        rm -f "$tmp"
        log 'ERROR: invalid generated WPA configuration; retaining wifi.conf'
    fi
else
    rm -f "$tmp"
    log 'ERROR: wpa_passphrase failed; retaining wifi.conf'
fi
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

echo 'First-boot provisioning configured: SSH root/password, wlan0 WPA2, country PK.'
