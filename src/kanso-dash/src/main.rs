//! kanso-dash: Fast Rust/GTK4 Wayland dock for Kanso DE.
//!
//! Renders a Kanso Dash style floating glassmorphic bar at the bottom
//! of the screen using `gtk4-layer-shell`, with Nord Polar Night / Frost
//! styling, pinned favorites, live Hyprland running-window indicators, and an
//! Overview/App Grid trigger.

use gtk4::gio;
use gtk4::glib;
use gtk4::prelude::*;
use gtk4::{Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, Image, Orientation, Separator};
use gtk4_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};
use serde::Deserialize;
use std::cell::OnceCell;
use std::collections::HashMap;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::Command;
use std::sync::mpsc;
use std::thread;

const APP_ID: &str = "org.kansode.Dash";

const DEFAULT_PINNED: &[&str] = &[
    "org.kansode.Terminal.desktop",
    "org.kansode.Files.desktop",
    "org.mozilla.firefox.desktop",
    "firefox.desktop",
    "brave-browser.desktop",
    "com.mitchellh.ghostty.desktop",
    "org.kansode.Editor.desktop",
    "org.kansode.Settings.desktop",
    "org.kansode.Software.desktop",
    "code.desktop",
    "com.microsoft.VSCode.desktop",
];

const NORD_DASH_CSS: &str = r#"
window {
    background: transparent;
}

.kanso-dock {
    background-color: rgba(46, 52, 64, 0.78);
    border: 1px solid rgba(136, 192, 208, 0.28);
    border-radius: 22px;
    padding: 6px 10px;
}

.dock-item {
    background: transparent;
    border: none;
    outline: none;
    box-shadow: none;
    border-radius: 14px;
    padding: 6px 8px 4px 8px;
    transition: background-color 150ms ease, transform 150ms ease;
}

.dock-item:focus,
.dock-item:focus-visible {
    outline: none;
    box-shadow: none;
}

.dock-item:hover {
    background-color: rgba(136, 192, 208, 0.20);
}

.dock-item.active {
    background-color: rgba(136, 192, 208, 0.24);
}

.dock-dot {
    min-width: 6px;
    min-height: 4px;
    border-radius: 999px;
    background-color: transparent;
    margin-top: 3px;
}

.dock-dot.running {
    min-width: 10px;
    background-color: #88c0d0;
}

.dock-dot.focused {
    min-width: 18px;
    background-color: #eceff4;
}

.dock-sep {
    background-color: rgba(216, 222, 233, 0.22);
    min-width: 1px;
    margin: 6px 4px;
}
"#;

#[derive(Debug, Deserialize)]
struct HyprClient {
    address: String,
    class: String,
    #[serde(default)]
    title: String,
}

#[derive(Debug, Deserialize)]
struct HyprActiveWindow {
    #[serde(default)]
    address: String,
}

#[derive(Clone, Debug)]
struct DockEntry {
    id: String,
    name: String,
    icon_name: String,
    running_addr: Option<String>,
    is_focused: bool,
    desktop_info: Option<gio::DesktopAppInfo>,
}

fn load_pinned_ids() -> Vec<String> {
    if let Some(cfg) = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
    {
        let path = cfg.join("kanso/dash-pinned");
        if let Ok(content) = std::fs::read_to_string(path) {
            let ids: Vec<String> = content
                .lines()
                .map(str::trim)
                .filter(|l| !l.is_empty() && !l.starts_with('#'))
                .map(String::from)
                .collect();
            if !ids.is_empty() {
                return ids;
            }
        }
    }
    DEFAULT_PINNED.iter().map(|s| (*s).to_string()).collect()
}

fn hypr_ipc_query(payload: &str) -> Option<String> {
    let runtime = std::env::var("XDG_RUNTIME_DIR").ok()?;
    let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    let sock_path = PathBuf::from(runtime).join("hypr").join(sig).join(".socket.sock");
    let mut stream = UnixStream::connect(sock_path).ok()?;
    stream.write_all(payload.as_bytes()).ok()?;
    let mut out = String::new();
    stream.read_to_string(&mut out).ok()?;
    Some(out)
}

fn query_hypr_clients() -> (Vec<HyprClient>, String) {
    let clients = hypr_ipc_query("j/clients")
        .and_then(|s| serde_json::from_str::<Vec<HyprClient>>(&s).ok())
        .unwrap_or_default();

    let active_addr = hypr_ipc_query("j/activewindow")
        .and_then(|s| serde_json::from_str::<HyprActiveWindow>(&s).ok())
        .map(|a| a.address)
        .unwrap_or_default();

    (clients, active_addr)
}

fn normalize_key(s: &str) -> String {
    s.trim_end_matches(".desktop").to_lowercase()
}

/// Cache desktop app index once on the GTK main thread so window events never rescan `/usr/share/applications`.
fn find_desktop_for_class(class: &str) -> Option<gio::DesktopAppInfo> {
    thread_local! {
        static INDEX: OnceCell<HashMap<String, gio::DesktopAppInfo>> = const { OnceCell::new() };
    }
    let target = normalize_key(class);
    if target.is_empty() {
        return None;
    }
    INDEX.with(|cell| {
        let map = cell.get_or_init(|| {
            let mut m = HashMap::new();
            for app in gio::AppInfo::all() {
                if let Ok(desktop) = app.downcast::<gio::DesktopAppInfo>() {
                    if let Some(id) = desktop.id() {
                        let norm = normalize_key(id.as_str());
                        if let Some(short) = norm.rsplit('.').next() {
                            m.entry(short.to_string()).or_insert_with(|| desktop.clone());
                        }
                        m.entry(norm).or_insert_with(|| desktop.clone());
                    }
                    if let Some(wm) = desktop.startup_wm_class() {
                        m.entry(wm.to_lowercase()).or_insert(desktop);
                    }
                }
            }
            m
        });
        map.get(&target).cloned()
    })
}

fn build_dock_entries() -> Vec<DockEntry> {
    let (clients, active_addr) = query_hypr_clients();

    // Map normalized window class -> (first address, is_any_focused)
    let mut running_map: HashMap<String, (String, bool)> = HashMap::new();
    for c in &clients {
        let key = normalize_key(&c.class);
        if key.is_empty() {
            continue;
        }
        let focused = c.address == active_addr;
        running_map
            .entry(key)
            .and_modify(|e| {
                if focused {
                    e.0 = c.address.clone();
                    e.1 = true;
                }
            })
            .or_insert((c.address.clone(), focused));
    }

    let mut entries = Vec::new();
    let mut seen_classes = HashMap::new();

    for desktop_id in load_pinned_ids() {
        let Some(info) = gio::DesktopAppInfo::new(&desktop_id) else {
            continue;
        };
        let norm_id = normalize_key(&desktop_id);
        let wm_class = info
            .startup_wm_class()
            .map(|s| normalize_key(s.as_str()))
            .unwrap_or_else(|| norm_id.clone());

        let running = running_map
            .get(&wm_class)
            .or_else(|| running_map.get(&norm_id))
            .or_else(|| {
                let short = norm_id.rsplit('.').next().unwrap_or(&norm_id);
                running_map.get(short)
            })
            .cloned();

        seen_classes.insert(wm_class.clone(), true);
        seen_classes.insert(norm_id.clone(), true);
        if let Some(short) = norm_id.rsplit('.').next() {
            seen_classes.insert(short.to_string(), true);
        }

        let icon_name = info
            .icon()
            .and_then(|i| IconExt::to_string(&i))
            .map(|g| g.to_string())
            .unwrap_or_else(|| "application-x-executable".to_string());

        entries.push(DockEntry {
            id: desktop_id,
            name: info.display_name().to_string(),
            icon_name,
            running_addr: running.as_ref().map(|r| r.0.clone()),
            is_focused: running.as_ref().map(|r| r.1).unwrap_or(false),
            desktop_info: Some(info),
        });
    }

    // Append unpinned running windows (Kanso Dash behavior)
    for c in clients {
        let key = normalize_key(&c.class);
        if key.is_empty() || seen_classes.contains_key(&key) {
            continue;
        }
        seen_classes.insert(key.clone(), true);
        let info = find_desktop_for_class(&c.class);
        let icon_name = info
            .as_ref()
            .and_then(|d| d.icon())
            .and_then(|i| IconExt::to_string(&i))
            .map(|g| g.to_string())
            .unwrap_or_else(|| key.clone());
        let name = info
            .as_ref()
            .map(|d| d.display_name().to_string())
            .unwrap_or_else(|| if c.title.is_empty() { c.class.clone() } else { c.title.clone() });

        entries.push(DockEntry {
            id: key,
            name,
            icon_name,
            running_addr: Some(c.address.clone()),
            is_focused: c.address == active_addr,
            desktop_info: info,
        });
    }

    entries
}

fn populate_dock(container: &GtkBox) {
    while let Some(child) = container.first_child() {
        container.remove(&child);
    }

    for entry in build_dock_entries() {
        let btn = Button::new();
        btn.add_css_class("dock-item");
        if entry.is_focused {
            btn.add_css_class("active");
        }
        btn.set_tooltip_text(Some(&entry.name));

        let inner = GtkBox::new(Orientation::Vertical, 0);
        inner.set_halign(gtk4::Align::Center);

        let img = Image::from_icon_name(&entry.icon_name);
        img.set_pixel_size(36);
        inner.append(&img);

        let dot = GtkBox::new(Orientation::Horizontal, 0);
        dot.set_halign(gtk4::Align::Center);
        dot.add_css_class("dock-dot");
        if entry.is_focused {
            dot.add_css_class("focused");
        } else if entry.running_addr.is_some() {
            dot.add_css_class("running");
        }
        inner.append(&dot);

        btn.set_child(Some(&inner));

        let addr_opt = entry.running_addr.clone();
        let desktop_opt = entry.desktop_info.clone();
        btn.connect_clicked(move |_| {
            if let Some(addr) = &addr_opt {
                let _ = hypr_ipc_query(&format!(
                    "dispatch hl.dsp.focus({{ window = 'address:{addr}' }})"
                ));
            } else if let Some(info) = &desktop_opt {
                let ctx = gio::AppLaunchContext::new();
                
                
                let _ = info.launch(&[], Some(&ctx));
            }
        });

        container.append(&btn);
    }

    let sep = Separator::new(Orientation::Vertical);
    sep.add_css_class("dock-sep");
    container.append(&sep);

    // Kanso-style Show Apps / Overview button
    let apps_btn = Button::new();
    apps_btn.add_css_class("dock-item");
    apps_btn.set_tooltip_text(Some("Show Applications (Super + Space)"));
    let apps_inner = GtkBox::new(Orientation::Vertical, 0);
    let apps_img = Image::from_icon_name("view-app-grid-symbolic");
    apps_img.set_pixel_size(32);
    apps_inner.append(&apps_img);
    let spacer_dot = GtkBox::new(Orientation::Horizontal, 0);
    spacer_dot.add_css_class("dock-dot");
    apps_inner.append(&spacer_dot);
    apps_btn.set_child(Some(&apps_inner));
    apps_btn.connect_clicked(|_| {
        let _ = Command::new("kanso-overview").spawn();
    });
    container.append(&apps_btn);
}

fn spawn_hyprland_watcher(tx: mpsc::Sender<()>) {
    thread::spawn(move || {
        let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_default();
        let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
        let sock_path = PathBuf::from(runtime).join("hypr").join(sig).join(".socket2.sock");

        if let Ok(stream) = UnixStream::connect(sock_path) {
            let reader = BufReader::new(stream);
            for line in reader.lines().map_while(Result::ok) {
                if line.starts_with("openwindow>>")
                    || line.starts_with("closewindow>>")
                    || line.starts_with("activewindow>>")
                {
                    let _ = tx.send(());
                }
            }
        }
    });
}

fn build_ui(app: &Application) {
    let provider = CssProvider::new();
    provider.load_from_data(NORD_DASH_CSS);
    if let Some(display) = gtk4::gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }

    let window = ApplicationWindow::builder()
        .application(app)
        .title("kanso-dash")
        .build();

    // Configure Wayland layer-shell as a bottom floating dock that never steals focus
    window.init_layer_shell();
    window.set_namespace(Some("kanso-dash"));
    window.set_layer(Layer::Top);
    window.set_keyboard_mode(KeyboardMode::None);
    window.set_anchor(Edge::Bottom, true);
    window.set_margin(Edge::Bottom, 8);
    window.set_exclusive_zone(64);

    let dock_box = GtkBox::new(Orientation::Horizontal, 4);
    dock_box.add_css_class("kanso-dock");
    populate_dock(&dock_box);

    window.set_child(Some(&dock_box));
    window.present();

    let (tx, rx) = mpsc::channel::<()>();
    spawn_hyprland_watcher(tx);

    let dock_weak = dock_box.downgrade();
    glib::timeout_add_local(std::time::Duration::from_millis(80), move || {
        let mut dirty = false;
        while rx.try_recv().is_ok() {
            dirty = true;
        }
        if dirty {
            if let Some(dock) = dock_weak.upgrade() {
                populate_dock(&dock);
            }
        }
        glib::ControlFlow::Continue
    });
}

fn main() -> glib::ExitCode {
    let app = Application::builder().application_id(APP_ID).build();
    app.connect_activate(build_ui);
    app.run()
}
