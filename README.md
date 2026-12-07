<div align="center">
  <h1>Kanso (<code>kansoDE</code>)</h1>
  <p align="center">
    <strong>Minimalist Wayland Desktop Environment for Linux — Floating-First Ergonomics, Native Rust/GTK4 Apps &amp; Hyprland Visuals</strong>
  </p>
  <p align="center">
    <a href="https://lexp-hub.github.io/Kanso/"><strong>📖 Official Documentation &amp; Installation Guide &rarr;</strong></a>
  </p>
  <p align="center">
    <img src="https://img.shields.io/badge/Core-Unified_Rust_%2B_GTK4-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + GTK4" />
    <img src="https://img.shields.io/badge/Compositor-Hyprland_0.57%2B_(Lua)-58E1FF?style=flat-square&logo=hyprland&logoColor=white" alt="Hyprland" />
    <img src="https://img.shields.io/badge/Shell-Quickshell-88C0D0?style=flat-square" alt="Quickshell" />
    <img src="https://img.shields.io/badge/Platform-Linux_Wayland-A8C7FA?style=flat-square&logo=linux&logoColor=white" alt="Linux Wayland" />
    <img src="https://img.shields.io/badge/License-MIT-10b981?style=flat-square" alt="License" />
  </p>
</div>

---

Kanso is a minimalist Wayland desktop environment built on **Hyprland** and **Quickshell**, designed to work across Linux distributions (tested primarily on Fedora, compatible with Arch, Debian/Ubuntu, and openSUSE). It combines floating-first window management, native Rust and GTK4 apps, a unified settings center, and smooth animations without clutter.

## System Showcase

<div align="center">
  <img src="assets/screenshots/kanso-showcase.gif" alt="Kanso Animations & UI Showcase" width="100%" />
</div>

| Desktop & Widgets | Left Sidebar & Agy AI | Quick Controls |
| :---: | :---: | :---: |
| ![Kanso Desktop](assets/screenshots/desktop-overview.png) | ![Left Sidebar](assets/screenshots/sidebar-left.png) | ![Quick Controls](assets/screenshots/quick-controls.png) |

| Kanso System Installer | Kanso Settings | Kanso Files |
| :---: | :---: | :---: |
| ![Kanso Installer](assets/screenshots/kanso-installer.png) | ![Kanso Settings](assets/screenshots/kanso-settings.png) | ![Kanso Files](assets/screenshots/kanso-files.png) |

| Kanso Software | Kanso Documents |
| :---: | :---: |
| ![Kanso Software](assets/screenshots/kanso-software.png) | ![Kanso Documents](assets/screenshots/kanso-docs.png) |

## Highlights

- **Unified Rust Binary (`kanso`)**: Single LTO-compiled binary providing `kanso-tiler` (floating/snap manager), `kanso-term` (VTE4 terminal), `kanso-editor`, `kanso-control`, and `kanso-dash`.
- **Floating-First Ergonomics**: Windows open floating and centered by default; snapping left/right/up/quarters records the pre-snap rectangle so `Super + Down` restores the exact original geometry.
- **Quickshell Control Center & Apps**: Unified Settings (`kanso-settings-ui`), File Manager (`kanso-files` with bookmarks, storage analyzer & `FileManager1` D-Bus integration), Software Manager (`kanso-software` for RPM, Flatpak & Snap), Disks (`kanso-disks`), and a full 6-step **GUI Installer** (`kanso-installer`).
- **Native Hyprland 0.57+ Lua Compositor**: Kawase glass blur, smooth bezier animations, rounded corners, and sub-millisecond `.socket.sock` IPC.

## Quick Start

```bash
git clone https://github.com/lexp-hub/Kanso.git
cd Kanso
qs -p config/quickshell/ii-overrides/installer.qml   # Guided GUI Installer
# or run ./install.sh directly
```

Select **Kanso** from your display manager (GDM, SDDM, etc.) on your next login.

For full documentation, manual installation across distros, and Hyprland Lua reference, visit **[lexp-hub.github.io/Kanso](https://lexp-hub.github.io/Kanso/)** or see [DOCUMENTATION.md](DOCUMENTATION.md).

---

## Credits

- **Creator & Maintainer**: [lexproj](https://github.com/lexp-hub)
- **Compositor**: Hyprland
- **Shell Runtime**: Quickshell
- **UI Toolkit**: GTK4 / Libadwaita

## License

MIT
