//! Shared Kanso Adaptive (Nord) GTK4 styling and layout helpers for Kanso native apps by lexproj.

use gtk4::prelude::*;
use gtk4::{Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, HeaderBar, Image, Label, Orientation, Window};

const DEFAULT_CSS: &str = "
window, window.background { background: @bg@; color: @on_surface@; font-family: \"Google Sans\", \"Inter\", sans-serif; }
window.dialog, messagedialog, aboutdialog { background: @bg@; color: @on_surface@; }

/* Flat, unified headerbar matching Kanso Settings (no nested boxes) */
headerbar { background: @bg@; border-bottom: none; padding: 8px 14px; box-shadow: none; }
headerbar title { font-weight: 700; color: @on_surface@; }
headerbar button { border-radius: 10px; background: @surface_low@; color: @on_surface@; border: none; padding: 6px 14px; min-height: 30px; font-weight: 600; transition: all 300ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 25ms; }
headerbar button:hover { background: @surface_high@; }
headerbar button:active { background: @surface_highest@; transform: scale(0.97); }
headerbar button:disabled { background: @surface_low@; color: @on_surface_variant@; opacity: 0.42; }
headerbar button.flat { background: transparent; padding: 6px 10px; }
headerbar button.flat:hover { background: rgba(136, 192, 208, 0.14); }
headerbar button.destructive-action { background: @error_container@; color: @on_surface@; }
headerbar button.destructive-action:hover { background: @error@; color: @on_surface@; }
headerbar button.destructive-action:disabled { background: @error_container@; opacity: 0.40; }

/* Segmented tabs (consistent 10px radius, no random pills) */
headerbar stackswitcher,
stackswitcher { background: @surface_dim@; border-radius: 12px; padding: 3px; border: none; }
headerbar stackswitcher > button,
headerbar stackswitcher > togglebutton,
stackswitcher > button,
stackswitcher > togglebutton { background: transparent; color: @on_surface_variant@; border: none; border-radius: 9px; padding: 5px 16px; min-height: 28px; font-weight: 600; font-size: 13px; box-shadow: none; transition: all 320ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 25ms; }
headerbar stackswitcher > button:hover,
headerbar stackswitcher > togglebutton:hover,
stackswitcher > button:hover,
stackswitcher > togglebutton:hover { background: rgba(136, 192, 208, 0.12); color: @on_surface@; }
headerbar stackswitcher > button:checked,
headerbar stackswitcher > togglebutton:checked,
stackswitcher > button:checked,
stackswitcher > togglebutton:checked { background: @surface_high@; color: @primary@; font-weight: 700; }

/* SearchEntry (consistent 10px radius, flat surface) */
headerbar entry.search,
entry.search { background: @surface_dim@; color: @on_surface@; border-radius: 10px; border: 1px solid transparent; padding: 5px 12px; min-height: 30px; transition: all 300ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 25ms; }
headerbar entry.search:focus-within,
entry.search:focus-within { border-color: @primary@; background: @surface_lowest@; }

/* Cards & Surfaces (flat adaptive containers, no harsh borders) */
.kanso-card { background: @surface_low@; border: none; border-radius: 14px; padding: 16px; transition: background 320ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 25ms; }
.kanso-card:hover { background: #2f3542; }
.kanso-table-hdr { background: @surface_dim@; border-bottom: 1px solid rgba(136, 192, 208, 0.10); padding: 8px 16px; }
.kanso-title { font-weight: 700; font-size: 15px; color: @on_surface@; }
.kanso-val { font-weight: 600; font-size: 13px; color: @primary@; }
.kanso-muted { color: @on_surface_variant@; opacity: 0.72; font-size: 12px; }
.kanso-mono { font-family: \"JetBrains Mono\", monospace; font-size: 12px; }

/* Sidebar (matching settings.qml) */
.places-sidebar,
list.places-sidebar { background: @surface_dim@; border-right: none; padding: 8px 6px; }
.places-sidebar row,
list.places-sidebar row { border-radius: 10px; margin: 2px 4px; padding: 8px 12px; color: @on_surface_variant@; transition: all 220ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
.places-sidebar row:hover,
list.places-sidebar row:hover { background: rgba(136, 192, 208, 0.10); color: @on_surface@; }
.places-sidebar row:selected,
list.places-sidebar row:selected { background: rgba(136, 192, 208, 0.18); color: @primary@; font-weight: 700; }

/* Buttons & Inputs (unified 10px radius) */
button { border-radius: 10px; background: @surface_high@; color: @on_surface@; border: none; padding: 7px 14px; font-weight: 600; transition: all 300ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 25ms; }
button:hover { background: @surface_highest@; }
button:active { background: #4c566a; transform: scale(0.97); }
button:disabled { opacity: 0.42; }
button.flat { background: transparent; }
button.flat:hover { background: rgba(136, 192, 208, 0.14); }
button.suggested-action, .kanso-primary { background: @primary@; color: @on_primary@; font-weight: 700; }
button.suggested-action:hover, .kanso-primary:hover { opacity: 0.90; }
button.destructive-action { background: @error_container@; color: @on_surface@; }
button.destructive-action:hover { background: @error@; color: @on_surface@; }

dropdown > button { background: @surface_high@; color: @on_surface@; border-radius: 10px; border: none; padding: 7px 14px; transition: all 220ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
dropdown > button:hover { background: @surface_highest@; }

entry, spinbutton { background: @surface_lowest@; color: @on_surface@; border-radius: 10px; border: 1px solid transparent; padding: 6px 12px; min-height: 20px; transition: all 220ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
entry:focus, spinbutton:focus-within { border-color: @primary@; }

textview, textview text { background: @surface_dim@; color: @on_surface@; font-family: \"JetBrains Mono\", monospace; font-size: 12.5px; }
scrolledwindow { background: transparent; }
separator { background: rgba(136, 192, 208, 0.10); min-height: 1px; min-width: 1px; }

switch { border-radius: 999px; background: @surface_high@; border: none; transition: all 240ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
switch:checked { background: @primary@; }
switch slider { border-radius: 999px; background: @on_surface_variant@; transition: all 240ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
switch:checked slider { background: @on_primary@; }

scale trough { min-height: 6px; border-radius: 999px; background: @surface_high@; }
scale highlight { border-radius: 999px; background: @primary@; }
scale slider { min-width: 16px; min-height: 16px; border-radius: 999px; background: @primary@; border: 2px solid @bg@; transition: all 180ms ease; }

notebook > header { background: @surface_dim@; border-bottom: none; }
notebook > header tab { border-radius: 10px; margin: 4px; padding: 6px 14px; color: @on_surface_variant@; transition: all 220ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
notebook > header tab:checked { background: @surface_high@; color: @primary@; font-weight: 700; }

popover contents { background: @surface_low@; color: @on_surface@; border: 1px solid rgba(136, 192, 208, 0.14); border-radius: 14px; padding: 8px; }

.calc-display { background: @surface_dim@; border: none; border-radius: 14px; padding: 16px; font-size: 30px; font-weight: 700; color: @on_surface@; }
button.calc-btn { min-height: 48px; font-size: 16px; font-weight: 600; border-radius: 12px; background: @surface_high@; color: @on_surface@; border: none; transition: all 200ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 15ms; }
button.calc-btn:hover { background: @surface_highest@; }
button.calc-btn.calc-op { background: #354150; color: @primary@; }
button.calc-btn.calc-op:hover { background: #3e4d5f; }
button.calc-btn.calc-eq { background: @primary@; color: @on_primary@; font-weight: 700; }

progressbar trough { min-height: 8px; border-radius: 999px; background: @surface_high@; }
progressbar progress { min-height: 8px; border-radius: 999px; background: @primary@; transition: all 260ms ease; }

list { background: transparent; }
row { background: transparent; border-radius: 10px; margin: 1px 8px; padding: 4px 8px; transition: background 220ms cubic-bezier(0.2, 0.0, 0.0, 1.0) 20ms; }
row:hover { background: rgba(59, 66, 82, 0.50); }
row:selected { background: rgba(136, 192, 208, 0.18); border-radius: 10px; }

/* Custom About dialog matching Kanso Settings About.qml (no GtkAboutDialog stack overlap) */
.about-badge { background: @surface_high@; color: @primary@; border-radius: 999px; padding: 3px 12px; font-size: 12px; font-weight: 700; }
.about-app-title { font-size: 20px; font-weight: 700; color: @on_surface@; }
stack { background: @bg@; }
scrollbar { background: transparent; }
scrollbar slider { min-width: 5px; min-height: 5px; border-radius: 999px; background: rgba(216, 222, 233, 0.22); transition: background 200ms ease; }
scrollbar slider:hover { background: rgba(136, 192, 208, 0.60); }
";

fn json_color<'a>(json: &'a str, key: &str, fallback: &'a str) -> &'a str {
    let pat = format!("\"{key}\"");
    if let Some(pos) = json.find(&pat) {
        let rest = &json[pos + pat.len()..];
        if let Some(colon) = rest.find(':') {
            let after_colon = rest[colon + 1..].trim_start();
            if let Some(stripped) = after_colon.strip_prefix('"') {
                if let Some(end) = stripped.find('"') {
                    let val = &stripped[..end];
                    if val.starts_with('#') {
                        return val;
                    }
                }
            }
        }
    }
    fallback
}

fn build_dynamic_css() -> String {
    let home = std::env::var("HOME").unwrap_or_default();
    let colors_path = format!("{home}/.local/state/quickshell/user/generated/colors.json");
    let json = std::fs::read_to_string(colors_path).unwrap_or_default();

    let bg = json_color(&json, "background", "#2e3440");
    let surface_dim = json_color(&json, "surface_dim", "#242933");
    let surface_lowest = json_color(&json, "surface_container_lowest", "#1e222a");
    let surface_low = json_color(&json, "surface_container_low", "#292e39");
    let surface_high = json_color(&json, "surface_container_high", "#3b4252");
    let surface_highest = json_color(&json, "surface_container_highest", "#434c5e");
    let on_surface = json_color(&json, "on_surface", "#eceff4");
    let on_surface_variant = json_color(&json, "on_surface_variant", "#d8dee9");
    let primary = json_color(&json, "primary", "#88c0d0");
    let on_primary = json_color(&json, "on_primary", "#2e3440");
    let error = json_color(&json, "error", "#bf616a");
    let error_container = json_color(&json, "error_container", "#4c2b30");

    DEFAULT_CSS
        .replace("@bg@", bg)
        .replace("@surface_dim@", surface_dim)
        .replace("@surface_lowest@", surface_lowest)
        .replace("@surface_low@", surface_low)
        .replace("@surface_high@", surface_high)
        .replace("@surface_highest@", surface_highest)
        .replace("@on_surface@", on_surface)
        .replace("@on_surface_variant@", on_surface_variant)
        .replace("@primary@", primary)
        .replace("@on_primary@", on_primary)
        .replace("@error@", error)
        .replace("@error_container@", error_container)
}

pub fn apply_nord_css() {
    let provider = CssProvider::new();
    let css = build_dynamic_css();
    provider.load_from_data(&css);
    if let Some(display) = gtk4::gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_USER + 10,
        );
    }
    if let Some(settings) = gtk4::Settings::default() {
        settings.set_gtk_icon_theme_name(Some("Kanso-MaterialYou"));
        settings.set_gtk_enable_animations(true);
    }
}

fn icon_for_title(title: &str) -> &'static str {
    let t = title.to_lowercase();
    if t.contains("calculator") { "kanso-calculator" }
    else if t.contains("camera") { "kanso-camera" }
    else if t.contains("boxes") { "kanso-boxes" }
    else if t.contains("color") { "kanso-color-profiles" }
    else if t.contains("disk") { "kanso-disks" }
    else if t.contains("document") { "kanso-document-viewer" }
    else if t.contains("editor") { "kanso-editor" }
    else if t.contains("files") { "kanso-files" }
    else if t.contains("help") { "kanso-help" }
    else if t.contains("image") || t.contains("viewer") { "kanso-image-viewer" }
    else if t.contains("log") { "kanso-logs" }
    else if t.contains("monitor") { "kanso-system-monitor" }
    else if t.contains("report") || t.contains("problem") { "kanso-problem-reporting" }
    else if t.contains("software") || t.contains("package") { "kanso-software" }
    else if t.contains("tweak") { "kanso-tweaks" }
    else if t.contains("terminal") { "kanso-terminal" }
    else { "kanso-de" }
}

pub fn show_kanso_about(parent: &ApplicationWindow, app_title: &str) {
    let win = Window::builder()
        .transient_for(parent)
        .modal(true)
        .resizable(false)
        .default_width(380)
        .title(&format!("About {app_title}"))
        .build();

    let hdr = HeaderBar::new();
    hdr.set_show_title_buttons(false);
    let close_btn = Button::from_icon_name("window-close-symbolic");
    close_btn.add_css_class("flat");
    {
        let w = win.clone();
        close_btn.connect_clicked(move |_| w.close());
    }
    hdr.pack_end(&close_btn);
    win.set_titlebar(Some(&hdr));

    let root = GtkBox::new(Orientation::Vertical, 12);
    root.set_margin_top(12);
    root.set_margin_bottom(22);
    root.set_margin_start(24);
    root.set_margin_end(24);
    root.set_halign(gtk4::Align::Center);

    let icon = Image::from_icon_name(icon_for_title(app_title));
    icon.set_pixel_size(72);
    icon.set_halign(gtk4::Align::Center);

    let title_lbl = Label::new(Some(app_title));
    title_lbl.add_css_class("about-app-title");
    title_lbl.set_halign(gtk4::Align::Center);

    let ver_lbl = Label::new(Some("0.2.0"));
    ver_lbl.add_css_class("about-badge");
    ver_lbl.set_halign(gtk4::Align::Center);

    let desc_lbl = Label::new(Some("Native Rust / GTK4 app for Kanso DE (簡素)"));
    desc_lbl.add_css_class("kanso-muted");
    desc_lbl.set_halign(gtk4::Align::Center);

    let info_card = GtkBox::new(Orientation::Vertical, 6);
    info_card.add_css_class("kanso-card");
    info_card.set_margin_top(6);

    for (k, v) in [
        ("Project", "Kanso Desktop Environment"),
        ("Authors", "Kanso DE Contributors"),
        ("Copyright", "© 2026 Kanso DE Project"),
    ] {
        let row = GtkBox::new(Orientation::Horizontal, 16);
        let kl = Label::new(Some(k));
        kl.add_css_class("kanso-muted");
        kl.set_halign(gtk4::Align::Start);
        kl.set_hexpand(true);
        let vl = Label::new(Some(v));
        vl.add_css_class("kanso-val");
        vl.set_halign(gtk4::Align::End);
        row.append(&kl);
        row.append(&vl);
        info_card.append(&row);
    }

    root.append(&icon);
    root.append(&title_lbl);
    root.append(&ver_lbl);
    root.append(&desc_lbl);
    root.append(&info_card);

    win.set_child(Some(&root));
    win.present();
}

pub fn build_window(app: &Application, title: &str, w: i32, h: i32) -> (ApplicationWindow, HeaderBar) {
    apply_nord_css();
    let window = ApplicationWindow::builder()
        .application(app)
        .title(title)
        .default_width(w)
        .default_height(h)
        .build();
    let header = HeaderBar::new();
    crate::attach_minimize_button(&header);

    let about_btn = Button::from_icon_name("dialog-information-symbolic");
    about_btn.add_css_class("flat");
    about_btn.set_tooltip_text(Some("About"));
    let win_ref = window.clone();
    let app_title = title.to_string();
    about_btn.connect_clicked(move |_| {
        show_kanso_about(&win_ref, &app_title);
    });
    header.pack_end(&about_btn);

    window.set_titlebar(Some(&header));
    (window, header)
}

pub fn make_card(title: &str, subtitle: Option<&str>) -> GtkBox {
    let card = GtkBox::new(Orientation::Vertical, 6);
    card.add_css_class("kanso-card");
    let t = Label::new(Some(title));
    t.add_css_class("kanso-title");
    t.set_halign(gtk4::Align::Start);
    card.append(&t);
    if let Some(sub) = subtitle {
        let s = Label::new(Some(sub));
        s.add_css_class("kanso-muted");
        s.set_halign(gtk4::Align::Start);
        s.set_wrap(true);
        card.append(&s);
    }
    card
}

pub fn run_non_unique<F>(app_id: &str, argv0: &str, builder: F) -> i32
where
    F: Fn(&Application) + 'static,
{
    let app = Application::builder()
        .application_id(app_id)
        .flags(gtk4::gio::ApplicationFlags::NON_UNIQUE)
        .build();
    app.connect_activate(builder);
    app.run_with_args(&[argv0]).into()
}
