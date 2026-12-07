#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $EUID -ne 0 ]]; then
    echo "Please run with sudo: sudo ./install-host.sh"
    exit 1
fi

echo "==> Installing Kanso DE dependencies on Fedora..."
dnf copr enable -y lionheartp/Hyprland || true
dnf install -y \
    hyprland hyprland-guiutils hyprlock hypridle hyprsunset hyprpolkitagent \
    xdg-desktop-portal-hyprland xdg-desktop-portal-gtk \
    quickshell qt6-qt5compat qt6-qtmultimedia qt6-qtpositioning kf6-kirigami kf6-syntax-highlighting \
    waybar SwayNotificationCenter rofi swaybg grim slurp wl-clipboard brightnessctl playerctl \
    rust cargo gcc gtk4-devel gtk4-layer-shell-devel vte291-gtk4-devel

echo "==> Installing Kanso DE system files..."
"$ROOT_DIR/install.sh"

echo "==> Installing Kanso app icons into /usr/share/icons/hicolor..."
mkdir -p /usr/share/icons/hicolor/scalable/apps
cp -L /usr/share/icons/kora/apps/scalable/terminal.svg /usr/share/icons/hicolor/scalable/apps/org.kansode.terminal.svg || true
cp -L /usr/share/icons/kora/apps/scalable/file-manager-blue.svg /usr/share/icons/hicolor/scalable/apps/org.kansode.files.svg || true
cp -L /usr/share/icons/kora/apps/scalable/accessories-text-editor.svg /usr/share/icons/hicolor/scalable/apps/org.kansode.editor.svg || true
gtk-update-icon-cache -f /usr/share/icons/hicolor || true

echo "==> Done! Log out and select 'Kanso' in GDM."
