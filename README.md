<div align="center">
  <h1>Kanso (<code>kansoDE</code>)</h1>
  <p align="center">
    <strong>Minimalist Wayland Desktop Environment — Floating-First Ergonomics, Native Rust/GTK4 Apps &amp; Hyprland Visuals</strong>
  </p>
  <p align="center">
    <a href="https://lexp-hub.github.io/Kanso/"><strong>📖 Official Documentation &amp; Installation Guide &rarr;</strong></a>
  </p>
  <p align="center">
    <img src="https://img.shields.io/badge/Core-Unified_Rust_%2B_GTK4-DE5833?style=flat-square&logo=rust&logoColor=white" alt="Rust + GTK4" />
    <img src="https://img.shields.io/badge/Compositor-Hyprland_0.57%2B_(Lua)-58E1FF?style=flat-square&logo=hyprland&logoColor=white" alt="Hyprland" />
    <img src="https://img.shields.io/badge/Shell-Quickshell-88C0D0?style=flat-square" alt="Quickshell" />
    <img src="https://img.shields.io/badge/Target-Fedora_44%2B_%2F_GDM-51A2DA?style=flat-square&logo=fedora&logoColor=white" alt="Fedora" />
    <img src="https://img.shields.io/badge/License-MIT-10b981?style=flat-square" alt="License" />
  </p>
</div>

---

Kanso is a minimalist Wayland desktop environment that's built on Hyprland and Quickshell. It combines floating-first window management, native Rust and GTK4 apps, a unified settings center, and smooth animations in a clean Nord Frost palette. Kanso aims for speed, simplicity, and everyday usability, all without the clutter.

## Highlights

- **Unified Rust Binary (`kanso`)**: Single LTO-compiled binary providing `kanso-tiler` (floating/snap manager), `kanso-term` (VTE4 terminal), `kanso-files` (file manager with bookmarks, storage cleanup & smart folder organizer), `kanso-editor`, `kanso-settings`, `kanso-control`, and `kanso-dash`.
- **Floating-First Ergonomics**: Windows open floating and centered by default; snapping left/right/up/quarters records the pre-snap rectangle so `Super + Down` restores the exact original geometry.
- **Quickshell Control Center & Settings**: Unified Settings app (Network, Bluetooth, Displays, Power, Updates, Tablet, Software Manager & Disks), Topbar, and Dash.
- **Native Hyprland 0.57+ Lua Compositor**: Kawase glass blur, smooth bezier animations, rounded corners, and sub-millisecond `.socket.sock` IPC.

## Quick Start (Fedora)

```bash
git clone https://github.com/lexp-hub/Kanso.git
cd Kanso
./install.sh
```

Select **Kanso** from GDM/your display manager on your next login.

For architecture details, Hyprland 0.57+ Lua notes, and full keybindings reference, see [DOCUMENTATION.md](DOCUMENTATION.md). For the web documentation site, see [`web/`](web/).

---

## Credits

- **Creator & Maintainer**: [lexproj](https://github.com/lexp-hub)
- **Compositor**: Hyprland
- **Shell Runtime**: Quickshell
- **UI Toolkit**: GTK4 / Libadwaita

## License

MIT
