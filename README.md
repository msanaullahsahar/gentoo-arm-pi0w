# Gentoo ARMv6 OpenRC for Raspberry Pi Zero W

A Gentoo Linux disk image for the Raspberry Pi Zero W, built for the ARMv6j hard-float architecture with OpenRC. The image includes networking, SSH, Raspberry Pi firmware, and a first-boot provisioning service for the root password and Wi-Fi configuration.

> **Experimental image:** Onboarding Wi-Fi and boot behavior should be validated on the target hardware before relying on the image in production.

## Hardware and image details

- **Target:** Raspberry Pi Zero W
- **Architecture:** ARMv6j hard float (`CHOST=armv6j-hardfloat-linux-gnueabi`)
- **Init system:** OpenRC
- **Enabled services:** `sshd`, `dhcpcd`, `wpa_supplicant`, and `chronyd`
- **Hostname:** `gentoo-rpi`
- **Disk layout:** FAT32 boot partition and ext4 root partition
- **Default image size:** 6 GiB (2,048 MiB minimum)
- **Serial console:** UART at 115200 baud on `ttyAMA0`

The boot partition contains Raspberry Pi firmware, the kernel, configuration files, and provisioning input files. The root partition uses the disk's `PARTUUID` values for mounting.

## Included software

The build installs the following packages:

- OpenSSH server
- `wpa_supplicant`, `iw`, and `dhcpcd`
- Chrony for time synchronization
- lm-sensors
- htop
- neofetch

Raspberry Pi firmware is validated during the build, including the Broadcom 43430 wireless and Bluetooth firmware files used by the Raspberry Pi Zero W.

## Prepare the SD card

1. Download [`Gentoo-PiZeroW-ARMv6-OpenRC.img.xz`](https://github.com/msanaullahsahar/gentoo-arm-pi0w/releases/latest/download/Gentoo-PiZeroW-ARMv6-OpenRC.img.xz) and [`SHA256SUMS`](https://github.com/msanaullahsahar/gentoo-arm-pi0w/releases/latest/download/SHA256SUMS) from the [latest GitHub release](https://github.com/msanaullahsahar/gentoo-arm-pi0w/releases/latest).
2. Verify the compressed image, if possible:

   ```sh
   sha256sum -c SHA256SUMS
   ```

3. Write the image to a microSD card using Raspberry Pi Imager, Etcher, or another disk-imaging utility.

When using the Linux `dd` utility, identify the SD card device carefully. The following example assumes `/dev/sdX`; replace it with the actual removable-device path.

```sh
xzcat Gentoo-PiZeroW-ARMv6-OpenRC.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

> **Warning:** Writing an image destroys all existing data on the selected device. Do not specify a device containing the host system or another mounted disk.

## Configure the first boot

Before ejecting the card, mount its FAT32 `boot` partition and edit or create the following files.

### 1. Set the root password

Run this command on a trusted Linux computer:

```sh
openssl passwd -6
```

Enter a strong password when prompted. Copy the complete one-line hash beginning with `$6$` into a file named `root-password.sha512` on the `boot` partition:

```text
$6$<salt-and-hash-output>
```

The first-boot OpenRC service applies the hash with `usermod`, enables the root account for SSH access, and deletes `root-password.sha512` after a successful update.

SSH password authentication and root login are enabled by default. Change the password immediately after the first login and configure SSH key authentication. Restrict or disable direct root login when the device is exposed to an untrusted network.

### 2. Configure Wi-Fi

Replace or create `wpa_supplicant.conf` on the FAT32 `boot` partition with a configuration like this:

```ini
ctrl_interface=/var/run/wpa_supplicant
update_config=1
country=US

network={
    ssid="YOUR-WIFI-NAME"
    psk="YOUR-WIFI-PASSWORD"
}
```

Set `country` to the two-letter ISO 3166-1 country code for the region in which the Pi will operate. Keep the file permissioned appropriately on the host and remove the plaintext password after provisioning if the file remains accessible on the SD card.

At boot, the provisioning service validates that a usable network block is present, atomically copies the configuration to `/etc/wpa_supplicant/wpa_supplicant.conf`, and deletes the boot-partition copy after a successful import.

To change Wi-Fi networks later, place a valid `wpa_supplicant.conf` on the FAT32 `boot` partition and reboot. The service imports the new configuration before `wpa_supplicant` starts.

## First boot

1. Safely eject the SD card from the computer.
2. Insert it into the Raspberry Pi Zero W.
3. Connect power and wait for boot and network initialization.
4. Monitor the serial console at 115200 baud if needed:

   ```text
   console: ttyAMA0
   baud:    115200
   ```

   UART is enabled in `config.txt`, and the serial login is configured in `/etc/inittab`.

5. Find the Pi's DHCP address from your router or DHCP server.
6. Connect over SSH:

   ```sh
   ssh root@<pi-address>
   ```

The provisioning service runs in OpenRC's boot runlevel before the networking and SSH services start. If the root hash or Wi-Fi file is valid, its changes are applied before normal login and network access.

## Verify the system

After logging in, check the networking and SSH services:

```sh
rc-status default
rc-service wpa_supplicant status
rc-service dhcpcd status
rc-service sshd status
```

Check the wireless interface and address:

```sh
ip addr show wlan0
wpa_cli -i wlan0 status
```

Useful system utilities include `htop`, `sensors`, `chronyc`, and `neofetch`.

## Troubleshooting

### The root password was not applied

- Ensure `root-password.sha512` contains exactly one line beginning with `$6$`.
- Remove carriage returns or extra output from the file.
- Check provisioning output during boot:

  ```sh
  dmesg | grep rpi-firstboot
  ```

- Reinsert a valid hash and reboot; an invalid or missing hash is not removed by the service.

### Wi-Fi does not connect

- Verify the ISO country code, SSID, and password in `wpa_supplicant.conf`.
- Check the boot provisioning log and service status:

  ```sh
  dmesg | grep rpi-firstboot
  rc-service wpa_supplicant status
  wpa_cli -i wlan0 status
  ```

- Confirm that the network is not restricted to an unsupported Wi-Fi mode or band.
- After correcting the file on the boot partition, reboot the Pi so provisioning runs before Wi-Fi starts.

### The Pi cannot be reached over SSH

- Confirm that `sshd`, `dhcpcd`, and `wpa_supplicant` are enabled in the default runlevel.
- Verify that DHCP assigned an address to the Pi.
- Connect through the serial console if the network address is unknown or SSH is inaccessible.

## Build the image

The image builder must run in a privileged Linux environment because it creates loop-mounted disk partitions.

### Prerequisites

- Linux host with Docker
- Docker with privileged container support
- Approximately 6 GiB or more of free disk space
- Internet access for Gentoo Stage 3, Portage, firmware, and package downloads

### Build with Docker

```sh
docker build -t gentoo-rpi-builder -f Docker/Dockerfile .
mkdir -p output

docker run --rm --privileged --network host \
  -v "$PWD:/work" -w /work \
  gentoo-rpi-builder scripts/build-image.sh
```

The build produces:

```text
output/Gentoo-PiZeroW-ARMv6-OpenRC.img.xz
```

The build script can be customized with environment variables:

- `IMAGE_SIZE_MB`: final image size in MiB; minimum `2048`, default `6144`
- `STAGE_OVERRIDE`: explicit Gentoo ARMv6 Stage 3 archive path
- `STAGE_BASE`: Gentoo Stage 3 autobuild base URL

For example:

```sh
docker run --rm --privileged --network host \
  -e IMAGE_SIZE_MB=8192 \
  -v "$PWD:/work" -w /work \
  gentoo-rpi-builder scripts/build-image.sh
```

The GitHub Actions workflow also validates shell scripts, verifies the Stage 3 and firmware hashes, creates the disk image, tests the `.xz` archive, and uploads the image plus `SHA256SUMS` as a workflow artifact.

## Repository layout

```text
Docker/Dockerfile                 Builder environment
config/config.txt                 Raspberry Pi boot configuration
config/make.conf                 Gentoo ARMv6 compiler and Portage settings
scripts/build-image.sh            Creates and validates the disk image
scripts/configure-firstboot.sh    Configures OpenRC and provisioning
scripts/install-arm-packages.sh   Installs packages in the ARMv6 environment
scripts/install-firmware.sh       Downloads and validates Raspberry Pi firmware
.github/workflows/               Automated image build workflow
```

## Notes and limitations

- The image is experimental and has not been certified for general production use.
- Wi-Fi behavior and firmware compatibility must be validated on the specific Raspberry Pi and network hardware.
- Password authentication is enabled for initial setup; use SSH keys and harden the configuration for an Internet-facing deployment.
- `config.txt` disables Bluetooth and enables the UART console.
- The build automatically uses the latest ARMv6j OpenRC Stage 3 found in the Gentoo autobuild index unless `STAGE_OVERRIDE` is set.
