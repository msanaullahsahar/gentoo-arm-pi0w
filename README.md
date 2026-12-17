# Gentoo ARMv6 OpenRC for Raspberry Pi Zero W

## Prepare SD card
Download gentoo arm image for pi zero w from latest release. Burn the image to SD card using your preferred method.

## Before the first boot
1. Configure root password: On a trusted Linux machine generate a password hash with `openssl passwd -6`. Put the one-line `$6$...` hash in `root-password.sha512` on the FAT boot
partition. Root is locked until the OpenRC provisioning service processes it.

2: Configure Wi-Fi: Create `wpa_supplicant.conf` on the FAT boot partition with following contents:

```ini
ctrl_interface=/var/run/wpa_supplicant
update_config=1
country=PK

network={
    ssid="YOUR-SSID"
    psk="YOUR-PASSSWORD"
}
```

## Boot your Pi
Put the SD card in your Pi. watch serial for boot messages. SSH to your pi using its IP address.
