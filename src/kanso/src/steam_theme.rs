use crate::ui;
use gtk4::prelude::*;
use gtk4::{
    Align, Box as GtkBox, Button, DropDown, Entry, Label, Orientation, ScrolledWindow,
    StringList, Switch,
};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

struct ThemePreset {
    name: &'static str,
    bg: &'static str,
    surface: &'static str,
    surface_high: &'static str,
    surface_highest: &'static str,
    accent: &'static str,
    accent_hover: &'static str,
    accent_fg: &'static str,
}

const PRESETS: &[ThemePreset] = &[
    ThemePreset {
        name: "Nord Frost (Default)",
        bg: "#2e3440",
        surface: "#3b4252",
        surface_high: "#434c5e",
        surface_highest: "#4c566a",
        accent: "#88c0d0",
        accent_hover: "#9dd0de",
        accent_fg: "#2e3440",
    },
    ThemePreset {
        name: "Nord Aurora Green",
        bg: "#2e3440",
        surface: "#3b4252",
        surface_high: "#434c5e",
        surface_highest: "#4c566a",
        accent: "#a3be8c",
        accent_hover: "#b5cca1",
        accent_fg: "#2e3440",
    },
    ThemePreset {
        name: "Material You Indigo",
        bg: "#1e222d",
        surface: "#282e3d",
        surface_high: "#32394b",
        surface_highest: "#3e475e",
        accent: "#7aa2f7",
        accent_hover: "#95b5fa",
        accent_fg: "#1a1e29",
    },
    ThemePreset {
        name: "AMOLED Deep Dark",
        bg: "#121418",
        surface: "#1c1f26",
        surface_high: "#252a33",
        surface_highest: "#323845",
        accent: "#88c0d0",
        accent_hover: "#9dd0de",
        accent_fg: "#121418",
    },
    ThemePreset {
        name: "Nord Coral",
        bg: "#2e3440",
        surface: "#3b4252",
        surface_high: "#434c5e",
        surface_highest: "#4c566a",
        accent: "#d08770",
        accent_hover: "#dca08d",
        accent_fg: "#2e3440",
    },
];

fn home_dir() -> PathBuf {
    PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| "/home/lex".to_string()))
}

fn steam_css_dir() -> PathBuf {
    home_dir().join(".local/share/Steam/steamui/css")
}

fn config_path() -> PathBuf {
    home_dir().join(".config/kanso/steam-theme.ini")
}

struct ThemeConfig {
    preset_idx: u32,
    custom_accent: String,
    radius_idx: u32,
    font_idx: u32,
    pill_buttons: bool,
    smooth_anim: bool,
    hidpi_fix: bool,
}

impl Default for ThemeConfig {
    fn default() -> Self {
        Self {
            preset_idx: 0,
            custom_accent: String::new(),
            radius_idx: 1,
            font_idx: 0,
            pill_buttons: true,
            smooth_anim: true,
            hidpi_fix: true,
        }
    }
}

fn load_config() -> ThemeConfig {
    let mut cfg = ThemeConfig::default();
    let Ok(raw) = fs::read_to_string(config_path()) else {
        return cfg;
    };
    for line in raw.lines() {
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let v = v.trim();
        match k.trim() {
            "preset_idx" => cfg.preset_idx = v.parse().unwrap_or(0).min((PRESETS.len() - 1) as u32),
            "custom_accent" => cfg.custom_accent = v.to_string(),
            "radius_idx" => cfg.radius_idx = v.parse().unwrap_or(1).min(2),
            "font_idx" => cfg.font_idx = v.parse().unwrap_or(0).min(3),
            "pill_buttons" => cfg.pill_buttons = v == "true",
            "smooth_anim" => cfg.smooth_anim = v == "true",
            "hidpi_fix" => cfg.hidpi_fix = v == "true",
            _ => {}
        }
    }
    cfg
}

fn save_config(cfg: &ThemeConfig) -> Result<(), String> {
    let p = config_path();
    if let Some(parent) = p.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let body = format!(
        "preset_idx={}\ncustom_accent={}\nradius_idx={}\nfont_idx={}\npill_buttons={}\nsmooth_anim={}\nhidpi_fix={}\n",
        cfg.preset_idx,
        cfg.custom_accent,
        cfg.radius_idx,
        cfg.font_idx,
        cfg.pill_buttons,
        cfg.smooth_anim,
        cfg.hidpi_fix
    );
    fs::write(&p, body).map_err(|e| e.to_string())
}

fn write_padded_css(css_dir: &Path, target: &str, orig: &str) -> Result<(), String> {
    let orig_path = css_dir.join(orig);
    let dst_path = css_dir.join(target);
    let header = format!(
        "/* Kanso Material You Theme */\n@import url(\"{orig}\");\n@import url(\"kanso-material-you.css\");\n"
    );
    let target_len = fs::metadata(&orig_path)
        .map(|m| m.len() as usize)
        .unwrap_or(header.len());
    let pad_len = target_len.saturating_sub(header.len());
    let content = format!("{header}{}", " ".repeat(pad_len));
    fs::write(&dst_path, content).map_err(|e| format!("{target}: {e}"))
}

fn apply_theme(cfg: &ThemeConfig) -> Result<String, String> {
    let css_dir = steam_css_dir();
    if !css_dir.is_dir() {
        return Err(format!("Steam CSS directory not found: {}", css_dir.display()));
    }

    let preset = &PRESETS[cfg.preset_idx as usize % PRESETS.len()];
    let accent = if cfg.custom_accent.starts_with('#') && (cfg.custom_accent.len() == 7 || cfg.custom_accent.len() == 4) {
        cfg.custom_accent.as_str()
    } else {
        preset.accent
    };
    let radius = match cfg.radius_idx {
        0 => "6px",
        2 => "16px",
        _ => "12px",
    };
    let btn_radius = if cfg.pill_buttons { "999px" } else { radius };
    let font = match cfg.font_idx {
        1 => "\"Inter\", \"Noto Sans\", sans-serif",
        2 => "\"Noto Sans\", sans-serif",
        3 => "sans-serif",
        _ => "\"Adwaita Sans\", \"Inter\", \"Noto Sans\", sans-serif",
    };
    let anim = if cfg.smooth_anim {
        "180ms cubic-bezier(0.05, 0.7, 0.1, 1.0)"
    } else {
        "0ms linear"
    };

    let css = format!(
        r#"/* Kanso DE — Material You Theme for Steam (Generated by kanso-steam-theme) */
:root {{
    --kanso-bg: {bg};
    --kanso-surface: {surface};
    --kanso-surface-high: {surface_high};
    --kanso-surface-highest: {surface_highest};
    --kanso-fg: #eceff4;
    --kanso-fg-muted: #d8dee9;
    --kanso-primary: {accent};
    --kanso-primary-hover: {accent_hover};
    --kanso-primary-fg: {accent_fg};
    --kanso-border: rgba(76, 86, 106, 0.45);
    --kanso-radius: {radius};
    --kanso-btn-radius: {btn_radius};
    --kanso-anim: {anim};

    --gpBackground-DarkMedium: {bg} !important;
    --gpBackground-DarkSoft: {surface} !important;
    --gpBackground-LightMedium: {surface_high} !important;
    --gpBackground-LightSoft: {surface_highest} !important;
    --gpCorner-Medium: {radius} !important;
    --gpStoreLighterGrey: #d8dee9 !important;
    --gpStoreLightestGrey: #eceff4 !important;
}}

body,
body.DesktopUI,
.DialogContent,
.DialogContent_InnerWidth,
.ModalDialogPopup .PopupFullWindow {{
    background-color: var(--kanso-bg) !important;
    color: var(--kanso-fg) !important;
    font-family: {font} !important;
}}

.DialogBody,
.DialogMenuPosition,
.ContextMenuPopup {{
    background-color: var(--kanso-surface) !important;
    border-radius: var(--kanso-radius) !important;
    border: 1px solid var(--kanso-border) !important;
}}

button,
button.DialogButton,
.DialogButton,
a.DialogButton,
[role="button"] {{
    transition: background-color var(--kanso-anim), color var(--kanso-anim), border-color var(--kanso-anim) !important;
    -webkit-app-region: no-drag !important;
    pointer-events: auto !important;
}}

button.DialogButton,
.DialogButton {{
    border-radius: var(--kanso-btn-radius) !important;
    background-color: var(--kanso-surface-high) !important;
    color: var(--kanso-fg) !important;
    border: 1px solid transparent !important;
}}

button.DialogButton:hover,
.DialogButton:hover {{
    background-color: var(--kanso-surface-highest) !important;
}}

button.DialogButton.Primary,
.DialogButton.Primary {{
    background-color: var(--kanso-primary) !important;
    color: var(--kanso-primary-fg) !important;
    font-weight: 600 !important;
}}

button.DialogButton.Primary:hover,
.DialogButton.Primary:hover {{
    background-color: var(--kanso-primary-hover) !important;
}}

input.DialogInput,
.DialogInput_Wrapper {{
    background-color: var(--kanso-surface) !important;
    color: var(--kanso-fg) !important;
    border-radius: var(--kanso-radius) !important;
    border: 1px solid var(--kanso-border) !important;
}}

input.DialogInput:focus,
.DialogInput_Wrapper:focus-within {{
    border-color: var(--kanso-primary) !important;
}}

.ModalDialogPopup,
.ModalDialogPopup *,
.GenericConfirmDialog,
.GenericConfirmDialog * {{
    -webkit-app-region: no-drag !important;
}}

::-webkit-scrollbar {{
    width: 8px !important;
    height: 8px !important;
}}
::-webkit-scrollbar-track {{
    background: transparent !important;
}}
::-webkit-scrollbar-thumb {{
    background: rgba(136, 192, 208, 0.28) !important;
    border-radius: 999px !important;
}}
::-webkit-scrollbar-thumb:hover {{
    background: rgba(136, 192, 208, 0.5) !important;
}}
"#,
        bg = preset.bg,
        surface = preset.surface,
        surface_high = preset.surface_high,
        surface_highest = preset.surface_highest,
        accent = accent,
        accent_hover = preset.accent_hover,
        accent_fg = preset.accent_fg,
        radius = radius,
        btn_radius = btn_radius,
        font = font,
        anim = anim,
    );

    fs::write(css_dir.join("kanso-material-you.css"), css).map_err(|e| e.to_string())?;
    for (dst, orig) in [
        ("library.css", "library.original.css"),
        ("gamenotes.css", "gamenotes.original.css"),
        ("gamerecording.css", "gamerecording.original.css"),
    ] {
        if css_dir.join(orig).exists() {
            write_padded_css(&css_dir, dst, orig)?;
        }
    }

    if cfg.hidpi_fix {
        let _ = Command::new(home_dir().join(".local/bin/kanso-xwayland-scale")).spawn();
    }
    save_config(cfg)?;
    Ok(format!("Applied '{}' theme! Restart Steam to preview.", preset.name))
}

fn restore_original() -> Result<String, String> {
    let css_dir = steam_css_dir();
    let mut restored = 0;
    for (dst, orig) in [
        ("library.css", "library.original.css"),
        ("gamenotes.css", "gamenotes.original.css"),
        ("gamerecording.css", "gamerecording.original.css"),
    ] {
        let orig_path = css_dir.join(orig);
        if orig_path.exists() {
            fs::copy(&orig_path, css_dir.join(dst)).map_err(|e| e.to_string())?;
            restored += 1;
        }
    }
    Ok(format!("Restored {restored} original Steam CSS file(s). Restart Steam to apply."))
}

fn make_row(label: &str, widget: &impl IsA<gtk4::Widget>) -> GtkBox {
    let row = GtkBox::new(Orientation::Horizontal, 12);
    row.set_margin_top(4);
    row.set_margin_bottom(4);
    let lbl = Label::new(Some(label));
    lbl.set_halign(Align::Start);
    lbl.set_hexpand(true);
    row.append(&lbl);
    row.append(widget);
    row
}

pub fn run() -> i32 {
    ui::run_non_unique("org.kansode.SteamTheme", "kanso-steam-theme", |app| {
        ui::apply_nord_css();
        let (win, _header) = ui::build_window(app, "Kanso Steam Theme", 540, 620);

        let initial = load_config();

        let root = GtkBox::new(Orientation::Vertical, 14);
        root.set_margin_top(16);
        root.set_margin_bottom(16);
        root.set_margin_start(18);
        root.set_margin_end(18);

        // Card 1: Palette & Colors
        let color_box = ui::make_card("Color Palette", Some("Material You & Nord presets for Steam"));
        let preset_names: Vec<&str> = PRESETS.iter().map(|p| p.name).collect();
        let preset_list = StringList::new(&preset_names);
        let preset_dd = DropDown::new(Some(preset_list), None::<gtk4::Expression>);
        preset_dd.set_selected(initial.preset_idx);
        color_box.append(&make_row("Theme Preset", &preset_dd));

        let accent_entry = Entry::new();
        accent_entry.set_placeholder_text(Some("#88c0d0 (optional)"));
        accent_entry.set_text(&initial.custom_accent);
        accent_entry.set_width_chars(18);
        color_box.append(&make_row("Custom Accent Hex", &accent_entry));
        root.append(&color_box);

        // Card 2: Shape & Typography
        let style_box = ui::make_card("Shape & Typography", None);
        let radii = StringList::new(&["Sharp (6px)", "Rounded (12px)", "Soft Pill (16px)"]);
        let radius_dd = DropDown::new(Some(radii), None::<gtk4::Expression>);
        radius_dd.set_selected(initial.radius_idx);
        style_box.append(&make_row("Corner Radius", &radius_dd));

        let fonts = StringList::new(&["Adwaita Sans", "Inter", "Noto Sans", "System Default"]);
        let font_dd = DropDown::new(Some(fonts), None::<gtk4::Expression>);
        font_dd.set_selected(initial.font_idx);
        style_box.append(&make_row("Interface Font", &font_dd));

        let pill_sw = Switch::new();
        pill_sw.set_active(initial.pill_buttons);
        pill_sw.set_valign(Align::Center);
        style_box.append(&make_row("Pill-Shaped Buttons", &pill_sw));

        let anim_sw = Switch::new();
        anim_sw.set_active(initial.smooth_anim);
        anim_sw.set_valign(Align::Center);
        style_box.append(&make_row("Smooth Material Animations", &anim_sw));
        root.append(&style_box);

        // Card 3: Display & Integration
        let disp_box = ui::make_card("HiDPI & Integration", None);
        let hidpi_sw = Switch::new();
        hidpi_sw.set_active(initial.hidpi_fix);
        hidpi_sw.set_valign(Align::Center);
        disp_box.append(&make_row("Enforce 1.5x Sharp HiDPI (Xft.dpi)", &hidpi_sw));
        root.append(&disp_box);

        // Status label
        let status_lbl = Label::new(Some("Configure your Material You theme and click Apply."));
        status_lbl.add_css_class("dim-label");
        status_lbl.set_wrap(true);
        status_lbl.set_halign(Align::Start);
        root.append(&status_lbl);

        // Action Buttons
        let actions = GtkBox::new(Orientation::Horizontal, 10);
        actions.set_halign(Align::End);

        let restore_btn = Button::with_label("Restore Original");
        let restart_btn = Button::with_label("Restart Steam");
        let apply_btn = Button::with_label("Apply Theme");
        apply_btn.add_css_class("suggested-action");

        actions.append(&restore_btn);
        actions.append(&restart_btn);
        actions.append(&apply_btn);
        root.append(&actions);

        {
            let status_lbl = status_lbl.clone();
            apply_btn.connect_clicked(move |_| {
                let cfg = ThemeConfig {
                    preset_idx: preset_dd.selected(),
                    custom_accent: accent_entry.text().trim().to_string(),
                    radius_idx: radius_dd.selected(),
                    font_idx: font_dd.selected(),
                    pill_buttons: pill_sw.is_active(),
                    smooth_anim: anim_sw.is_active(),
                    hidpi_fix: hidpi_sw.is_active(),
                };
                match apply_theme(&cfg) {
                    Ok(msg) => status_lbl.set_text(&msg),
                    Err(err) => status_lbl.set_text(&format!("Error: {err}")),
                }
            });
        }

        {
            let status_lbl = status_lbl.clone();
            restore_btn.connect_clicked(move |_| match restore_original() {
                Ok(msg) => status_lbl.set_text(&msg),
                Err(err) => status_lbl.set_text(&format!("Error: {err}")),
            });
        }

        {
            let status_lbl = status_lbl.clone();
            restart_btn.connect_clicked(move |_| {
                let _ = Command::new("pkill").args(["-x", "steam"]).status();
                let steam_bin = home_dir().join(".local/bin/steam");
                let _ = Command::new("nohup")
                    .arg(&steam_bin)
                    .spawn()
                    .or_else(|_| Command::new(&steam_bin).spawn());
                status_lbl.set_text("Restarting Steam with updated theme...");
            });
        }

        let scroller = ScrolledWindow::new();
        scroller.set_child(Some(&root));
        win.set_child(Some(&scroller));
        win.present();
    })
}
