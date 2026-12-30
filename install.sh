#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="${HOME}/.local/lib/wcpotd"
BIN_DIR="${HOME}/.local/bin"
UNIT_DIR="${HOME}/.config/systemd/user"
AUTOSTART_DIR="${HOME}/.config/autostart"
WALLPAPER_DIR="/usr/share/backgrounds/iotd"
LEGACY_WALLPAPER_DIR="${HOME}/Pictures/wallpapers/iotd"
USER_BACKGROUND_DIR="${HOME}/.config/cinnamon/backgrounds"
USER_FOLDERS_FILE="${USER_BACKGROUND_DIR}/user-folders.lst"
LOGIN_WALLPAPER_DIR="/usr/share/backgrounds/iotd"
LOGIN_WALLPAPER="${LOGIN_WALLPAPER_DIR}/.current"
LIGHTDM_CONFIG="/etc/lightdm/slick-greeter.conf"
OLD_GTK_LIGHTDM_CONFIG="/etc/lightdm/lightdm-gtk-greeter.conf.d/99_wcpotd.conf"
LIGHTDM_BACKUP="/var/lib/wcpotd/slick-greeter.conf.original"
SYSTEM_APP_DIR="/usr/local/lib/wcpotd"
SYSTEM_UNIT_DIR="/etc/systemd/system"
BOOT_SERVICE="${SYSTEM_UNIT_DIR}/wcpotd-boot.service"
FETCH_SERVICE="${SYSTEM_UNIT_DIR}/wcpotd-fetch.service"
FETCH_TIMER="${SYSTEM_UNIT_DIR}/wcpotd-fetch.timer"
LIGHTDM_DROPIN_DIR="${SYSTEM_UNIT_DIR}/lightdm.service.d"
LIGHTDM_DROPIN="${LIGHTDM_DROPIN_DIR}/90-wcpotd.conf"

write_autostart() {
    mkdir -p "${AUTOSTART_DIR}"
    cat > "${AUTOSTART_DIR}/wcpotd.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Wikimedia Picture of the Day wallpaper
Comment=Apply today's Commons Picture of the Day when Cinnamon starts
Exec=/bin/sh -c "systemctl --user import-environment DISPLAY XAUTHORITY XDG_CURRENT_DESKTOP DBUS_SESSION_BUS_ADDRESS; exec \"\$HOME/.local/bin/wcpotd\""
Terminal=false
X-GNOME-Autostart-enabled=true
EOF
}

add_background_folder() {
    mkdir -p "${USER_BACKGROUND_DIR}" "${WALLPAPER_DIR}"
    touch "${USER_FOLDERS_FILE}"
    if [[ -f "${APP_DIR}/registered-iotd-folder" ]]; then
        local temp_file
        temp_file="$(mktemp)"
        grep -Fxv "${LEGACY_WALLPAPER_DIR}" "${USER_FOLDERS_FILE}" > "${temp_file}" || true
        cat "${temp_file}" > "${USER_FOLDERS_FILE}"
        rm -f "${temp_file}"
    fi
    if ! grep -Fxq "${WALLPAPER_DIR}" "${USER_FOLDERS_FILE}"; then
        printf '%s\n' "${WALLPAPER_DIR}" >> "${USER_FOLDERS_FILE}"
        touch "${APP_DIR}/registered-iotd-folder"
    fi
}

setup_login_background() {
    local user_group
    user_group="$(id -gn)"
    if sudo test -f "${LIGHTDM_CONFIG}" && ! sudo test -f "${LIGHTDM_BACKUP}"; then
        sudo install -d -m 0755 /var/lib/wcpotd
        sudo install -m 0644 "${LIGHTDM_CONFIG}" "${LIGHTDM_BACKUP}"
    fi
    sudo install -d -o root -g "${user_group}" -m 2775 "${LOGIN_WALLPAPER_DIR}"
    sudo chown root:"${user_group}" "${LOGIN_WALLPAPER_DIR}"
    sudo chmod 2775 "${LOGIN_WALLPAPER_DIR}"
    if ! sudo test -e "${WALLPAPER_DIR}/.wcpotd.lock"; then
        sudo install -o root -g "${user_group}" -m 0660 /dev/null "${WALLPAPER_DIR}/.wcpotd.lock"
    fi
    if [[ -d "${LEGACY_WALLPAPER_DIR}" ]]; then
        shopt -s nullglob dotglob
        local old_file new_file
        for old_file in "${LEGACY_WALLPAPER_DIR}"/*; do
            [[ -f "${old_file}" ]] || continue
            new_file="${WALLPAPER_DIR}/${old_file##*/}"
            if [[ -e "${new_file}" ]]; then
                if cmp -s -- "${old_file}" "${new_file}"; then rm -f -- "${old_file}"; fi
            else
                mv -- "${old_file}" "${new_file}"
            fi
        done
        rmdir "${LEGACY_WALLPAPER_DIR}" 2>/dev/null || true
    fi
    if ! sudo test -e "${LOGIN_WALLPAPER}"; then
        sudo install -o root -g root -m 0644 \
            /usr/share/backgrounds/linuxmint/default_background.jpg "${LOGIN_WALLPAPER}"
    fi
    printf '[Greeter]\nbackground=%s\ndraw-user-backgrounds=false\n' "${LOGIN_WALLPAPER}" | sudo tee "${LIGHTDM_CONFIG}" >/dev/null
    sudo chmod 0644 "${LIGHTDM_CONFIG}"
    sudo rm -f "${OLD_GTK_LIGHTDM_CONFIG}"
}

install_system_services() {
    local screen_width
    screen_width="$(/usr/bin/python3 "${SCRIPT_DIR}/wcpotd.py" --screen-width 2>/dev/null || true)"
    if [[ ! "${screen_width}" =~ ^[0-9]+$ ]]; then screen_width=1920; fi
    sudo install -D -m 0644 "${SCRIPT_DIR}/wcpotd.py" "${SYSTEM_APP_DIR}/wcpotd.py"
    printf 'WCPOTD_WIDTH=%s\nWCPOTD_API_TIMEOUT=8\nWCPOTD_DOWNLOAD_TIMEOUT=20\n' "${screen_width}" | sudo tee /etc/default/wcpotd >/dev/null
    sudo install -d -m 0755 "${LIGHTDM_DROPIN_DIR}"
    sudo tee "${BOOT_SERVICE}" >/dev/null <<'EOF'
[Unit]
Description=Prepare Wikimedia Picture of the Day before the login screen
Wants=network-online.target
After=network-online.target
Before=lightdm.service

[Service]
Type=oneshot
EnvironmentFile=-/etc/default/wcpotd
ExecStart=/usr/bin/python3 /usr/local/lib/wcpotd/wcpotd.py --download-only
TimeoutStartSec=45
RemainAfterExit=yes
EOF
    sudo tee "${FETCH_SERVICE}" >/dev/null <<'EOF'
[Unit]
Description=Fetch Wikimedia Picture of the Day
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
EnvironmentFile=-/etc/default/wcpotd
ExecStart=/usr/bin/python3 /usr/local/lib/wcpotd/wcpotd.py --download-only
TimeoutStartSec=45
EOF
    sudo tee "${FETCH_TIMER}" >/dev/null <<'EOF'
[Unit]
Description=Fetch Wikimedia Picture of the Day daily

[Timer]
OnCalendar=*-*-* 00:00:00
Persistent=true
Unit=wcpotd-fetch.service

[Install]
WantedBy=timers.target
EOF
    sudo tee "${LIGHTDM_DROPIN}" >/dev/null <<'EOF'
[Unit]
Wants=wcpotd-boot.service
After=wcpotd-boot.service
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable --now wcpotd-fetch.timer
    sudo systemctl start wcpotd-boot.service
}

remove_background_folder_if_managed() {
    if [[ -f "${APP_DIR}/registered-iotd-folder" && -f "${USER_FOLDERS_FILE}" ]]; then
        local temp_file
        temp_file="$(mktemp)"
        grep -Fxv -e "${WALLPAPER_DIR}" -e "${LEGACY_WALLPAPER_DIR}" "${USER_FOLDERS_FILE}" > "${temp_file}" || true
        cat "${temp_file}" > "${USER_FOLDERS_FILE}"
        rm -f "${temp_file}"
    fi
}

run_now() {
    if "${BIN_DIR}/wcpotd"; then
        return 0
    fi
    echo "wcpotd is installed and scheduled, but the immediate update did not complete. Run ~/.local/bin/wcpotd from Cinnamon to retry." >&2
}

if [[ "${1:-}" == "--uninstall" ]]; then
    systemctl --user disable --now wcpotd.timer 2>/dev/null || true
    sudo systemctl disable --now wcpotd-fetch.timer 2>/dev/null || true
    sudo systemctl stop wcpotd-boot.service 2>/dev/null || true
    remove_background_folder_if_managed
    if sudo test -f "${LIGHTDM_BACKUP}"; then
        sudo install -m 0644 "${LIGHTDM_BACKUP}" "${LIGHTDM_CONFIG}"
        sudo rm -f "${LIGHTDM_BACKUP}"
    else
        sudo rm -f "${LIGHTDM_CONFIG}"
    fi
    sudo rm -f "${OLD_GTK_LIGHTDM_CONFIG}" "${LOGIN_WALLPAPER}" \
        "${BOOT_SERVICE}" "${FETCH_SERVICE}" "${FETCH_TIMER}" "${LIGHTDM_DROPIN}" /etc/default/wcpotd
    sudo rm -f "${SYSTEM_APP_DIR}/wcpotd.py"
    sudo rmdir "${SYSTEM_APP_DIR}" "${LIGHTDM_DROPIN_DIR}" 2>/dev/null || true
    sudo rmdir /var/lib/wcpotd 2>/dev/null || true
    sudo systemctl daemon-reload
    rm -f "${UNIT_DIR}/wcpotd.service" "${UNIT_DIR}/wcpotd.timer" \
        "${AUTOSTART_DIR}/wcpotd.desktop" "${BIN_DIR}/wcpotd"
    rm -rf "${APP_DIR}"
    systemctl --user daemon-reload
    echo "wcpotd removed. Your archived wallpapers were kept in /usr/share/backgrounds/iotd."
    exit 0
fi

if [[ "${1:-}" == "--disable" ]]; then
    systemctl --user disable --now wcpotd.timer
    sudo systemctl disable --now wcpotd-fetch.timer
    sudo rm -f "${LIGHTDM_DROPIN}"
    sudo systemctl daemon-reload
    rm -f "${AUTOSTART_DIR}/wcpotd.desktop"
    echo "wcpotd paused. Your archive and Cinnamon background collection remain available. Run ./install.sh --enable to resume."
    exit 0
fi

if [[ "${1:-}" == "--enable" ]]; then
    if [[ ! -x "${BIN_DIR}/wcpotd" || ! -f "${UNIT_DIR}/wcpotd.timer" ]]; then
        echo "wcpotd is not installed. Run ./install.sh first." >&2
        exit 1
    fi
    sudo -v
    setup_login_background
    install_system_services
    add_background_folder
    write_autostart
    systemctl --user daemon-reload
    systemctl --user enable --now wcpotd.timer
    echo "wcpotd resumed. It will update at midnight and on Cinnamon login."
    run_now
    exit 0
fi

if [[ -n "${1:-}" ]]; then
    echo "Usage: $0 [--enable|--disable|--uninstall]" >&2
    exit 2
fi

if ! command -v systemctl >/dev/null || ! command -v gsettings >/dev/null; then
    echo "This installer needs systemd user services and gsettings (Linux Mint Cinnamon)." >&2
    exit 1
fi
if ! command -v sudo >/dev/null; then
    echo "Installing the LightDM login background needs sudo." >&2
    exit 1
fi
sudo -v
setup_login_background

mkdir -p "${APP_DIR}" "${BIN_DIR}" "${UNIT_DIR}" "${AUTOSTART_DIR}"
add_background_folder
install -m 0644 "${SCRIPT_DIR}/wcpotd.py" "${APP_DIR}/wcpotd.py"
sudo install -D -m 0644 "${SCRIPT_DIR}/wcpotd.py" "${SYSTEM_APP_DIR}/wcpotd.py"
cat > "${BIN_DIR}/wcpotd" <<'EOF'
#!/usr/bin/env bash
exec /usr/bin/python3 /usr/local/lib/wcpotd/wcpotd.py "$@"
EOF
chmod 0755 "${BIN_DIR}/wcpotd"

cat > "${UNIT_DIR}/wcpotd.service" <<'EOF'
[Unit]
Description=Update Cinnamon wallpaper to Wikimedia Commons Picture of the Day
After=graphical-session.target

[Service]
Type=oneshot
ExecStart=%h/.local/bin/wcpotd
EOF

cat > "${UNIT_DIR}/wcpotd.timer" <<'EOF'
[Unit]
Description=Update Wikimedia Commons Picture of the Day wallpaper daily

[Timer]
OnCalendar=*-*-* 00:00:00
Persistent=true
Unit=wcpotd.service

[Install]
WantedBy=timers.target
EOF

write_autostart
install_system_services

systemctl --user daemon-reload
systemctl --user enable --now wcpotd.timer
run_now
echo "Installed. The wallpaper will update daily at midnight and on Cinnamon login."
echo "Archive: /usr/share/backgrounds/iotd"
echo "The iotd folder is registered with Cinnamon Backgrounds."
