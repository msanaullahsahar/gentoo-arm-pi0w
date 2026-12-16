# Gentoo ARMv6 OpenRC for Raspberry Pi Zero W

GitHub Actions + Docker + QEMU image builder. This edition targets
**Raspberry Pi Zero W**. It uses the ARMv6 hard-float OpenRC Stage 3, a
precompiled Raspberry Pi `kernel.img`, and the matching kernel modules.

## Repository layout

Upload the **contents** of this project folder to the repository root:

- `.github/workflows/build-gentoo-rpi.yml`
- `Docker/Dockerfile` (capital D)
- `scripts/build-image.sh`
- `scripts/install-arm-packages.sh`
- `scripts/install-firmware.sh`
- `scripts/configure-firstboot.sh`
- `config/make.conf`, `config/config.txt`

Run **Actions > Build Gentoo Pi Zero W ARMv6 image > Run workflow**.
The workflow uploads the `.img.xz` and checksum and publishes a GitHub
**release**. The repository must allow GitHub Actions to create releases.

## Before the first boot

On a trusted Linux machine generate a password hash with `openssl passwd -6`.
Put the one-line `$6$...` hash in `root-password.sha512` on the FAT boot
partition. Root is locked until the OpenRC provisioning service processes it.

To configure Wi-Fi, create `wpa_supplicant.conf` on the FAT boot partition with following contents:

```ini
ctrl_interface=/var/run/wpa_supplicant
update_config=1
country=PK

network={
    ssid="YOUR-SSID"
    psk="YOUR-PASSSWORD"
}
```

## Done
