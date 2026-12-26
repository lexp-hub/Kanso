#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $EUID -ne 0 ]]; then
    echo "Please run install.sh with sudo: sudo ./install.sh"
    exit 1
fi

echo "==> Installing Kanso DE binaries..."
install -Dm755 "$ROOT_DIR/bin/kanso-session"   /usr/local/bin/kanso-session
install -Dm755 "$ROOT_DIR/bin/kanso-autostart" /usr/local/bin/kanso-autostart
install -Dm755 "$ROOT_DIR/bin/kanso-overview"  /usr/local/bin/kanso-overview

if command -v cargo >/dev/null 2>&1 && [[ -f "$ROOT_DIR/src/kanso/Cargo.toml" ]]; then
    echo "==> Building unified kanso binary (Rust: dash + tiler + IPC)..."
    cargo build --release --manifest-path "$ROOT_DIR/src/kanso/Cargo.toml"
    install -Dm755 "$ROOT_DIR/src/kanso/target/release/kanso" /usr/local/bin/kanso
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-dash
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-control
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-settings
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-files
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-editor
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-term
    ln -sf /usr/local/bin/kanso /usr/local/bin/kanso-tiler
else
    install -Dm755 "$ROOT_DIR/bin/kanso-tiler" /usr/local/bin/kanso-tiler
fi

echo "==> Installing Kanso DE system configs (/etc/kanso)..."
mkdir -p /etc/kanso/hypr /etc/kanso/waybar /etc/kanso/rofi /etc/kanso/swaync
install -Dm644 "$ROOT_DIR/assets/wallpaper"           /etc/kanso/wallpaper
install -Dm644 "$ROOT_DIR/assets/kanso-de.svg"        /usr/share/icons/hicolor/scalable/apps/kanso-de.svg
install -Dm644 "$ROOT_DIR/config/hypr/kanso.lua"      /etc/kanso/hypr/.kanso.lua.tmp
mv -f /etc/kanso/hypr/.kanso.lua.tmp /etc/kanso/hypr/kanso.lua
install -Dm644 "$ROOT_DIR/config/hypr/hyprpaper.conf" /etc/kanso/hypr/hyprpaper.conf
install -Dm644 "$ROOT_DIR/config/hypr/hyprlock.conf"  /etc/kanso/hypr/hyprlock.conf
install -Dm644 "$ROOT_DIR/config/hypr/hypridle.conf"  /etc/kanso/hypr/hypridle.conf
install -Dm644 "$ROOT_DIR/config/waybar/config.jsonc" /etc/kanso/waybar/config.jsonc
install -Dm644 "$ROOT_DIR/config/waybar/style.css"    /etc/kanso/waybar/style.css
install -Dm644 "$ROOT_DIR/config/rofi/kanso.rasi"     /etc/kanso/rofi/kanso.rasi
install -Dm644 "$ROOT_DIR/config/swaync/config.json"  /etc/kanso/swaync/config.json
install -Dm644 "$ROOT_DIR/config/swaync/style.css"    /etc/kanso/swaync/style.css

echo "==> Registering GDM Wayland session & XDG portals..."
install -Dm644 "$ROOT_DIR/session/kanso.desktop"               /usr/share/wayland-sessions/kanso.desktop
install -Dm644 "$ROOT_DIR/session/kanso-portals.conf"          /usr/share/xdg-desktop-portal/kanso-portals.conf
install -Dm644 "$ROOT_DIR/session/org.kansode.Settings.desktop" /usr/local/share/applications/org.kansode.Settings.desktop
install -Dm644 "$ROOT_DIR/session/org.kansode.Terminal.desktop" /usr/local/share/applications/org.kansode.Terminal.desktop
install -Dm644 "$ROOT_DIR/session/org.kansode.Files.desktop"    /usr/local/share/applications/org.kansode.Files.desktop
install -Dm644 "$ROOT_DIR/session/org.kansode.Editor.desktop"   /usr/local/share/applications/org.kansode.Editor.desktop

echo "==> Kanso DE installed! Select 'Kanso' in GDM to log in."
