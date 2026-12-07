//! Dedicated Quick Control Center panel for Kanso DE (`kanso control`).
//!
//! Renders an end-4 / Material 3 inspired top-right glassmorphic control panel
//! using GTK4 + `gtk4-layer-shell` with Nord Polar Night / Frost styling:
//! - Power / Settings / Lock header actions
//! - 2x2 Quick Toggle tiles (Network, Do Not Disturb, Night Light, Screenshot)
//! - Live Volume (wpctl) & Brightness (brightnessctl) sliders

use crate::hypr;
use gtk4::gdk;
use gtk4::glib;
use gtk4::prelude::*;
use gtk4::{
    Adjustment, Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, Grid, Label,
    Orientation, Scale, ToggleButton,
};
use gtk4_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};
use std::process::Command;

const APP_ID: &str = "org.kansode.Control";

const CONTROL_CSS: &str = r#"
window,
window.background {
    background: transparent;
    box-shadow: none;
}

.control-panel {
    background-color: rgba(46, 52, 64, 0.88);
    border: 1px solid rgba(136, 192, 208, 0.30);
    border-radius: 20px;
    padding: 16px;
    min-width: 320px;
}

.panel-title {
    color: #eceff4;
    font-size: 15px;
    font-weight: 700;
}

.panel-subtitle {
    color: #d8dee9;
    font-size: 12px;
}

.header-btn {
    background-color: rgba(59, 66, 82, 0.85);
    color: #eceff4;
    border-radius: 999px;
    padding: 6px 10px;
    border: none;
    outline: none;
}

.header-btn:hover {
    background-color: rgba(136, 192, 208, 0.25);
    color: #88c0d0;
}

.tile-btn {
    background-color: rgba(59, 66, 82, 0.85);
    color: #eceff4;
    border-radius: 14px;
    padding: 12px 14px;
    border: 1px solid rgba(76, 86, 106, 0.45);
    outline: none;
    font-weight: 600;
}

.tile-btn:hover {
    background-color: rgba(67, 76, 94, 0.95);
}

.tile-btn:checked {
    background-color: #88c0d0;
    color: #2e3440;
    border-color: #88c0d0;
}

.slider-card {
    background-color: rgba(59, 66, 82, 0.72);
    border-radius: 14px;
    padding: 10px 14px;
}

.slider-label {
    color: #d8dee9;
    font-size: 12px;
    font-weight: 600;
}

scale trough {
    background-color: rgba(46, 52, 64, 0.9);
    border-radius: 999px;
    min-height: 8px;
}

scale highlight {
    background-color: #88c0d0;
    border-radius: 999px;
    min-height: 8px;
}

scale slider {
    background-color: #eceff4;
    border-radius: 999px;
    min-width: 16px;
    min-height: 16px;
}
"#;

fn get_volume_percent() -> f64 {
    let out = Command::new("wpctl")
        .args(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        .output();
    if let Ok(o) = out {
        let s = String::from_utf8_lossy(&o.stdout);
        // Format: "Volume: 0.75" or "Volume: 0.75 [MUTED]"
        if let Some(num) = s.split_whitespace().nth(1).and_then(|v| v.parse::<f64>().ok()) {
            return (num * 100.0).clamp(0.0, 100.0);
        }
    }
    50.0
}

fn get_brightness_percent() -> Option<f64> {
    let out = Command::new("brightnessctl").args(["-m"]).output().ok()?;
    let s = String::from_utf8_lossy(&out.stdout);
    // Format: device,class,cur,pct%,max
    s.split(',')
        .nth(3)
        .and_then(|p| p.trim_end_matches('%').parse::<f64>().ok())
}

fn is_dnd_active() -> bool {
    Command::new("swaync-client")
        .arg("-D")
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "true")
        .unwrap_or(false)
}

fn is_night_light_active() -> bool {
    Command::new("pgrep")
        .args(["-x", "hyprsunset"])
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

fn is_network_enabled() -> bool {
    Command::new("nmcli")
        .args(["networking"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "enabled")
        .unwrap_or(true)
}

fn build_ui(app: &Application) {
    // Toggle behavior: if a window already exists on this instance, close it.
    if let Some(existing) = app.active_window() {
        existing.close();
        return;
    }

    let provider = CssProvider::new();
    provider.load_from_data(CONTROL_CSS);
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }

    let window = ApplicationWindow::builder()
        .application(app)
        .title("kanso-control")
        .build();

    window.init_layer_shell();
    window.set_namespace(Some("kanso-control"));
    window.set_layer(Layer::Overlay);
    window.set_keyboard_mode(KeyboardMode::OnDemand);
    window.set_anchor(Edge::Top, true);
    window.set_anchor(Edge::Right, true);
    window.set_margin(Edge::Top, 8);
    window.set_margin(Edge::Right, 8);

    // Close on Escape key
    let key_ctrl = gtk4::EventControllerKey::new();
    let win_weak = window.downgrade();
    key_ctrl.connect_key_pressed(move |_, key, _, _| {
        if key == gdk::Key::Escape {
            if let Some(w) = win_weak.upgrade() {
                w.close();
            }
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    });
    window.add_controller(key_ctrl);

    let root = GtkBox::new(Orientation::Vertical, 12);
    root.add_css_class("control-panel");

    // --- Header ---
    let header = GtkBox::new(Orientation::Horizontal, 8);
    let title_box = GtkBox::new(Orientation::Vertical, 2);
    let title = Label::new(Some("Quick Controls"));
    title.set_halign(gtk4::Align::Start);
    title.add_css_class("panel-title");
    let sub = Label::new(Some("Kanso DE • Nord"));
    sub.set_halign(gtk4::Align::Start);
    sub.add_css_class("panel-subtitle");
    title_box.append(&title);
    title_box.append(&sub);
    title_box.set_hexpand(true);
    header.append(&title_box);

    let btn_settings = Button::from_icon_name("emblem-system-symbolic");
    btn_settings.add_css_class("header-btn");
    btn_settings.set_tooltip_text(Some("Kanso Settings"));
    let w_set = window.downgrade();
    btn_settings.connect_clicked(move |_| {
        let _ = Command::new("kanso-settings").spawn();
        if let Some(w) = w_set.upgrade() {
            w.close();
        }
    });

    let btn_lock = Button::from_icon_name("system-lock-screen-symbolic");
    btn_lock.add_css_class("header-btn");
    btn_lock.set_tooltip_text(Some("Lock Screen"));
    let w_lock = window.downgrade();
    btn_lock.connect_clicked(move |_| {
        if let Some(w) = w_lock.upgrade() {
            w.close();
        }
        let _ = Command::new("hyprlock")
            .args(["-c", "/etc/kanso/hypr/hyprlock.conf"])
            .spawn();
    });

    let btn_exit = Button::from_icon_name("system-log-out-symbolic");
    btn_exit.add_css_class("header-btn");
    btn_exit.set_tooltip_text(Some("Log Out"));
    btn_exit.connect_clicked(|_| {
        hypr::dispatch("hl.dsp.exit()");
    });

    header.append(&btn_settings);
    header.append(&btn_lock);
    header.append(&btn_exit);
    root.append(&header);

    // --- 2x2 Quick Toggle Grid ---
    let grid = Grid::new();
    grid.set_row_spacing(8);
    grid.set_column_spacing(8);
    grid.set_column_homogeneous(true);

    let net_btn = ToggleButton::with_label("󰤨  Network");
    net_btn.add_css_class("tile-btn");
    net_btn.set_active(is_network_enabled());
    net_btn.connect_toggled(|b| {
        let arg = if b.is_active() { "on" } else { "off" };
        let _ = Command::new("nmcli").args(["networking", arg]).spawn();
    });

    let dnd_btn = ToggleButton::with_label("󰂛  Do Not Disturb");
    dnd_btn.add_css_class("tile-btn");
    dnd_btn.set_active(is_dnd_active());
    dnd_btn.connect_toggled(|_| {
        let _ = Command::new("swaync-client").args(["-d", "-sw"]).spawn();
    });

    let night_btn = ToggleButton::with_label("󰖔  Night Light");
    night_btn.add_css_class("tile-btn");
    night_btn.set_active(is_night_light_active());
    night_btn.connect_toggled(|b| {
        if b.is_active() {
            let _ = Command::new("hyprsunset").args(["-t", "4500"]).spawn();
        } else {
            let _ = Command::new("pkill").args(["-x", "hyprsunset"]).spawn();
        }
    });

    let shot_btn = Button::with_label("󰄀  Screenshot");
    shot_btn.add_css_class("tile-btn");
    let w_shot = window.downgrade();
    shot_btn.connect_clicked(move |_| {
        if let Some(w) = w_shot.upgrade() {
            w.close();
        }
        let _ = Command::new("sh")
            .args(["-c", "sleep 0.2 && grim -g \"$(slurp)\" - | wl-copy"])
            .spawn();
    });

    grid.attach(&net_btn, 0, 0, 1, 1);
    grid.attach(&dnd_btn, 1, 0, 1, 1);
    grid.attach(&night_btn, 0, 1, 1, 1);
    grid.attach(&shot_btn, 1, 1, 1, 1);
    root.append(&grid);

    // --- Volume Slider ---
    let vol_card = GtkBox::new(Orientation::Vertical, 4);
    vol_card.add_css_class("slider-card");
    let vol_lbl = Label::new(Some("󰕾  Volume"));
    vol_lbl.set_halign(gtk4::Align::Start);
    vol_lbl.add_css_class("slider-label");
    let vol_adj = Adjustment::new(get_volume_percent(), 0.0, 100.0, 2.0, 10.0, 0.0);
    let vol_scale = Scale::new(Orientation::Horizontal, Some(&vol_adj));
    vol_scale.set_draw_value(false);
    vol_scale.connect_value_changed(|s| {
        let val = s.value().round() as i32;
        let _ = Command::new("wpctl")
            .args(["set-volume", "@DEFAULT_AUDIO_SINK@", &format!("{val}%")])
            .spawn();
    });
    vol_card.append(&vol_lbl);
    vol_card.append(&vol_scale);
    root.append(&vol_card);

    // --- Brightness Slider (shown when backlight device exists) ---
    if let Some(bright) = get_brightness_percent() {
        let br_card = GtkBox::new(Orientation::Vertical, 4);
        br_card.add_css_class("slider-card");
        let br_lbl = Label::new(Some("󰃟  Brightness"));
        br_lbl.set_halign(gtk4::Align::Start);
        br_lbl.add_css_class("slider-label");
        let br_adj = Adjustment::new(bright, 5.0, 100.0, 2.0, 10.0, 0.0);
        let br_scale = Scale::new(Orientation::Horizontal, Some(&br_adj));
        br_scale.set_draw_value(false);
        br_scale.connect_value_changed(|s| {
            let val = s.value().round() as i32;
            let _ = Command::new("brightnessctl")
                .args(["set", &format!("{val}%")])
                .spawn();
        });
        br_card.append(&br_lbl);
        br_card.append(&br_scale);
        root.append(&br_card);
    }

    window.set_child(Some(&root));
    window.present();
}

pub fn run() -> i32 {
    let app = Application::builder().application_id(APP_ID).build();
    app.connect_activate(build_ui);
    app.run_with_args(&["kanso-control"]).into()
}
