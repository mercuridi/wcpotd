# wcpotd

Update a Linux Mint Cinnamon desktop to Wikimedia Commons' Picture of the Day.
Downloaded images and their attribution metadata are kept in
`/usr/share/backgrounds/iotd`.

## Install

Clone this repository, then run:

```sh
cd wcpotd
./install.sh
```

The installer copies the updater to `~/.local`, enables a systemd **user** timer
for local midnight, adds a Cinnamon login startup entry, and immediately runs an
update. It also installs a system timer and a boot service that prepares the
image before LightDM starts. The installer asks for `sudo` to configure those
system services and LightDM.

The image archive is `/usr/share/backgrounds/iotd/YYYY-MM-DD.<extension>`. A
same-name JSON file stores the Commons file link, artist, license, and
description when available. The installer moves images from the previous
`~/Pictures/wallpapers/iotd` archive into the shared collection. The updater
requests thumbnails at the display width recorded during install.

The installer registers `/usr/share/backgrounds/iotd` in Cinnamon's per-user
background folder list (`~/.config/cinnamon/backgrounds/user-folders.lst`). It
appears as **iotd** in the Cinnamon Backgrounds browser. The system boot service
publishes a readable `.current` image before the LightDM dependency starts, so
the login screen can show today's image before authentication. If networking is
unavailable at boot, LightDM still starts and keeps the last published image;
the Cinnamon login startup can catch up after authentication. Existing Slick
Greeter settings are backed up and restored on uninstall.

## Requirements

- Linux Mint Cinnamon (X11)
- Python 3, systemd services, `gsettings`, `xrandr`, and `sudo` for install
- Network access to Wikimedia Commons

If `xrandr` is missing, install it with `sudo apt install x11-xserver-utils`.
For unusual display setups, set `WCPOTD_WIDTH` to a pixel width before running
the updater. The active display width is detected automatically otherwise.

## Run manually

```sh
~/.local/bin/wcpotd
```

View timer status and recent logs:

```sh
systemctl --user status wcpotd.timer
journalctl --user -u wcpotd.service
```

The pre-login fetch service is managed system-wide:

```sh
systemctl status wcpotd-fetch.timer
sudo journalctl -u wcpotd-boot.service -u wcpotd-fetch.service
```

## Uninstall

From the cloned repository, run:

```sh
./install.sh --uninstall
```

This removes the updater, system and user timers, boot dependency, and login
entry. It keeps the wallpaper archive. If the installer added the `iotd` folder
to Cinnamon's user folder list, uninstall removes that entry too. It restores
any prior Slick Greeter settings; the greeter returns to Mint's configured
default when it next starts.

## Pause and resume

To stop automatic updates and the boot-time fetch while keeping the updater
installed and the archive browsable, run:

```sh
./install.sh --disable
```

To resume midnight, boot-time, and login updates, run:

```sh
./install.sh --enable
```

Enabling also runs an update immediately. The `iotd` folder and last image
remain available while updates are paused.

## Notes

- The updater uses the computer's local calendar date.
- It keeps existing files and does not download the same date's image twice.
- If Commons is unreachable or today's selection is not available yet, the
  script exits with an error and leaves the current wallpaper in place.
- This repository contains code only; downloaded Commons images remain local.
