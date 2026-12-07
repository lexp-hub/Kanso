//! Native Kanso DE Settings application (`kanso settings` / `kanso-settings`).
//!
//! A standalone GTK4 settings app styled in Nord Polar Night + Frost for Kanso DE.

use crate::hypr;
use gtk4::gdk;
use gtk4::prelude::*;
use gtk4::{
    Adjustment, Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, DropDown,
    Label, Orientation, Scale, Stack, StackSidebar, StringList, Switch,
};
use std::process::Command;

const APP_ID: &str = "org.kansode.Settings";

const SETTINGS_CSS: &str = r#"
window,
window.background {
    background-color: #2e3440;
    color: #eceff4;
}

.sidebar {
    background-color: #242933;
    border-right: 1px solid rgba(136, 192, 208, 0.16);
}

.page-title {
    font-size: 20px;
    font-weight: 700;
    color: #eceff4;
    margin-bottom: 6px;
}

.card {
    background-color: #3b4252;
    border: 1px solid rgba(136, 192, 208, 0.18);
    border-radius: 14px;
    padding: 14px 16px;
}

.card-title {
    font-size: 14px;
    font-weight: 600;
    color: #eceff4;
}

.card-sub {
    font-size: 12px;
    color: #d8dee9;
}

button.kanso-btn,
dropdown > button {
    background-color: #434c5e;
    color: #eceff4;
    border-radius: 10px;
    padding: 8px 14px;
    border: 1px solid rgba(136, 192, 208, 0.22);
}

button.kanso-btn:hover,
dropdown > button:hover {
    background-color: #4c566a;
}

switch:checked {
    background-color: #88c0d0;
}

scale highlight {
    background-color: #88c0d0;
}
"#;

fn make_row(title: &str, subtitle: &str, control: &impl IsA<gtk4::Widget>) -> GtkBox {
    let row = GtkBox::new(Orientation::Horizontal, 12);
    row.add_css_class("card");

    let text_box = GtkBox::new(Orientation::Vertical, 2);
    text_box.set_hexpand(true);
    let t = Label::new(Some(title));
    t.set_halign(gtk4::Align::Start);
    t.add_css_class("card-title");
    let s = Label::new(Some(subtitle));
    s.set_halign(gtk4::Align::Start);
    s.add_css_class("card-sub");
    text_box.append(&t);
    text_box.append(&s);

    row.append(&text_box);
    row.append(control);
    row
}

fn build_appearance_page() -> GtkBox {
    let page = GtkBox::new(Orientation::Vertical, 12);
    page.set_margin_top(20);
    page.set_margin_bottom(20);
    page.set_margin_start(24);
    page.set_margin_end(24);

    let title = Label::new(Some("Appearance & Compositor"));
    title.set_halign(gtk4::Align::Start);
    title.add_css_class("page-title");
    page.append(&title);

    // Icon Theme selector
    let icons = StringList::new(&["Kanso-MaterialYou", "kora", "Papirus-Dark", "Adwaita"]);
    let icon_dd = DropDown::new(Some(icons), gtk4::Expression::NONE);
    icon_dd.set_valign(gtk4::Align::Center);
    icon_dd.connect_selected_notify(|dd| {
        let chosen = match dd.selected() {
            0 => "Kanso-MaterialYou",
            1 => "kora",
            2 => "Papirus-Dark",
            _ => "Adwaita",
        };
        let _ = Command::new("gsettings")
            .args(["set", "org.gnome.desktop.interface", "icon-theme", chosen])
            .spawn();
    });
    page.append(&make_row(
        "Icon Theme",
        "Applies to GTK, Qt, and Dock applications",
        &icon_dd,
    ));

    // Dark Mode switch
    let dark_sw = Switch::new();
    dark_sw.set_active(true);
    dark_sw.set_valign(gtk4::Align::Center);
    dark_sw.connect_state_set(|_, active| {
        let val = if active { "prefer-dark" } else { "default" };
        let _ = Command::new("gsettings")
            .args(["set", "org.gnome.desktop.interface", "color-scheme", val])
            .spawn();
        gtk4::glib::Propagation::Proceed
    });
    page.append(&make_row(
        "Nord Dark Mode",
        "Sets freedesktop/GTK color-scheme preference",
        &dark_sw,
    ));

    // Compositor Blur toggle (live via Hyprland IPC)
    let blur_sw = Switch::new();
    blur_sw.set_active(true);
    blur_sw.set_valign(gtk4::Align::Center);
    blur_sw.connect_state_set(|_, active| {
        let v = if active { "true" } else { "false" };
        hypr::ipc_raw(&format!("keyword decoration:blur:enabled {v}"));
        gtk4::glib::Propagation::Proceed
    });
    page.append(&make_row(
        "Kawase Glass Blur",
        "Real-time Hyprland compositor blur on bars and panels",
        &blur_sw,
    ));

    // Window Corner Rounding slider
    let round_adj = Adjustment::new(18.0, 0.0, 28.0, 1.0, 4.0, 0.0);
    let round_scale = Scale::new(Orientation::Horizontal, Some(&round_adj));
    round_scale.set_size_request(160, -1);
    round_scale.set_draw_value(true);
    round_scale.connect_value_changed(|s| {
        let r = s.value().round() as i32;
        hypr::ipc_raw(&format!("keyword decoration:rounding {r}"));
    });
    page.append(&make_row(
        "Window Corner Rounding",
        "Adjusts Hyprland window corner radius live (px)",
        &round_scale,
    ));

    page
}

fn build_windows_page() -> GtkBox {
    let page = GtkBox::new(Orientation::Vertical, 12);
    page.set_margin_top(20);
    page.set_margin_bottom(20);
    page.set_margin_start(24);
    page.set_margin_end(24);

    let title = Label::new(Some("Windows & Kanso Tiler"));
    title.set_halign(gtk4::Align::Start);
    title.add_css_class("page-title");
    page.append(&title);

    let layouts = StringList::new(&[
        "Right (Min, Max, Close)",
        "Right (Close only)",
        "Left (Close, Min, Max)",
    ]);
    let layout_dd = DropDown::new(Some(layouts), gtk4::Expression::NONE);
    layout_dd.set_valign(gtk4::Align::Center);
    layout_dd.connect_selected_notify(|dd| {
        let val = match dd.selected() {
            0 => "appmenu:minimize,maximize,close",
            1 => ":close",
            _ => "close,minimize,maximize:appmenu",
        };
        let _ = Command::new("gsettings")
            .args(["set", "org.gnome.desktop.wm.preferences", "button-layout", val])
            .spawn();
    });
    page.append(&make_row(
        "Window Titlebar Buttons",
        "Controls button placement for GTK/CSD windows",
        &layout_dd,
    ));

    let btn_box = GtkBox::new(Orientation::Horizontal, 8);
    let btn_reload = Button::with_label("Reload Compositor");
    btn_reload.add_css_class("kanso-btn");
    btn_reload.connect_clicked(|_| {
        hypr::ipc_raw("reload");
    });
    btn_box.append(&btn_reload);
    page.append(&make_row(
        "Hyprland Configuration",
        "Reload /etc/kanso/hypr/kanso.lua without closing apps",
        &btn_box,
    ));

    page
}

fn build_audio_display_page() -> GtkBox {
    let page = GtkBox::new(Orientation::Vertical, 12);
    page.set_margin_top(20);
    page.set_margin_bottom(20);
    page.set_margin_start(24);
    page.set_margin_end(24);

    let title = Label::new(Some("Audio & Display"));
    title.set_halign(gtk4::Align::Start);
    title.add_css_class("page-title");
    page.append(&title);

    let vol_adj = Adjustment::new(75.0, 0.0, 100.0, 2.0, 10.0, 0.0);
    let vol_scale = Scale::new(Orientation::Horizontal, Some(&vol_adj));
    vol_scale.set_size_request(180, -1);
    vol_scale.connect_value_changed(|s| {
        let val = s.value().round() as i32;
        let _ = Command::new("wpctl")
            .args(["set-volume", "@DEFAULT_AUDIO_SINK@", &format!("{val}%")])
            .spawn();
    });
    page.append(&make_row("Output Volume", "PipeWire default sink", &vol_scale));

    let night_sw = Switch::new();
    night_sw.set_valign(gtk4::Align::Center);
    night_sw.connect_state_set(|_, active| {
        if active {
            let _ = Command::new("hyprsunset").args(["-t", "4500"]).spawn();
        } else {
            let _ = Command::new("pkill").args(["-x", "hyprsunset"]).spawn();
        }
        gtk4::glib::Propagation::Proceed
    });
    page.append(&make_row(
        "Night Light (4500K)",
        "Warm screen temperature via hyprsunset",
        &night_sw,
    ));

    page
}

fn build_about_page() -> GtkBox {
    let page = GtkBox::new(Orientation::Vertical, 12);
    page.set_margin_top(20);
    page.set_margin_bottom(20);
    page.set_margin_start(24);
    page.set_margin_end(24);

    let title = Label::new(Some("About kansoDE"));
    title.set_halign(gtk4::Align::Start);
    title.add_css_class("page-title");
    page.append(&title);

    let logo = gtk4::Image::from_icon_name("kanso-de");
    logo.set_pixel_size(64);
    page.append(&make_row(
        "Kanso DE (簡素)",
        "v0.2.0 • Hyprland 0.57+ Lua • Smart Tiler • Quickshell • GTK4/Libadwaita",
        &logo,
    ));

    let arch_lbl = Label::new(Some("Floating-First + Smart Tiling"));
    arch_lbl.add_css_class("card-sub");
    page.append(&make_row(
        "Credits & Architecture",
        "Kanso Desktop Environment • GNOME/Adwaita compatible core • Agy AI",
        &arch_lbl,
    ));

    let full_btn = gtk4::Button::with_label("Open Full Kanso Settings");
    full_btn.connect_clicked(|_| {
        let _ = Command::new("kanso-settings-ui").spawn();
    });
    page.append(&make_row(
        "All Desktop Settings",
        "Manage Bar, Network, Bluetooth, Displays, Tablet, Services & Agy AI",
        &full_btn,
    ));

    page
}

fn build_ui(app: &Application) {
    if let Some(existing) = app.active_window() {
        existing.present();
        return;
    }

    let provider = CssProvider::new();
    provider.load_from_data(SETTINGS_CSS);
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }

    let window = ApplicationWindow::builder()
        .application(app)
        .title("Kanso Settings")
        .default_width(780)
        .default_height(520)
        .build();

    let stack = Stack::new();
    stack.set_hexpand(true);
    stack.set_vexpand(true);
    stack.add_titled(&build_appearance_page(), Some("appearance"), "Appearance");
    stack.add_titled(&build_windows_page(), Some("windows"), "Windows");
    stack.add_titled(&build_audio_display_page(), Some("audio"), "Audio & Display");
    stack.add_titled(&build_about_page(), Some("about"), "About kansoDE");

    let sidebar = StackSidebar::new();
    sidebar.set_stack(&stack);
    sidebar.set_size_request(190, -1);

    let root = GtkBox::new(Orientation::Horizontal, 0);
    root.append(&sidebar);
    root.append(&stack);

    window.set_child(Some(&root));
    window.present();
}

pub fn run() -> i32 {
    let app = Application::builder().application_id(APP_ID).build();
    app.connect_activate(build_ui);
    app.run_with_args(&["kanso-settings"]).into()
}
