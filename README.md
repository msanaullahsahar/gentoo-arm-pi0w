# Gentoo ARMv6 OpenRC for Raspberry Pi Zero W

Experimental GitHub Actions + Docker + QEMU image builder. This edition targets
**Raspberry Pi Zero W**. It uses the ARMv6 hard-float OpenRC Stage 3, a
precompiled Raspberry Pi `kernel.img`, and the matching kernel modules.

## Disk size and capacity

The raw image is exactly **3584 MiB (3.5 GiB, 3,758,096,384 bytes)**,
smaller than the nominal 4,000,000,000-byte capacity of a 4 GB SD card.
MBR partitions: 256 MiB FAT32 boot and approximately 3.24 GiB ext4 root.
The previous installation reported 1.9 GiB used, so this should leave room;
the builder also requires at least 256 MiB free at final validation.
Build-time Portage temporary files are bind-mounted outside the disk image.
The final image removes downloaded distfiles and generated binary packages.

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
**prerelease**. The repository must allow GitHub Actions to create releases.

## Before the first boot

On a trusted Linux machine generate a password hash with `openssl passwd -6`.
Put the one-line `$6$...` hash in `root-password.sha512` on the FAT boot
partition. Root is locked until the OpenRC provisioning service processes it.

To configure Wi-Fi, create `wifi.conf` on the FAT boot partition:

```ini
SSID=YourNetworkName
PSK=YourWiFiPassphrase
```

The boot service writes `/etc/wpa_supplicant/wpa_supplicant.conf`, removes the
commented plaintext PSK, and deletes the boot provisioning file. It runs
before the default runlevel `wpa_supplicant` service. The image uses
`net.ifnames=0`, so onboard Wi-Fi should appear as `wlan0`.

Do not publish Wi-Fi credentials or password hashes. SSH is not enabled by
default. A 4 GB card is nominally sufficient, but check its real capacity.

## Validation and limitations

The previous ARMv6 build was tested on a Raspberry Pi 1 B+, **not yet on Zero W**.
The new smaller image and first-boot Wi-Fi still require hardware testing.
This build uses live upstream firmware and Portage sources; pin versions and
verify signatures before treating releases as reproducible production images.
