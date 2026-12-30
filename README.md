# wcpotd

Update a Linux Mint Cinnamon desktop to Wikimedia Commons' Picture of the Day.
Each downloaded image and its attribution metadata are kept in
`~/Pictures/wallpapers/iotd`.

## Install

Clone this repository, then run:

```sh
cd wcpotd
./install.sh
```

The installer copies the updater to `~/.local`, enables a systemd **user** timer
for local midnight, adds a Cinnamon login startup entry, and immediately runs an
update. It asks for `sudo` once to configure LightDM and create a shared,
greeter-readable current-image file. When the computer is off at midnight,
the startup entry fetches the current day's image on the next Cinnamon login.
If the user systemd manager was stopped across the missed time, the timer is
persistent and also catches up when it starts. If the immediate update cannot
finish because the desktop or network is unavailable, the installer leaves the
timer enabled and prints a manual retry command.

The image archive lives outside the repository at
`~/Pictures/wallpapers/iotd/YYYY-MM-DD.<extension>`. A same-name JSON file
stores the Commons file link, artist, license, and description when available.
The updater asks Commons for a thumbnail at the active display width, then
Cinnamon uses its `zoom` picture mode.

The installer registers `~/Pictures/wallpapers/iotd` in Cinnamon's per-user
background folder list (`~/.config/cinnamon/backgrounds/user-folders.lst`). The
folder appears as **iotd** in the Cinnamon Backgrounds browser, and the browser
can show all downloaded daily images. Images stay in the user's home directory;
the installer keeps this archive separate from the greeter's copy. To let the
pre-login Slick Greeter display the latest image, the updater also
atomically publishes a readable copy at `/usr/share/backgrounds/iotd/.current`.
Slick Greeter is configured in `/etc/lightdm/slick-greeter.conf` to use that path.
The installer does not restart LightDM, so the new setting takes effect when
the greeter next starts (for example, at the next reboot or display-manager
restart). If a Slick Greeter config already exists, the installer backs it up
and restores it on uninstall.

## Requirements

- Linux Mint Cinnamon (X11)
- Python 3, systemd user services, `gsettings`, `xrandr`, and `sudo` for initial
  LightDM setup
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

## Uninstall

From the cloned repository, run:

```sh
./install.sh --uninstall
```

This removes the installed updater, timer, and login entry. It keeps the
wallpaper archive. If the installer added the `iotd` folder to Cinnamon's user
folder list, uninstall removes that entry too. It also removes wcpotd's LightDM
configuration and shared current-image copy; the greeter returns to Mint's
configured default when it next starts.

## Pause and resume

To stop automatic updates but keep the updater installed and the archive
browsable, run:

```sh
./install.sh --disable
```

To resume midnight and login updates, run:

```sh
./install.sh --enable
```

Enabling also runs an update immediately. The `iotd` folder remains available
in Cinnamon Backgrounds while updates are paused. You can also control only the
midnight timer with `systemctl --user disable --now wcpotd.timer` and
`systemctl --user enable --now wcpotd.timer`, but the installer commands also
update the login startup entry.

## Notes

- The updater uses the computer's local calendar date.
- It keeps existing files and does not download the same date's image twice.
- If Commons is unreachable or today's selection is not available yet, the
  script exits with an error and leaves the current wallpaper in place.
- This repository contains code only; downloaded Commons images remain local.
