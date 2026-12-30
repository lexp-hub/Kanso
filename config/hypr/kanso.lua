-- ==============================================================================
-- Kanso DE (kansoDE) — Hyprland Graphics + Floating & Snap Workflow (Hyprland 0.57+ Lua)
-- ==============================================================================

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})
hl.monitor({
    output   = "eDP-1",
    mode     = "preferred",
    position = "auto",
    scale    = 1.5,
})

-- --- Environment ---
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_ICON_THEME", "kora")
hl.env("QT_QPA_PLATFORMTHEME", "gtk3")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("GTK_USE_PORTAL", "1")
hl.env("SDL_VIDEODRIVER", "wayland")
hl.env("CLUTTER_BACKEND", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
hl.env("DISPLAY", ":0")

-- --- Autostart & Plugins ---
hl.plugin.load("/usr/lib64/hyprland/libhyprbars.so")
hl.exec_cmd("kanso-autostart")
hl.exec_cmd("pkill -x kanso-edge-workspaces; /home/lex/.local/bin/kanso-edge-workspaces")

-- --- Core Aesthetics & Input ---
hl.config({
    xwayland = {
        force_zero_scaling = true,
    },
    general = {
        gaps_in     = 4,
        gaps_out    = 8,
        border_size = 2,
        col = {
            -- Kanso hairline border in Nord Frost + Polar Night
            active_border   = { colors = { "rgba(88c0d0bb)", "rgba(81a1c1bb)" }, angle = 45 },
            inactive_border = "rgba(4c566a55)",
        },
        resize_on_border        = true,
        extend_border_grab_area = 32,
        hover_icon_on_border    = true,
        allow_tearing    = false,
        layout           = "dwindle",
    },

    decoration = {
        rounding         = 18,
        rounding_power   = 2,
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        shadow = {
            enabled      = true,
            range        = 14,
            render_power = 3,
            color        = 0x6612161c,
        },

        blur = {
            enabled           = true,
            size              = 5,
            passes            = 2,
            new_optimizations = true,
            ignore_opacity    = false,
            popups            = false,
            xray              = false,
            vibrancy          = 0.17,
        },
    },

    animations = {
        enabled = true,
    },

    input = {
        kb_layout                   = "it",
        follow_mouse                = 0,
        mouse_refocus               = false,
        float_switch_override_focus = 0,
        sensitivity                 = 0,
        touchpad = {
            natural_scroll = true,
            tap_to_click   = true,
            drag_lock      = true,
        },
    },

    misc = {
        force_default_wallpaper      = 0,
        disable_hyprland_logo        = true,
        disable_splash_rendering     = true,
        background_color             = 0x1e1e2e,
        animate_manual_resizes       = true,
        animate_mouse_windowdragging = true,
        focus_on_activate            = true,
        on_focus_under_fullscreen    = 2,
    },

    cursor = {
        no_hardware_cursors = false,
    },

    gestures = {
        workspace_swipe_distance     = 260,
        workspace_swipe_cancel_ratio = 0.25,
        workspace_swipe_create_new   = true,
    },
})

-- GNOME-style Touchpad Gestures (3 & 4 finger workspace switch + vertical Overview)
local function toggleOverviewGesture()
    hl.exec_cmd("qs -c ii ipc call search workspacesToggle")
end

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = 3, direction = "up",         action = toggleOverviewGesture })
hl.gesture({ fingers = 3, direction = "down",       action = toggleOverviewGesture })
hl.gesture({ fingers = 4, direction = "up",         action = toggleOverviewGesture })
hl.gesture({ fingers = 4, direction = "down",       action = toggleOverviewGesture })

if hl.plugin.hyprbars then
    hl.config({
        plugin = {
            hyprbars = {
                enabled                    = true,
                bar_height                 = 28,
                bar_color                  = 0xff2e3440,
                col                        = { text = 0xffeceff4 },
                bar_text_size              = 11,
                bar_text_font              = "Adwaita Sans",
                bar_text_align             = "center",
                bar_part_of_window         = true,
                bar_precedence_over_border = true,
                bar_buttons_alignment      = "right",
                bar_padding                = 10,
                bar_button_padding         = 7,
                bar_blur                   = false,
                inactive_button_color      = 0xff4c566a,
                icon_on_hover              = true,
                on_double_click            = "kanso-tiler toggle-maximize",
            },
        },
    })

    hl.plugin.hyprbars.add_button({
        bg_color = 0xffbf616a,
        fg_color = 0xff2e3440,
        size     = 14,
        icon     = "×",
        action   = "hyprctl dispatch 'hl.dsp.window.close()'",
    })
    hl.plugin.hyprbars.add_button({
        bg_color = 0xffebcb8b,
        fg_color = 0xff2e3440,
        size     = 14,
        icon     = "□",
        action   = "kanso-tiler toggle-maximize",
    })
    hl.plugin.hyprbars.add_button({
        bg_color = 0xff88c0d0,
        fg_color = 0xff2e3440,
        size     = 14,
        icon     = "─",
        action   = "kanso-tiler minimize",
    })
end

-- --- Smooth & Snappy Hyprland Animations (Kanso Adaptive Curves by lexproj) ---
hl.curve("md3Decel",    { type = "bezier", points = { { 0.05, 0.70 }, { 0.10, 1.00 } } })
hl.curve("md3Accel",    { type = "bezier", points = { { 0.30, 0.00 }, { 0.80, 0.15 } } })
hl.curve("menuDecel",   { type = "bezier", points = { { 0.10, 1.00 }, { 0.10, 1.00 } } })

hl.animation({ leaf = "global",      enabled = true, speed = 5, bezier = "md3Decel" })
hl.animation({ leaf = "windows",     enabled = true, speed = 2, bezier = "md3Decel", style = "popin 84%" })
hl.animation({ leaf = "windowsIn",   enabled = true, speed = 2, bezier = "md3Decel", style = "popin 84%" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 2, bezier = "md3Accel", style = "popin 84%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 6, bezier = "md3Decel" })
hl.animation({ leaf = "border",      enabled = true, speed = 4, bezier = "md3Decel" })
hl.animation({ leaf = "fade",        enabled = true, speed = 3, bezier = "md3Decel" })
hl.animation({ leaf = "workspaces",  enabled = true, speed = 3, bezier = "menuDecel", style = "slide" })
hl.animation({ leaf = "layers",      enabled = true, speed = 2, bezier = "menuDecel", style = "popin 88%" })

-- --- Layer Blur (Waybar, Rofi, SwayNC) ---
hl.layer_rule({ name = "kanso-waybar-blur",  match = { namespace = "^waybar$" },        blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "kanso-dash-blur",    match = { namespace = "^kanso-dash$" },    blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "kanso-control-blur", match = { namespace = "^kanso-control$" }, blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "kanso-rofi-blur",    match = { namespace = "^rofi$" },          blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "kanso-swaync-cc",    match = { namespace = "^swaync-control-center$" },     blur = true, ignore_alpha = 0.5 })
hl.layer_rule({ name = "kanso-swaync-noti",  match = { namespace = "^swaync-notification-window$" }, blur = true, ignore_alpha = 0.5 })

-- --- Kanso Window Behavior (Floating by default + clean centered sizes) ---
hl.window_rule({
    name  = "kanso-default-float",
    match = { class = ".*" },
    float = true,
})

hl.window_rule({
    name           = "kanso-no-hypr-maximize",
    match          = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name   = "kanso-default-sizes",
    match  = { class = "^(org\\.kansode\\..*|com\\.mitchellh\\.ghostty|kitty|firefox)$", float = true },
    size   = "960 640",
    center = true,
})

hl.window_rule({
    name  = "kanso-ghostty-notitle",
    match = { class = "^com\\.mitchellh\\.ghostty$" },
    ["hyprbars:title_color"] = 0x00000000,
})

hl.window_rule({
    name    = "kanso-xwayland-noblur",
    match   = { xwayland = true },
    no_blur = true,
})


-- ==============================================================================
-- Keybindings (Kanso Floating + Snap Workflow & Tiler)
-- ==============================================================================
local mod = "SUPER"

-- Overview / Activities & App Launcher (1x Super tap -> compact workspaces strip, 2x Super tap -> Search, Super+Space/A -> Search)
hl.bind(mod .. " + Super_L", hl.dsp.exec_cmd("qs -c ii ipc call search superTap || kanso-overview"), { release = true })
hl.bind(mod .. " + Space",   hl.dsp.exec_cmd("qs -c ii ipc call search toggle || kanso-overview"))
hl.bind(mod .. " + A",       hl.dsp.exec_cmd("qs -c ii ipc call search toggle || kanso-overview"))

-- Core Apps (Ghostty terminal + Kanso native Rust/GTK4 apps)
hl.bind(mod .. " + Return", hl.dsp.exec_cmd("ghostty"))
hl.bind(mod .. " + T",      hl.dsp.exec_cmd("ghostty"))
hl.bind(mod .. " + E",      hl.dsp.exec_cmd("kanso-files"))
hl.bind(mod .. " + B",      hl.dsp.exec_cmd("firefox"))
hl.bind(mod .. " + N",      hl.dsp.exec_cmd("qs -c ii ipc call sidebarRight toggle || swaync-client -t -sw"))
hl.bind(mod .. " + S",      hl.dsp.exec_cmd("qs -c ii ipc call sidebarRight toggle || kanso-control"))

-- Window Management (Kanso-style)
hl.bind(mod .. " + Q", hl.dsp.window.close())
hl.bind("ALT + F4",    hl.dsp.window.close())
hl.bind(mod .. " + L", hl.dsp.exec_cmd("pidof hyprlock || hyprlock -c /home/lex/.config/hypr/hyprlock.conf"))
hl.bind("switch:off:Lid Switch", hl.dsp.dpms("on"), { locked = true })

-- Snap / Maximize / Restore / Minimize via kanso-tiler
hl.bind(mod .. " + Left",  hl.dsp.exec_cmd("kanso-tiler snap left"))
hl.bind(mod .. " + Right", hl.dsp.exec_cmd("kanso-tiler snap right"))
hl.bind(mod .. " + Up",    hl.dsp.exec_cmd("kanso-tiler snap up"))
hl.bind(mod .. " + Down",  hl.dsp.exec_cmd("kanso-tiler snap down"))
hl.bind(mod .. " + H",     hl.dsp.exec_cmd("kanso-tiler minimize"))
hl.bind(mod .. " + M",     hl.dsp.exec_cmd("kanso-tiler minimize"))
hl.bind(mod .. " + SHIFT + H", hl.dsp.workspace.toggle_special("minimized"))

hl.on("window.minimize", function(win, state)
    if win and (state == nil or state == true) then
        hl.dispatch(hl.dsp.window.move({
            workspace = "special:minimized",
            follow = false,
            window = "address:" .. win.address,
        }))
    end
end)
hl.bind("ALT + F10",       hl.dsp.exec_cmd("kanso-tiler toggle-maximize"))
hl.bind(mod .. " + F10",   hl.dsp.exec_cmd("kanso-tiler toggle-maximize"))
hl.bind(mod .. " + C",     hl.dsp.exec_cmd("kanso-tiler center"))

-- Quarter Tiling
hl.bind(mod .. " + CTRL + 1", hl.dsp.exec_cmd("kanso-tiler snap top-left"))
hl.bind(mod .. " + CTRL + 2", hl.dsp.exec_cmd("kanso-tiler snap top-right"))
hl.bind(mod .. " + CTRL + 3", hl.dsp.exec_cmd("kanso-tiler snap bottom-left"))
hl.bind(mod .. " + CTRL + 4", hl.dsp.exec_cmd("kanso-tiler snap bottom-right"))

-- Optional Hyprland Auto-Tile toggle for power users
hl.bind(mod .. " + SHIFT + T", hl.dsp.exec_cmd("kanso-tiler toggle-tile"))

-- Alt+Tab window switching
hl.bind("ALT + Tab",         hl.dsp.window.cycle_next())
hl.bind("ALT + SHIFT + Tab", hl.dsp.window.cycle_next({ prev = true }))

-- Mouse Drag & Resize
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Workspaces (horizontal + numbered)
hl.bind("CTRL + ALT + Right", hl.dsp.focus({ workspace = "e+1" }))
hl.bind("CTRL + ALT + Left",  hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + Page_Down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + Page_Up",   hl.dsp.focus({ workspace = "e-1" }))

for i = 1, 5 do
    hl.bind(mod .. " + " .. i,           hl.dsp.focus({ workspace = tostring(i) }))
    hl.bind(mod .. " + SHIFT + " .. i,   hl.dsp.window.move({ workspace = tostring(i) }))
end

-- Screenshots (Quickshell GNOME-style snip tool, fallback grim + slurp)
hl.bind("Print",         hl.dsp.exec_cmd("qs -c ii ipc call region screenshot || grim -g \"$(slurp)\" - | wl-copy"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("qs -c ii ipc call region screenshot || grim - | wl-copy"))

-- Media & Brightness
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("/home/lex/.local/bin/kanso-mic-mute"),            { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set 5%+"),                          { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"),                          { locked = true, repeating = true })
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd("playerctl play-pause"),                           { locked = true })

-- Exit Kanso Session
hl.bind(mod .. " + SHIFT + Q", hl.dsp.exit())
