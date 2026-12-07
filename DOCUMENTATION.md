# KANSO DE — ARCHITECTURE & TECHNICAL DOCUMENTATION
# Minimalist Wayland Desktop Environment combining Hyprland graphics with Kanso's floating + snap tiling model.

================================================================================
TABLE OF CONTENTS
================================================================================
1. High-Level Overview
2. Session Startup & Autostart Pipeline
3. Kanso-Style Window Management (`kanso-tiler`)
4. Hyprland 0.57+ Lua Configuration Notes
5. Shell Components (Waybar, Rofi, SwayNC, Hyprlock)
6. Keybindings Reference
7. Installation & Verification

================================================================================
1. HIGH-LEVEL OVERVIEW
================================================================================
Kanso is designed for users who want Hyprland's visual polish (dual-pass Kawase
blur, smooth bezier/spring animations, rounded corners, dynamic gradient borders)
without being forced into a rigid BSP auto-tiling tree.

Key Architecture Characteristics:
- Floating-by-default policy: Every normal window opens floating instead of
  splitting the screen automatically.
- Stateful Kanso-like snapping: Snapping a window to a half, quarter, or
  maximized area records its pre-snap floating rectangle in `$XDG_RUNTIME_DIR`
  so restoring it returns the exact original size and position.
- Native Hyprland 0.57+ Lua runtime: Configuration (`kanso.lua`) and runtime
  IPC (`hyprctl dispatch hl.dsp.*`) target the Lua API introduced in Hyprland
  0.57+.
- Standard library only: `kanso-tiler` requires only Python 3 stdlib and `hyprctl`.

================================================================================
2. SESSION STARTUP & AUTOSTART PIPELINE
================================================================================
When selected in GDM, the session boots through four deterministic stages:

[GDM: /usr/share/wayland-sessions/kanso.desktop]
      │
      ▼
┌────────────────────────────────────────────────────────┐
│ Stage 1: bin/kanso-session                             │
│ • Exports XDG_CURRENT_DESKTOP=Hyprland:Kanso           │
│ • Exports Wayland hints (MOZ_ENABLE_WAYLAND, QT, GDK)  │
│ • Picks ~/.config/kanso/hypr/kanso.lua or /etc/kanso/  │
│ • exec Hyprland --config "$CONF"                       │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│ Stage 2: config/hypr/kanso.lua                         │
│ • Configures monitor, blur, shadows, animations, rules │
│ • Binds Kanso-familiar shortcuts + kanso-tiler actions │
│ • Spawns `kanso-autostart`                             │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│ Stage 3: bin/kanso-autostart (Synchronized & Idempotent│
│ • Polls `hyprctl monitors` until WAYLAND_DISPLAY is up │
│   (prevents Waybar/SwayNC from exiting during early    │
│    Lua config evaluation before Aquamarine binds)      │
│ • Starts polkit, Waybar, SwayNC, Hyprpaper, Hypridle,  │
│   and `kanso-tiler daemon` using `pgrep` guards        │
└──────────────────────────┬─────────────────────────────┘
                           │
                           ▼
┌────────────────────────────────────────────────────────┐
│ Stage 4: bin/kanso-tiler daemon                        │
│ • Connects to Hyprland `.socket2.sock`                 │
│ • Prunes closed window addresses from state JSON       │
└────────────────────────────────────────────────────────┘

================================================================================
3. KANSO-STYLE WINDOW MANAGEMENT (`kanso-tiler`)
================================================================================
`bin/kanso-tiler` acts as both a one-shot CLI (invoked by keybinds) and a
lightweight IPC cleanup daemon.

State Machine (`next_snap_action`):
- `floating` + `left`       -> save current floating rect, snap left half
- `left`     + `right`      -> restore saved floating rect (Kanso behavior)
- `right`    + `left`       -> restore saved floating rect (Kanso behavior)
- `any snap` + `up`         -> maximize within workarea (preserving saved rect)
- `any snap` + `down`       -> restore saved floating rect
- `floating` + `down`       -> no-op
- `quarter` (`top-left`, `top-right`, `bottom-left`, `bottom-right`) ->
  quarter-screen snap inside usable workarea

Workarea Calculation (`compute_workarea`):
1. Reads monitor `width`, `height`, `scale`, `transform`, and `reserved`
   insets (`[left, top, right, bottom]` reported by Waybar/panels).
2. Swaps raw dimensions if monitor rotation (`transform` 1, 3, 5, 7) is 90/270°.
3. Divides by `scale` to obtain logical pixels, subtracts `reserved` insets
   and `KANSO_GAP_OUT` (default `10`), and computes split rects with
   `KANSO_GAP_IN` (default `8`) so snapped windows keep their rounded corners
   and drop shadows visible.

================================================================================
4. HYPRLAND 0.57+ LUA CONFIGURATION NOTES
================================================================================
Hyprland 0.57+ replaced the legacy `.conf` parser and string `hyprctl dispatch`
commands with a Lua runtime:
- Config files must use `.lua` (`hl.config(...)`, `hl.bind(...)`,
  `hl.window_rule(...)`, `hl.layer_rule(...)`). Legacy `#` comments fail parsing.
- `hyprctl dispatch` evaluates Lua expressions. Commands like
  `dispatch movewindowpixel exact X Y` fail; `kanso-tiler` uses:
  * `hl.dsp.window.float({ action = 'set' })`
  * `hl.dsp.window.resize({ x = W, y = H })`
  * `hl.dsp.window.move({ x = X, y = Y })`
- `hl.exec_cmd(...)` in `kanso.lua` runs during early config parsing before
  Aquamarine finishes creating `wayland-1`. Always gate GUI daemons behind
  `kanso-autostart` so they wait for `hyprctl monitors`.

================================================================================
5. SHELL COMPONENTS
================================================================================
- Waybar (`config/waybar/config.jsonc`, `style.css`):
  Kanso-inspired top bar with Activities pill (`kanso-overview`), persistent
  workspaces, active window title, centered clock, tray, volume, network,
  battery, and SwayNC notification bell.
- Rofi (`config/rofi/kanso.rasi`, `bin/kanso-overview`):
  Combined `window,drun` mode toggled via `Super + Space` / `Super + A`.
- SwayNC (`config/swaync/config.json`, `style.css`):
  Glassmorphic notification center and Do Not Disturb panel (`Super + N`).
- Hyprpaper / Hyprlock / Hypridle (`config/hypr/`):
  Wallpaper (`/usr/share/hypr/wall0.png`), blurred lock screen (`Super + L`),
  and idle DPMS/lock timers.

================================================================================
6. KEYBINDINGS REFERENCE
================================================================================
- `Super + Space` / `Super + A`     : Toggle Activities / App & Window Overview
- `Super + Left` / `Super + Right`  : Snap left/right half (or unsnap opposite)
- `Super + Up`                      : Maximize within workarea
- `Super + Down`                    : Restore window to saved floating geometry
- `Alt + F10` / `Super + F10`       : Toggle maximize
- `Super + Ctrl + 1..4`             : Quarter tile (TL, TR, BL, BR)
- `Super + C`                       : Center floating window
- `Super + Shift + T`               : Toggle floating / Hyprland tiling
- `Alt + Tab` / `Alt + Shift + Tab` : Cycle windows
- `Ctrl + Alt + Left/Right`         : Switch workspace
- `Super + 1..5`                    : Jump to workspace 1..5
- `Super + Shift + 1..5`            : Move window to workspace 1..5
- `Super + Return` / `Super + T`    : Open Kitty terminal
- `Super + E`                       : Open Nautilus file manager
- `Super + N`                       : Toggle SwayNC notification center
- `Super + Q` / `Alt + F4`          : Close active window
- `Super + L`                       : Lock screen (`hyprlock`)
- `Print` / `Shift + Print`         : Area / full screenshot to clipboard
- `Super + Shift + Q`               : Exit Kanso session

================================================================================
7. INSTALLATION & VERIFICATION
================================================================================
1. Install system-wide (binaries -> `/usr/local/bin`, configs -> `/etc/kanso`,
   session -> `/usr/share/wayland-sessions/kanso.desktop`):
   ```bash
   sudo ./install.sh
   ```
2. Validate Hyprland Lua config syntax:
   ```bash
   Hyprland --verify-config -c /etc/kanso/hypr/kanso.lua
   ```
3. Run unit tests for `kanso-tiler`:
   ```bash
   python3 -m unittest discover -s tests -v
   ```
