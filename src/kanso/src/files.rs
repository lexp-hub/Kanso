//! Native Rust + GTK4 File Manager for Kanso DE (`kanso files` / `kanso-files`).
//!
//! Classic GTK4 Files layout & ergonomics + community-requested power features:
//! - Interactive Breadcrumb pathbar (click any segment) + `Ctrl+L` editable path entry
//! - Collapsible Search bar (`Ctrl+F`), Sort options (Name, Size, Modified, Type)
//! - Sidebar with Recent, Places, Trash (view & empty), persistent Bookmarks, and Disk meter
//! - Hamburger menu (`☰`) for Hidden Files (`Ctrl+H`), New Folder/File, Split View (`F3`)
//! - Dual-Pane Split View (`F3`) for effortless side-by-side file management
//! - Quick Preview & Properties inspector (`Space`) for images, text/code, and metadata
//! - Full right-click context menu: Open, Rename, Cut/Copy/Paste, Compress (.zip), Extract Here,
//!   Copy Path, Bookmark, Move to Trash, Open in Ghostty

use gtk4::gdk;
use gtk4::gio;
use gtk4::prelude::*;
use gtk4::{
    Application, ApplicationWindow, Box as GtkBox, Button, CheckButton, CssProvider, Entry,
    FlowBox, GestureClick, HeaderBar, Image, Label, ListBox, ListBoxRow, MenuButton, Orientation,
    Picture, Popover, ProgressBar, ScrolledWindow, SearchEntry, Separator, ToggleButton,
};
use std::cell::RefCell;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::rc::Rc;

const APP_ID: &str = "org.kansode.Files";

const FILES_CSS: &str = r#"
.path-pill {
    background-color: #242933;
    border-radius: 10px;
    padding: 2px 6px;
}

.crumb-btn {
    padding: 3px 8px;
    border-radius: 8px;
    font-size: 13px;
    color: #eceff4;
    transition: all 280ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 20ms;
}

.crumb-btn:hover {
    background-color: rgba(136, 192, 208, 0.14);
}

.tab-bar {
    background-color: #242933;
    padding: 4px 10px;
}

.tab-btn {
    background-color: transparent;
    border-radius: 10px;
    padding: 4px 10px;
    font-size: 12.5px;
    color: #d8dee9;
    transition: all 280ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 20ms;
}

.tab-btn:hover {
    background-color: rgba(136, 192, 208, 0.12);
    color: #eceff4;
}

.tab-btn-active {
    background-color: #3b4252;
    color: #88c0d0;
    font-weight: 700;
}

.inspector-pane {
    background-color: #242933;
    padding: 12px;
}

.sidebar-heading {
    font-size: 11px;
    font-weight: 700;
    color: #88c0d0;
    padding: 8px 14px 2px 14px;
}

.disk-box {
    padding: 10px 12px;
}

.disk-label {
    font-size: 11px;
    color: #d8dee9;
}

.file-tile {
    padding: 10px;
    border-radius: 12px;
    min-width: 96px;
    transition: all 260ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 20ms;
}

.file-tile-list {
    padding: 6px 12px;
    border-radius: 10px;
    transition: all 260ms cubic-bezier(0.05, 0.7, 0.1, 1.0) 20ms;
}

.file-tile:hover,
.file-tile-list:hover {
    background-color: rgba(136, 192, 208, 0.10);
}

.file-name {
    font-size: 12px;
    color: #eceff4;
}

.pane-active {
    background-color: rgba(136, 192, 208, 0.04);
    border-radius: 12px;
}

.status-bar {
    background-color: #242933;
    padding: 5px 14px;
    font-size: 11.5px;
    color: #d8dee9;
}

.menu-item-btn {
    padding: 6px 10px;
    border-radius: 8px;
}

.preview-mono {
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    color: #d8dee9;
    background-color: #1e222a;
    border-radius: 10px;
    padding: 8px;
}
"#;

#[derive(Clone, Copy, PartialEq)]
enum SortBy {
    Name,
    Size,
    Modified,
}

#[derive(Clone, Copy, PartialEq)]
enum ViewMode {
    Normal,
    Recent,
    Trash,
}

#[derive(Clone)]
struct PaneState {
    current: PathBuf,
    history: Vec<PathBuf>,
    forward: Vec<PathBuf>,
    mode: ViewMode,
}

struct AppState {
    panes: [PaneState; 2],
    tabs: Vec<PaneState>,
    active_tab: usize,
    active_pane: usize,
    split_view: bool,
    show_hidden: bool,
    list_view: bool,
    sort_by: SortBy,
    filter: String,
    clipboard: Option<(PathBuf, bool)>,
    bookmarks: Vec<PathBuf>,
}

fn bookmarks_file() -> PathBuf {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/tmp"));
    home.join(".config/kanso/bookmarks.json")
}

fn load_bookmarks() -> Vec<PathBuf> {
    let Ok(txt) = std::fs::read_to_string(bookmarks_file()) else {
        return Vec::new();
    };
    serde_json::from_str::<Vec<String>>(&txt)
        .unwrap_or_default()
        .into_iter()
        .map(PathBuf::from)
        .filter(|p| p.exists())
        .collect()
}

fn save_bookmarks(bookmarks: &[PathBuf]) {
    let path = bookmarks_file();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let list: Vec<String> = bookmarks.iter().map(|p| p.to_string_lossy().to_string()).collect();
    if let Ok(json) = serde_json::to_string_pretty(&list) {
        let _ = std::fs::write(path, json);
    }
}

fn trash_dir() -> PathBuf {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/tmp"));
    home.join(".local/share/Trash/files")
}

fn read_recent_files() -> Vec<PathBuf> {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"));
    let xbel = home.join(".local/share/recently-used.xbel");
    let mut out = Vec::new();
    if let Ok(txt) = std::fs::read_to_string(xbel) {
        for line in txt.lines() {
            if let Some(pos) = line.find("href=\"file://") {
                let rest = &line[pos + 13..];
                if let Some(end) = rest.find('"') {
                    let decoded = rest[..end].replace("%20", " ");
                    let p = PathBuf::from(decoded);
                    if p.exists() && !out.contains(&p) {
                        out.push(p);
                    }
                }
            }
        }
    }
    out.reverse();
    out.truncate(60);
    out
}

fn format_bytes(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KB", "MB", "GB", "TB"];
    let mut val = bytes as f64;
    let mut idx = 0;
    while val >= 1024.0 && idx < UNITS.len() - 1 {
        val /= 1024.0;
        idx += 1;
    }
    if idx == 0 {
        format!("{bytes} B")
    } else {
        format!("{val:.1} {}", UNITS[idx])
    }
}

fn disk_usage_for(path: &Path) -> Option<(u64, u64)> {
    let out = Command::new("df")
        .args(["-B1", "--output=used,size", &path.to_string_lossy()])
        .output()
        .ok()?;
    let txt = String::from_utf8_lossy(&out.stdout);
    let line = txt.lines().nth(1)?;
    let mut parts = line.split_whitespace();
    let used: u64 = parts.next()?.parse().ok()?;
    let total: u64 = parts.next()?.parse().ok()?;
    Some((used, total))
}

fn copy_recursively(src: &Path, dst: &Path) -> std::io::Result<()> {
    if src.is_dir() {
        std::fs::create_dir_all(dst)?;
        for entry in std::fs::read_dir(src)? {
            let entry = entry?;
            copy_recursively(&entry.path(), &dst.join(entry.file_name()))?;
        }
    } else {
        std::fs::copy(src, dst)?;
    }
    Ok(())
}

fn show_rename_popover(anchor: &gtk4::Widget, target: PathBuf, on_done: Rc<dyn Fn()>) {
    let pop = Popover::new();
    pop.set_parent(anchor);
    let box_v = GtkBox::new(Orientation::Vertical, 8);
    box_v.set_margin_top(8);
    box_v.set_margin_bottom(8);
    box_v.set_margin_start(8);
    box_v.set_margin_end(8);
    let entry = Entry::new();
    entry.set_text(target.file_name().and_then(|s| s.to_str()).unwrap_or(""));
    let btn = Button::with_label("Rename");
    box_v.append(&entry);
    box_v.append(&btn);
    pop.set_child(Some(&box_v));

    let pop_c = pop.clone();
    let do_rename = move || {
        let new_name = entry.text().trim().to_string();
        if !new_name.is_empty() {
            if let Some(parent) = target.parent() {
                let _ = std::fs::rename(&target, parent.join(new_name));
                on_done();
            }
        }
        pop_c.popdown();
    };
    btn.connect_clicked(move |_| do_rename());
    pop.popup();
}

fn make_create_popover(
    anchor: &gtk4::Widget,
    is_dir: bool,
    state: Rc<RefCell<AppState>>,
    refresh: Rc<dyn Fn()>,
) {
    let pop = Popover::new();
    pop.set_parent(anchor);
    let box_v = GtkBox::new(Orientation::Vertical, 8);
    box_v.set_margin_top(8);
    box_v.set_margin_bottom(8);
    box_v.set_margin_start(8);
    box_v.set_margin_end(8);

    let entry = Entry::new();
    entry.set_placeholder_text(Some(if is_dir { "Folder name..." } else { "file.txt..." }));
    let create_btn = Button::with_label(if is_dir { "Create Folder" } else { "Create File" });
    box_v.append(&entry);
    box_v.append(&create_btn);
    pop.set_child(Some(&box_v));

    let pop_c = pop.clone();
    let do_create = move || {
        let name = entry.text().trim().to_string();
        if !name.is_empty() {
            let cur = {
                let st = state.borrow();
                st.panes[st.active_pane].current.clone()
            };
            let target = cur.join(name);
            let ok = if is_dir {
                std::fs::create_dir_all(&target).is_ok()
            } else {
                std::fs::OpenOptions::new()
                    .create_new(true)
                    .write(true)
                    .open(&target)
                    .is_ok()
            };
            if ok {
                refresh();
            }
        }
        pop_c.popdown();
    };
    create_btn.connect_clicked(move |_| do_create());
    pop.popup();
}

fn open_item_context_menu(
    anchor: &gtk4::Widget,
    x: f64,
    y: f64,
    item_path: PathBuf,
    is_dir: bool,
    state: Rc<RefCell<AppState>>,
    refresh: Rc<dyn Fn()>,
    refresh_bookmarks: Rc<dyn Fn()>,
    open_fn: Rc<dyn Fn(&Path)>,
    preview_fn: Rc<dyn Fn(&Path)>,
) {
    let pop = Popover::new();
    pop.set_parent(anchor);
    pop.set_pointing_to(Some(&gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
    pop.set_has_arrow(false);

    let box_v = GtkBox::new(Orientation::Vertical, 2);
    box_v.set_margin_top(6);
    box_v.set_margin_bottom(6);
    box_v.set_margin_start(6);
    box_v.set_margin_end(6);

    let add_action = |label: &str, cb: Box<dyn Fn()>| {
        let b = Button::with_label(label);
        b.add_css_class("flat");
        b.add_css_class("menu-item-btn");
        if let Some(lbl) = b.child().and_then(|w| w.downcast::<Label>().ok()) {
            lbl.set_halign(gtk4::Align::Start);
        }
        let pop_c = pop.clone();
        b.connect_clicked(move |_| {
            pop_c.popdown();
            cb();
        });
        box_v.append(&b);
    };

    {
        let p = item_path.clone();
        let open_fn = open_fn.clone();
        add_action("Open", Box::new(move || open_fn(&p)));
    }
    {
        let p = item_path.clone();
        let pf = preview_fn.clone();
        add_action("Quick Preview / Properties", Box::new(move || pf(&p)));
    }
    {
        let anchor_c = anchor.clone();
        let p = item_path.clone();
        let refresh = refresh.clone();
        add_action(
            "Rename...",
            Box::new(move || show_rename_popover(&anchor_c, p.clone(), refresh.clone())),
        );
    }

    box_v.append(&Separator::new(Orientation::Horizontal));

    {
        let st = state.clone();
        let p = item_path.clone();
        add_action("Copy", Box::new(move || st.borrow_mut().clipboard = Some((p.clone(), false))));
    }
    {
        let st = state.clone();
        let p = item_path.clone();
        add_action("Cut", Box::new(move || st.borrow_mut().clipboard = Some((p.clone(), true))));
    }
    {
        let p = item_path.clone();
        add_action(
            "Copy Path",
            Box::new(move || {
                if let Some(d) = gdk::Display::default() {
                    d.clipboard().set_text(&p.to_string_lossy());
                }
            }),
        );
    }

    // Archive extras (Compress to .zip / Extract archive)
    let ext = item_path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_lowercase();
    if matches!(ext.as_str(), "zip" | "tar" | "gz" | "xz" | "tgz") {
        let p = item_path.clone();
        let rf = refresh.clone();
        add_action(
            "Extract Here",
            Box::new(move || {
                if let Some(parent) = p.parent() {
                    let ok = if ext == "zip" {
                        Command::new("unzip").args(["-o", &p.to_string_lossy(), "-d", &parent.to_string_lossy()]).status().is_ok()
                    } else {
                        Command::new("tar").args(["-xf", &p.to_string_lossy(), "-C", &parent.to_string_lossy()]).status().is_ok()
                    };
                    if ok {
                        rf();
                    }
                }
            }),
        );
    } else {
        let p = item_path.clone();
        let rf = refresh.clone();
        add_action(
            "Compress (.zip)",
            Box::new(move || {
                if let (Some(parent), Some(name)) = (p.parent(), p.file_name()) {
                    let zip_name = format!("{}.zip", name.to_string_lossy());
                    let _ = Command::new("zip")
                        .current_dir(parent)
                        .args(["-r", &zip_name, &name.to_string_lossy()])
                        .status();
                    rf();
                }
            }),
        );
    }

    if is_dir {
        let already = state.borrow().bookmarks.contains(&item_path);
        let st = state.clone();
        let p = item_path.clone();
        let rb = refresh_bookmarks.clone();
        add_action(
            if already { "Remove Bookmark" } else { "Add to Bookmarks" },
            Box::new(move || {
                let mut s = st.borrow_mut();
                if let Some(pos) = s.bookmarks.iter().position(|x| x == &p) {
                    s.bookmarks.remove(pos);
                } else {
                    s.bookmarks.push(p.clone());
                }
                save_bookmarks(&s.bookmarks);
                drop(s);
                rb();
            }),
        );
        let p_term = item_path.clone();
        add_action(
            "Open in Ghostty",
            Box::new(move || {
                let _ = Command::new("ghostty")
                    .arg(format!("--working-directory={}", p_term.display()))
                    .spawn();
            }),
        );
    }

    box_v.append(&Separator::new(Orientation::Horizontal));

    {
        let p = item_path;
        let refresh = refresh.clone();
        add_action(
            "Move to Trash",
            Box::new(move || {
                let f = gio::File::for_path(&p);
                if f.trash(gio::Cancellable::NONE).is_ok() {
                    refresh();
                }
            }),
        );
    }

    pop.set_child(Some(&box_v));
    pop.popup();
}

fn populate_pane(
    pane_idx: usize,
    flow: &FlowBox,
    state: &Rc<RefCell<AppState>>,
    refresh_cb: &Rc<dyn Fn()>,
    refresh_bookmarks: &Rc<dyn Fn()>,
    open_cb: &Rc<dyn Fn(&Path)>,
    preview_cb: &Rc<dyn Fn(&Path)>,
) -> usize {
    while let Some(child) = flow.first_child() {
        flow.remove(&child);
    }

    let (current, mode, show_hidden, list_view, sort_by, filter) = {
        let st = state.borrow();
        let p = &st.panes[pane_idx];
        (
            p.current.clone(),
            p.mode,
            st.show_hidden,
            st.list_view,
            st.sort_by,
            st.filter.to_lowercase(),
        )
    };

    let mut items: Vec<(bool, String, PathBuf, u64, u64)> = Vec::new();
    let dir_to_read = match mode {
        ViewMode::Trash => Some(trash_dir()),
        ViewMode::Normal => Some(current),
        ViewMode::Recent => None,
    };

    if let Some(dir) = dir_to_read {
        if let Ok(entries) = std::fs::read_dir(&dir) {
            for entry in entries.flatten() {
                let name = entry.file_name().to_string_lossy().to_string();
                if !show_hidden && name.starts_with('.') {
                    continue;
                }
                if !filter.is_empty() && !name.to_lowercase().contains(&filter) {
                    continue;
                }
                let p = entry.path();
                let is_dir = p.is_dir();
                let meta = entry.metadata().ok();
                let size = meta.as_ref().map(|m| m.len()).unwrap_or(0);
                let mtime = meta
                    .as_ref()
                    .and_then(|m| m.modified().ok())
                    .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                items.push((is_dir, name, p, size, mtime));
            }
        }
    } else {
        for p in read_recent_files() {
            let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("").to_string();
            if !filter.is_empty() && !name.to_lowercase().contains(&filter) {
                continue;
            }
            let is_dir = p.is_dir();
            let meta = std::fs::metadata(&p).ok();
            let size = meta.as_ref().map(|m| m.len()).unwrap_or(0);
            let mtime = meta
                .as_ref()
                .and_then(|m| m.modified().ok())
                .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                .map(|d| d.as_secs())
                .unwrap_or(0);
            items.push((is_dir, name, p, size, mtime));
        }
    }

    items.sort_by(|a, b| {
        b.0.cmp(&a.0).then_with(|| match sort_by {
            SortBy::Name => a.1.to_lowercase().cmp(&b.1.to_lowercase()),
            SortBy::Size => b.3.cmp(&a.3),
            SortBy::Modified => b.4.cmp(&a.4),
        })
    });

    flow.set_max_children_per_line(if list_view { 1 } else { 12 });
    flow.set_min_children_per_line(1);

    let count = items.len();
    for (is_dir, name, full_path, size, _) in items {
        let icon_name = if is_dir {
            "folder"
        } else {
            let ext = full_path.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
            match ext.as_str() {
                "rs" | "py" | "js" | "ts" | "lua" | "json" | "toml" | "sh" => "text-x-script",
                "png" | "jpg" | "jpeg" | "svg" | "webp" => "image-x-generic",
                "pdf" => "application-pdf",
                "zip" | "tar" | "gz" | "xz" | "rar" | "7z" => "package-x-generic",
                "mp3" | "wav" | "ogg" | "flac" => "audio-x-generic",
                "mp4" | "mkv" | "webm" => "video-x-generic",
                _ => "text-x-generic",
            }
        };

        let tile = if list_view {
            let row = GtkBox::new(Orientation::Horizontal, 12);
            row.add_css_class("file-tile-list");
            row.set_hexpand(true);
            let img = Image::from_icon_name(icon_name);
            img.set_pixel_size(22);
            let lbl = Label::new(Some(&name));
            lbl.add_css_class("file-name");
            lbl.set_hexpand(true);
            lbl.set_halign(gtk4::Align::Start);
            let meta_lbl = Label::new(Some(if is_dir { "Folder".into() } else { format_bytes(size) }.as_str()));
            meta_lbl.add_css_class("disk-label");
            row.append(&img);
            row.append(&lbl);
            row.append(&meta_lbl);
            row
        } else {
            let box_v = GtkBox::new(Orientation::Vertical, 6);
            box_v.add_css_class("file-tile");
            box_v.set_halign(gtk4::Align::Center);
            let img = Image::from_icon_name(icon_name);
            img.set_pixel_size(48);
            let lbl = Label::new(Some(&name));
            lbl.add_css_class("file-name");
            lbl.set_max_width_chars(14);
            lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
            lbl.set_justify(gtk4::Justification::Center);
            box_v.append(&img);
            box_v.append(&lbl);
            box_v
        };

        tile.set_widget_name(&full_path.to_string_lossy());

        let rclick = GestureClick::new();
        rclick.set_button(3);
        let tile_w: gtk4::Widget = tile.clone().upcast();
        let fp_c = full_path.clone();
        let st_c = state.clone();
        let rf_c = refresh_cb.clone();
        let rb_c = refresh_bookmarks.clone();
        let op_c = open_cb.clone();
        let pv_c = preview_cb.clone();
        rclick.connect_pressed(move |g, _, x, y| {
            g.set_state(gtk4::EventSequenceState::Claimed);
            st_c.borrow_mut().active_pane = pane_idx;
            open_item_context_menu(&tile_w, x, y, fp_c.clone(), is_dir, st_c.clone(), rf_c.clone(), rb_c.clone(), op_c.clone(), pv_c.clone());
        });
        tile.add_controller(rclick);

        flow.insert(&tile, -1);
    }
    count
}

fn build_ui(app: &Application, initial_dir: Option<PathBuf>) {
    crate::ui::apply_nord_css();
    let provider = CssProvider::new();
    provider.load_from_data(FILES_CSS);
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_USER + 20,
        );
    }

    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/"));
    let start_dir = initial_dir.filter(|p| p.is_dir()).unwrap_or_else(|| home.clone());

    let initial_pane = PaneState {
        current: start_dir.clone(),
        history: Vec::new(),
        forward: Vec::new(),
        mode: ViewMode::Normal,
    };

    let state = Rc::new(RefCell::new(AppState {
        panes: [
            initial_pane.clone(),
            PaneState {
                current: home.clone(),
                history: Vec::new(),
                forward: Vec::new(),
                mode: ViewMode::Normal,
            },
        ],
        tabs: vec![initial_pane],
        active_tab: 0,
        active_pane: 0,
        split_view: false,
        show_hidden: false,
        list_view: false,
        sort_by: SortBy::Name,
        filter: String::new(),
        clipboard: None,
        bookmarks: load_bookmarks(),
    }));

    let window = ApplicationWindow::builder()
        .application(app)
        .title("Files")
        .default_width(1060)
        .default_height(670)
        .build();

    let header = HeaderBar::new();
    crate::attach_minimize_button(&header);

    let back_btn = Button::from_icon_name("go-previous-symbolic");
    let fwd_btn = Button::from_icon_name("go-next-symbolic");
    let nav_box = GtkBox::new(Orientation::Horizontal, 0);
    nav_box.add_css_class("linked");
    nav_box.append(&back_btn);
    nav_box.append(&fwd_btn);

    // Classic Breadcrumb Bar + Ctrl+L Path Entry toggle
    let path_container = GtkBox::new(Orientation::Horizontal, 4);
    path_container.add_css_class("path-pill");
    path_container.set_hexpand(true);

    let crumbs_box = GtkBox::new(Orientation::Horizontal, 2);
    crumbs_box.set_hexpand(true);
    let path_entry = Entry::new();
    path_entry.set_hexpand(true);
    path_entry.set_visible(false);
    let edit_path_btn = Button::from_icon_name("document-edit-symbolic");
    edit_path_btn.add_css_class("flat");
    edit_path_btn.set_tooltip_text(Some("Edit Path (Ctrl+L)"));
    path_container.append(&crumbs_box);
    path_container.append(&path_entry);
    path_container.append(&edit_path_btn);

    let search_toggle = ToggleButton::new();
    search_toggle.set_icon_name("system-search-symbolic");
    search_toggle.set_tooltip_text(Some("Search (Ctrl+F)"));

    let new_tab_btn = Button::from_icon_name("tab-new-symbolic");
    new_tab_btn.set_tooltip_text(Some("New Tab (Ctrl+T)"));

    let split_btn = ToggleButton::new();
    split_btn.set_icon_name("view-dual-symbolic");
    split_btn.set_tooltip_text(Some("Split View (F3)"));

    let menu_btn = MenuButton::new();
    menu_btn.set_icon_name("open-menu-symbolic");
    menu_btn.set_tooltip_text(Some("View & Folder Options"));

    header.pack_start(&nav_box);
    header.set_title_widget(Some(&path_container));
    header.pack_end(&menu_btn);
    header.pack_end(&split_btn);
    header.pack_end(&new_tab_btn);
    header.pack_end(&search_toggle);
    window.set_titlebar(Some(&header));

    let root = GtkBox::new(Orientation::Horizontal, 0);

    // Sidebar: Recent + Places + Trash + Bookmarks + Disk Usage meter
    let sidebar_box = GtkBox::new(Orientation::Vertical, 0);
    sidebar_box.add_css_class("places-sidebar");
    sidebar_box.set_size_request(210, -1);

    let sidebar_scroll = ScrolledWindow::new();
    sidebar_scroll.set_vexpand(true);
    let sidebar_content = GtkBox::new(Orientation::Vertical, 2);

    let places = ListBox::new();
    let place_defs = [
        ("Recent", "document-open-recent-symbolic", PathBuf::from("__RECENT__")),
        ("Home", "user-home-symbolic", home.clone()),
        ("Desktop", "user-desktop-symbolic", home.join("Desktop")),
        ("Documents", "folder-documents-symbolic", home.join("Documents")),
        ("Downloads", "folder-download-symbolic", home.join("Downloads")),
        ("Pictures", "folder-pictures-symbolic", home.join("Pictures")),
        ("Music", "folder-music-symbolic", home.join("Music")),
        ("Trash", "user-trash-symbolic", PathBuf::from("__TRASH__")),
        ("Root /", "drive-harddisk-symbolic", PathBuf::from("/")),
    ];

    let mut place_paths = Vec::new();
    for (label, icon, p) in place_defs {
        if label != "Recent" && label != "Trash" && !p.exists() {
            continue;
        }
        let row_box = GtkBox::new(Orientation::Horizontal, 10);
        let img = Image::from_icon_name(icon);
        img.set_pixel_size(16);
        let lbl = Label::new(Some(label));
        row_box.append(&img);
        row_box.append(&lbl);
        let row = ListBoxRow::new();
        row.add_css_class("places-row");
        row.set_child(Some(&row_box));
        places.append(&row);
        place_paths.push(p);
    }
    sidebar_content.append(&places);

    let bm_hdr = Label::new(Some("BOOKMARKS"));
    bm_hdr.add_css_class("sidebar-heading");
    bm_hdr.set_halign(gtk4::Align::Start);
    sidebar_content.append(&bm_hdr);

    let bookmarks_list = ListBox::new();
    sidebar_content.append(&bookmarks_list);

    sidebar_scroll.set_child(Some(&sidebar_content));
    sidebar_box.append(&sidebar_scroll);

    if let Some((used, total)) = disk_usage_for(&home) {
        let disk_box = GtkBox::new(Orientation::Vertical, 4);
        disk_box.add_css_class("disk-box");
        let lbl = Label::new(Some(&format!("Disk: {} / {}", format_bytes(used), format_bytes(total))));
        lbl.set_halign(gtk4::Align::Start);
        lbl.add_css_class("disk-label");
        let bar = ProgressBar::new();
        bar.set_fraction((used as f64 / total as f64).clamp(0.0, 1.0));
        disk_box.append(&lbl);
        disk_box.append(&bar);
        sidebar_box.append(&disk_box);
    }

    // Collapsible Search Bar
    let search_bar_box = GtkBox::new(Orientation::Horizontal, 8);
    search_bar_box.set_margin_top(8);
    search_bar_box.set_margin_start(12);
    search_bar_box.set_margin_end(12);
    let search = SearchEntry::new();
    search.set_hexpand(true);
    search.set_placeholder_text(Some("Search files in current folder..."));
    search_bar_box.append(&search);
    search_bar_box.set_visible(false);

    // Dual-pane container
    let make_flow = || {
        let f = FlowBox::new();
        f.set_valign(gtk4::Align::Start);
        f.set_selection_mode(gtk4::SelectionMode::Single);
        f.set_activate_on_single_click(false);
        f.set_margin_top(14);
        f.set_margin_bottom(14);
        f.set_margin_start(14);
        f.set_margin_end(14);
        f.set_row_spacing(8);
        f.set_column_spacing(8);
        f
    };

    let flow0 = make_flow();
    let scroll0 = ScrolledWindow::builder().hexpand(true).vexpand(true).child(&flow0).build();
    let flow1 = make_flow();
    let scroll1 = ScrolledWindow::builder().hexpand(true).vexpand(true).child(&flow1).build();
    scroll1.set_visible(false);

    let panes_box = GtkBox::new(Orientation::Horizontal, 2);
    panes_box.set_vexpand(true);
    panes_box.append(&scroll0);
    panes_box.append(&scroll1);

    // Quick Preview / Properties Inspector Pane (Space)
    let inspector = GtkBox::new(Orientation::Vertical, 10);
    inspector.add_css_class("inspector-pane");
    inspector.set_size_request(260, -1);
    inspector.set_visible(false);

    let insp_top = GtkBox::new(Orientation::Horizontal, 6);
    let insp_title = Label::new(Some("Quick Preview"));
    insp_title.add_css_class("sidebar-heading");
    insp_title.set_hexpand(true);
    insp_title.set_halign(gtk4::Align::Start);
    let insp_close = Button::from_icon_name("window-close-symbolic");
    insp_close.add_css_class("flat");
    insp_top.append(&insp_title);
    insp_top.append(&insp_close);

    let insp_pic = Picture::new();
    insp_pic.set_can_shrink(true);
    insp_pic.set_size_request(-1, 160);
    insp_pic.set_visible(false);

    let insp_text = Label::new(None);
    insp_text.add_css_class("preview-mono");
    insp_text.set_wrap(true);
    insp_text.set_halign(gtk4::Align::Start);
    insp_text.set_selectable(true);
    insp_text.set_visible(false);

    let insp_meta = Label::new(None);
    insp_meta.add_css_class("disk-label");
    insp_meta.set_wrap(true);
    insp_meta.set_halign(gtk4::Align::Start);

    inspector.append(&insp_top);
    inspector.append(&insp_pic);
    inspector.append(&insp_text);
    inspector.append(&insp_meta);

    {
        let insp = inspector.clone();
        insp_close.connect_clicked(move |_| insp.set_visible(false));
    }

    let status_lbl = Label::new(Some("0 items"));
    status_lbl.set_halign(gtk4::Align::Start);
    status_lbl.add_css_class("status-bar");

    let tab_bar_box = GtkBox::new(Orientation::Horizontal, 6);
    tab_bar_box.add_css_class("tab-bar");
    tab_bar_box.set_visible(false);

    let center_box = GtkBox::new(Orientation::Vertical, 0);
    center_box.set_hexpand(true);
    center_box.append(&tab_bar_box);
    center_box.append(&search_bar_box);
    center_box.append(&panes_box);
    center_box.append(&status_lbl);

    root.append(&sidebar_box);
    root.append(&center_box);
    root.append(&inspector);
    window.set_child(Some(&root));

    let refresh_slot: Rc<RefCell<Option<Rc<dyn Fn()>>>> = Rc::new(RefCell::new(None));
    let bookmarks_slot: Rc<RefCell<Option<Rc<dyn Fn()>>>> = Rc::new(RefCell::new(None));
    let open_slot: Rc<RefCell<Option<Rc<dyn Fn(&Path)>>>> = Rc::new(RefCell::new(None));
    let preview_slot: Rc<RefCell<Option<Rc<dyn Fn(&Path)>>>> = Rc::new(RefCell::new(None));

    let refresh_fn: Rc<dyn Fn()> = Rc::new({
        let s = refresh_slot.clone();
        move || {
            if let Some(f) = s.borrow().as_ref() {
                f();
            }
        }
    });
    let refresh_bm_fn: Rc<dyn Fn()> = Rc::new({
        let s = bookmarks_slot.clone();
        move || {
            if let Some(f) = s.borrow().as_ref() {
                f();
            }
        }
    });
    let open_fn: Rc<dyn Fn(&Path)> = Rc::new({
        let s = open_slot.clone();
        move |p: &Path| {
            if let Some(f) = s.borrow().as_ref() {
                f(p);
            }
        }
    });
    let preview_fn: Rc<dyn Fn(&Path)> = Rc::new({
        let s = preview_slot.clone();
        move |p: &Path| {
            if let Some(f) = s.borrow().as_ref() {
                f(p);
            }
        }
    });

    {
        let insp = inspector.clone();
        let ipic = insp_pic.clone();
        let itxt = insp_text.clone();
        let imeta = insp_meta.clone();
        *preview_slot.borrow_mut() = Some(Rc::new(move |p: &Path| {
            insp.set_visible(true);
            ipic.set_visible(false);
            itxt.set_visible(false);
            let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("/");
            let meta = std::fs::metadata(p).ok();
            let size = meta.as_ref().map(|m| m.len()).unwrap_or(0);
            let kind = if p.is_dir() { "Folder" } else { "File" };
            imeta.set_text(&format!(
                "Name: {name}\nType: {kind}\nSize: {}\nPath: {}",
                format_bytes(size),
                p.display()
            ));
            let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
            if matches!(ext.as_str(), "png" | "jpg" | "jpeg" | "webp" | "svg" | "gif") {
                ipic.set_file(Some(&gio::File::for_path(p)));
                ipic.set_visible(true);
            } else if !p.is_dir() && size < 256_000 {
                if let Ok(content) = std::fs::read_to_string(p) {
                    let snippet: String = content.lines().take(24).collect::<Vec<_>>().join("\n");
                    itxt.set_text(&snippet);
                    itxt.set_visible(true);
                }
            }
        }));
    }

    {
        let (f0, f1) = (flow0.clone(), flow1.clone());
        let (s0, s1) = (scroll0.clone(), scroll1.clone());
        let (cb, pe, sl, stc, tbar) = (crumbs_box.clone(), path_entry.clone(), status_lbl.clone(), state.clone(), tab_bar_box.clone());
        let rf = refresh_fn.clone();
        let rb = refresh_bm_fn.clone();
        let op = open_fn.clone();
        let pv = preview_fn.clone();
        *refresh_slot.borrow_mut() = Some(Rc::new(move || {
            let (split, active, cur, mode, tab_info, active_tab) = {
                let mut st = stc.borrow_mut();
                let idx = st.active_tab;
                st.tabs[idx] = st.panes[0].clone();
                let p = &st.panes[st.active_pane];
                let info: Vec<String> = st
                    .tabs
                    .iter()
                    .map(|t| match t.mode {
                        ViewMode::Recent => "Recent".to_string(),
                        ViewMode::Trash => "Trash".to_string(),
                        ViewMode::Normal => t
                            .current
                            .file_name()
                            .map(|s| s.to_string_lossy().to_string())
                            .unwrap_or_else(|| "/".to_string()),
                    })
                    .collect();
                (st.split_view, st.active_pane, p.current.clone(), p.mode, info, st.active_tab)
            };

            // Rebuild tab bar when > 1 tab
            tbar.set_visible(tab_info.len() > 1);
            while let Some(c) = tbar.first_child() {
                tbar.remove(&c);
            }
            if tab_info.len() > 1 {
                for (i, title) in tab_info.iter().enumerate() {
                    let tab_row = GtkBox::new(Orientation::Horizontal, 4);
                    tab_row.add_css_class("tab-btn");
                    if i == active_tab {
                        tab_row.add_css_class("tab-btn-active");
                    }
                    let sel_btn = Button::with_label(title);
                    sel_btn.add_css_class("flat");
                    let stc_s = stc.clone();
                    let rf_s = rf.clone();
                    sel_btn.connect_clicked(move |_| {
                        {
                            let mut st = stc_s.borrow_mut();
                            if i < st.tabs.len() {
                                let cur_idx = st.active_tab;
                                st.tabs[cur_idx] = st.panes[0].clone();
                                st.active_tab = i;
                                st.panes[0] = st.tabs[i].clone();
                                st.active_pane = 0;
                            }
                        }
                        rf_s();
                    });
                    let cls_btn = Button::from_icon_name("window-close-symbolic");
                    cls_btn.add_css_class("flat");
                    let stc_c = stc.clone();
                    let rf_c = rf.clone();
                    cls_btn.connect_clicked(move |_| {
                        {
                            let mut st = stc_c.borrow_mut();
                            if st.tabs.len() > 1 && i < st.tabs.len() {
                                st.tabs.remove(i);
                                if st.active_tab >= st.tabs.len() {
                                    st.active_tab = st.tabs.len() - 1;
                                } else if i < st.active_tab {
                                    st.active_tab -= 1;
                                }
                                let idx = st.active_tab;
                                st.panes[0] = st.tabs[idx].clone();
                                st.active_pane = 0;
                            }
                        }
                        rf_c();
                    });
                    tab_row.append(&sel_btn);
                    tab_row.append(&cls_btn);
                    tbar.append(&tab_row);
                }
            }
            s1.set_visible(split);
            if split {
                if active == 0 {
                    s0.add_css_class("pane-active");
                    s1.remove_css_class("pane-active");
                } else {
                    s1.add_css_class("pane-active");
                    s0.remove_css_class("pane-active");
                }
            } else {
                s0.remove_css_class("pane-active");
            }

            // Rebuild interactive breadcrumbs for active pane
            while let Some(c) = cb.first_child() {
                cb.remove(&c);
            }
            match mode {
                ViewMode::Recent => {
                    pe.set_text("Recent Files");
                    let b = Button::with_label("Recent Files");
                    b.add_css_class("flat");
                    b.add_css_class("crumb-btn");
                    cb.append(&b);
                }
                ViewMode::Trash => {
                    pe.set_text("Trash");
                    let b = Button::with_label("Trash");
                    b.add_css_class("flat");
                    b.add_css_class("crumb-btn");
                    cb.append(&b);
                }
                ViewMode::Normal => {
                    pe.set_text(&cur.to_string_lossy());
                    let mut acc = PathBuf::new();
                    for comp in cur.components() {
                        acc.push(comp.as_os_str());
                        let label = match comp {
                            std::path::Component::RootDir => "/".to_string(),
                            _ => comp.as_os_str().to_string_lossy().to_string(),
                        };
                        let btn = Button::with_label(&label);
                        btn.add_css_class("flat");
                        btn.add_css_class("crumb-btn");
                        let target = acc.clone();
                        let op_c = op.clone();
                        btn.connect_clicked(move |_| op_c(&target));
                        cb.append(&btn);
                    }
                }
            }

            let c0 = populate_pane(0, &f0, &stc, &rf, &rb, &op, &pv);
            let c1 = if split {
                populate_pane(1, &f1, &stc, &rf, &rb, &op, &pv)
            } else {
                0
            };
            if split {
                sl.set_text(&format!("Left: {c0} items  •  Right: {c1} items"));
            } else {
                sl.set_text(&format!("{c0} items"));
            }
        }));
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        *open_slot.borrow_mut() = Some(Rc::new(move |path: &Path| {
            if path.is_dir() {
                {
                    let mut st = stc.borrow_mut();
                    let ap = st.active_pane;
                    let pane = &mut st.panes[ap];
                    pane.mode = ViewMode::Normal;
                    if pane.current != path {
                        let prev = pane.current.clone();
                        pane.history.push(prev);
                        pane.forward.clear();
                        pane.current = path.to_path_buf();
                    }
                }
                rf();
            } else {
                let ext = path.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
                if matches!(ext.as_str(), "txt" | "md" | "rs" | "py" | "lua" | "json" | "toml" | "css" | "conf" | "sh") {
                    let _ = Command::new("kanso-editor").arg(path).spawn();
                } else {
                    let uri = format!("file://{}", path.to_string_lossy());
                    let _ = gio::AppInfo::launch_default_for_uri(&uri, gio::AppLaunchContext::NONE);
                }
            }
        }));
    }

    {
        let bm_list = bookmarks_list.clone();
        let stc = state.clone();
        let op = open_fn.clone();
        let rb = refresh_bm_fn.clone();
        *bookmarks_slot.borrow_mut() = Some(Rc::new(move || {
            while let Some(c) = bm_list.first_child() {
                bm_list.remove(&c);
            }
            let bms = stc.borrow().bookmarks.clone();
            for bm in bms {
                let row_box = GtkBox::new(Orientation::Horizontal, 8);
                let img = Image::from_icon_name("folder-symbolic");
                img.set_pixel_size(15);
                let name = bm.file_name().and_then(|s| s.to_str()).unwrap_or("/");
                let lbl = Label::new(Some(name));
                lbl.set_hexpand(true);
                lbl.set_halign(gtk4::Align::Start);
                lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);

                let rm_btn = Button::from_icon_name("window-close-symbolic");
                rm_btn.add_css_class("flat");
                let st_rm = stc.clone();
                let p_rm = bm.clone();
                let rb_rm = rb.clone();
                rm_btn.connect_clicked(move |_| {
                    let mut s = st_rm.borrow_mut();
                    s.bookmarks.retain(|x| x != &p_rm);
                    save_bookmarks(&s.bookmarks);
                    drop(s);
                    rb_rm();
                });

                row_box.append(&img);
                row_box.append(&lbl);
                row_box.append(&rm_btn);
                let row = ListBoxRow::new();
                row.add_css_class("places-row");
                row.set_widget_name(&bm.to_string_lossy());
                row.set_child(Some(&row_box));
                bm_list.append(&row);
            }
        }));
        let op_bm = open_fn.clone();
        bookmarks_list.connect_row_activated(move |_, row| {
            let p = PathBuf::from(row.widget_name().as_str());
            if p.exists() {
                op_bm(&p);
            }
        });
    }

    refresh_bm_fn();
    refresh_fn();

    // Hamburger MenuButton Popover
    let menu_pop = Popover::new();
    let menu_box = GtkBox::new(Orientation::Vertical, 4);
    menu_box.set_margin_top(8);
    menu_box.set_margin_bottom(8);
    menu_box.set_margin_start(8);
    menu_box.set_margin_end(8);

    let hidden_chk = CheckButton::with_label("Show Hidden Files (Ctrl+H)");
    let list_chk = CheckButton::with_label("List View");
    menu_box.append(&hidden_chk);
    menu_box.append(&list_chk);
    menu_box.append(&Separator::new(Orientation::Horizontal));

    let add_menu_btn = |label: &str| -> Button {
        let b = Button::with_label(label);
        b.add_css_class("flat");
        b.add_css_class("menu-item-btn");
        if let Some(l) = b.child().and_then(|w| w.downcast::<Label>().ok()) {
            l.set_halign(gtk4::Align::Start);
        }
        menu_box.append(&b);
        b
    };

    let m_sort_name = add_menu_btn("Sort by Name");
    let m_sort_size = add_menu_btn("Sort by Size");
    let m_sort_date = add_menu_btn("Sort by Modified");
    menu_box.append(&Separator::new(Orientation::Horizontal));
    let m_new_folder = add_menu_btn("New Folder...");
    let m_new_file = add_menu_btn("New File...");
    let m_bookmark = add_menu_btn("Bookmark Current Folder");
    let m_terminal = add_menu_btn("Open in Ghostty");
    menu_pop.set_child(Some(&menu_box));
    menu_btn.set_popover(Some(&menu_pop));

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        hidden_chk.connect_toggled(move |c| {
            stc.borrow_mut().show_hidden = c.is_active();
            rf();
        });
    }
    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        list_chk.connect_toggled(move |c| {
            stc.borrow_mut().list_view = c.is_active();
            rf();
        });
    }
    for (btn, sb) in [
        (&m_sort_name, SortBy::Name),
        (&m_sort_size, SortBy::Size),
        (&m_sort_date, SortBy::Modified),
    ] {
        let mp = menu_pop.clone();
        let stc = state.clone();
        let rf = refresh_fn.clone();
        btn.connect_clicked(move |_| {
            mp.popdown();
            stc.borrow_mut().sort_by = sb;
            rf();
        });
    }
    {
        let mp = menu_pop.clone();
        let stc = state.clone();
        let rf = refresh_fn.clone();
        let aw: gtk4::Widget = menu_btn.clone().upcast();
        m_new_folder.connect_clicked(move |_| {
            mp.popdown();
            make_create_popover(&aw, true, stc.clone(), rf.clone());
        });
    }
    {
        let mp = menu_pop.clone();
        let stc = state.clone();
        let rf = refresh_fn.clone();
        let aw: gtk4::Widget = menu_btn.clone().upcast();
        m_new_file.connect_clicked(move |_| {
            mp.popdown();
            make_create_popover(&aw, false, stc.clone(), rf.clone());
        });
    }
    {
        let mp = menu_pop.clone();
        let stc = state.clone();
        let rb = refresh_bm_fn.clone();
        m_bookmark.connect_clicked(move |_| {
            mp.popdown();
            let mut s = stc.borrow_mut();
            let ap = s.active_pane;
            let cur = s.panes[ap].current.clone();
            if s.panes[ap].mode == ViewMode::Normal && !s.bookmarks.contains(&cur) {
                s.bookmarks.push(cur);
                save_bookmarks(&s.bookmarks);
            }
            drop(s);
            rb();
        });
    }
    {
        let mp = menu_pop.clone();
        let stc = state.clone();
        m_terminal.connect_clicked(move |_| {
            mp.popdown();
            let dir = {
                let s = stc.borrow();
                s.panes[s.active_pane].current.clone()
            };
            let _ = Command::new("ghostty")
                .arg(format!("--working-directory={}", dir.display()))
                .spawn();
        });
    }

    // Helper to wire each pane's click / right-click / activate
    let wire_pane = |pane_idx: usize, flow: &FlowBox, scroll: &ScrolledWindow| {
        let stc = state.clone();
        let op = open_fn.clone();
        let rf = refresh_fn.clone();
        flow.connect_child_activated(move |_, child| {
            stc.borrow_mut().active_pane = pane_idx;
            if let Some(inner) = child.child() {
                op(&PathBuf::from(inner.widget_name().as_str()));
            }
        });

        let lclick = GestureClick::new();
        lclick.set_button(1);
        let stc_l = state.clone();
        let rf_l = rf.clone();
        lclick.connect_pressed(move |_, _, _, _| {
            if stc_l.borrow().active_pane != pane_idx {
                stc_l.borrow_mut().active_pane = pane_idx;
                rf_l();
            }
        });
        scroll.add_controller(lclick);

        let rclick = GestureClick::new();
        rclick.set_button(3);
        let sw: gtk4::Widget = scroll.clone().upcast();
        let stc_r = state.clone();
        let rf_r = refresh_fn.clone();
        let hc_r = hidden_chk.clone();
        rclick.connect_pressed(move |_, _, x, y| {
            stc_r.borrow_mut().active_pane = pane_idx;
            let pop = Popover::new();
            pop.set_parent(&sw);
            pop.set_pointing_to(Some(&gdk::Rectangle::new(x as i32, y as i32, 1, 1)));
            pop.set_has_arrow(false);

            let bv = GtkBox::new(Orientation::Vertical, 2);
            bv.set_margin_top(6);
            bv.set_margin_bottom(6);
            bv.set_margin_start(6);
            bv.set_margin_end(6);

            let add_btn = |label: &str, enabled: bool, cb: Box<dyn Fn()>| {
                let b = Button::with_label(label);
                b.add_css_class("flat");
                b.add_css_class("menu-item-btn");
                b.set_sensitive(enabled);
                if let Some(l) = b.child().and_then(|w| w.downcast::<Label>().ok()) {
                    l.set_halign(gtk4::Align::Start);
                }
                let pc = pop.clone();
                b.connect_clicked(move |_| {
                    pc.popdown();
                    cb();
                });
                bv.append(&b);
            };

            let aw = sw.clone();
            let s1 = stc_r.clone();
            let r1 = rf_r.clone();
            add_btn("New Folder...", true, Box::new(move || make_create_popover(&aw, true, s1.clone(), r1.clone())));

            let aw2 = sw.clone();
            let s2 = stc_r.clone();
            let r2 = rf_r.clone();
            add_btn("New File...", true, Box::new(move || make_create_popover(&aw2, false, s2.clone(), r2.clone())));

            let has_clip = stc_r.borrow().clipboard.is_some();
            let s3 = stc_r.clone();
            let r3 = rf_r.clone();
            add_btn(
                "Paste",
                has_clip,
                Box::new(move || {
                    let (clip, cur) = {
                        let s = s3.borrow();
                        (s.clipboard.clone(), s.panes[s.active_pane].current.clone())
                    };
                    if let Some((src, is_cut)) = clip {
                        if let Some(fname) = src.file_name() {
                            let dst = cur.join(fname);
                            let ok = if is_cut {
                                std::fs::rename(&src, &dst).is_ok()
                            } else {
                                copy_recursively(&src, &dst).is_ok()
                            };
                            if ok {
                                if is_cut {
                                    s3.borrow_mut().clipboard = None;
                                }
                                r3();
                            }
                        }
                    }
                }),
            );

            bv.append(&Separator::new(Orientation::Horizontal));

            let s4 = stc_r.clone();
            add_btn(
                "Open in Ghostty",
                true,
                Box::new(move || {
                    let dir = {
                        let s = s4.borrow();
                        s.panes[s.active_pane].current.clone()
                    };
                    let _ = Command::new("ghostty")
                        .arg(format!("--working-directory={}", dir.display()))
                        .spawn();
                }),
            );

            let hc2 = hc_r.clone();
            add_btn("Toggle Hidden Files", true, Box::new(move || hc2.set_active(!hc2.is_active())));

            pop.set_child(Some(&bv));
            pop.popup();
        });
        scroll.add_controller(rclick);
    };

    wire_pane(0, &flow0, &scroll0);
    wire_pane(1, &flow1, &scroll1);

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        let op = open_fn.clone();
        places.connect_row_activated(move |_, row| {
            if let Some(p) = place_paths.get(row.index() as usize) {
                if p == Path::new("__RECENT__") {
                    let mut st = stc.borrow_mut();
                    let ap = st.active_pane;
                    st.panes[ap].mode = ViewMode::Recent;
                    drop(st);
                    rf();
                } else if p == Path::new("__TRASH__") {
                    let mut st = stc.borrow_mut();
                    let ap = st.active_pane;
                    st.panes[ap].mode = ViewMode::Trash;
                    drop(st);
                    rf();
                } else {
                    op(p);
                }
            }
        });
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        back_btn.connect_clicked(move |_| {
            let popped = {
                let mut st = stc.borrow_mut();
                let ap = st.active_pane;
                let p = &mut st.panes[ap];
                p.mode = ViewMode::Normal;
                if let Some(prev) = p.history.pop() {
                    let cur = p.current.clone();
                    p.forward.push(cur);
                    p.current = prev;
                    true
                } else {
                    false
                }
            };
            if popped {
                rf();
            }
        });
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        fwd_btn.connect_clicked(move |_| {
            let moved = {
                let mut st = stc.borrow_mut();
                let ap = st.active_pane;
                let p = &mut st.panes[ap];
                p.mode = ViewMode::Normal;
                if let Some(nxt) = p.forward.pop() {
                    let cur = p.current.clone();
                    p.history.push(cur);
                    p.current = nxt;
                    true
                } else {
                    false
                }
            };
            if moved {
                rf();
            }
        });
    }

    {
        let cb = crumbs_box.clone();
        let pe = path_entry.clone();
        edit_path_btn.connect_clicked(move |_| {
            let editing = gtk4::prelude::WidgetExt::is_visible(&pe);
            pe.set_visible(!editing);
            cb.set_visible(editing);
            if !editing {
                pe.grab_focus();
            }
        });
    }

    {
        let cb = crumbs_box.clone();
        let pe = path_entry.clone();
        let op = open_fn.clone();
        path_entry.connect_activate(move |entry| {
            let p = PathBuf::from(entry.text().as_str());
            if p.is_dir() {
                op(&p);
            }
            pe.set_visible(false);
            cb.set_visible(true);
        });
    }

    {
        let sb = search_bar_box.clone();
        let s = search.clone();
        let stc = state.clone();
        let rf = refresh_fn.clone();
        search_toggle.connect_toggled(move |t| {
            let on = t.is_active();
            sb.set_visible(on);
            if on {
                s.grab_focus();
            } else {
                s.set_text("");
                stc.borrow_mut().filter.clear();
                rf();
            }
        });
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        search.connect_search_changed(move |s| {
            stc.borrow_mut().filter = s.text().to_string();
            rf();
        });
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        new_tab_btn.connect_clicked(move |_| {
            {
                let mut st = stc.borrow_mut();
                let cur_idx = st.active_tab;
                st.tabs[cur_idx] = st.panes[0].clone();
                let new_tab = st.panes[0].clone();
                st.tabs.push(new_tab);
                st.active_tab = st.tabs.len() - 1;
                let idx = st.active_tab;
                st.panes[0] = st.tabs[idx].clone();
                st.active_pane = 0;
            }
            rf();
        });
    }

    {
        let stc = state.clone();
        let rf = refresh_fn.clone();
        split_btn.connect_toggled(move |b| {
            stc.borrow_mut().split_view = b.is_active();
            rf();
        });
    }

    // Keyboard shortcuts: Ctrl+T (New Tab), Ctrl+W (Close Tab), Ctrl+Tab, Ctrl+H, Ctrl+F, Ctrl+L, F3, Space, Delete
    {
        let f0 = flow0.clone();
        let f1 = flow1.clone();
        let stc = state.clone();
        let rf = refresh_fn.clone();
        let nt_btn = new_tab_btn.clone();
        let hc = hidden_chk.clone();
        let st_btn = search_toggle.clone();
        let sp_btn = split_btn.clone();
        let pe = path_entry.clone();
        let cb = crumbs_box.clone();
        let pv = preview_fn.clone();
        let key_ctrl = gtk4::EventControllerKey::new();
        key_ctrl.connect_key_pressed(move |_, key, _, mods| {
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::t {
                nt_btn.emit_clicked();
                return gtk4::glib::Propagation::Stop;
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::w {
                let closed = {
                    let mut st = stc.borrow_mut();
                    if st.tabs.len() > 1 {
                        let i = st.active_tab;
                        st.tabs.remove(i);
                        if st.active_tab >= st.tabs.len() {
                            st.active_tab = st.tabs.len() - 1;
                        }
                        let idx = st.active_tab;
                        st.panes[0] = st.tabs[idx].clone();
                        st.active_pane = 0;
                        true
                    } else {
                        false
                    }
                };
                if closed {
                    rf();
                    return gtk4::glib::Propagation::Stop;
                }
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::Tab {
                let switched = {
                    let mut st = stc.borrow_mut();
                    if st.tabs.len() > 1 {
                        let cur_idx = st.active_tab;
                        st.tabs[cur_idx] = st.panes[0].clone();
                        st.active_tab = (cur_idx + 1) % st.tabs.len();
                        let idx = st.active_tab;
                        st.panes[0] = st.tabs[idx].clone();
                        st.active_pane = 0;
                        true
                    } else {
                        false
                    }
                };
                if switched {
                    rf();
                    return gtk4::glib::Propagation::Stop;
                }
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::h {
                hc.set_active(!hc.is_active());
                return gtk4::glib::Propagation::Stop;
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::f {
                st_btn.set_active(!st_btn.is_active());
                return gtk4::glib::Propagation::Stop;
            }
            if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::l {
                pe.set_visible(true);
                cb.set_visible(false);
                pe.grab_focus();
                return gtk4::glib::Propagation::Stop;
            }
            if key == gdk::Key::F3 {
                sp_btn.set_active(!sp_btn.is_active());
                return gtk4::glib::Propagation::Stop;
            }
            let active_flow = if stc.borrow().active_pane == 0 { &f0 } else { &f1 };
            if key == gdk::Key::space && !pe.has_focus() {
                if let Some(sel) = active_flow.selected_children().into_iter().next() {
                    if let Some(inner) = sel.child() {
                        pv(&PathBuf::from(inner.widget_name().as_str()));
                    }
                }
                return gtk4::glib::Propagation::Stop;
            }
            if key == gdk::Key::Delete {
                if let Some(sel) = active_flow.selected_children().into_iter().next() {
                    if let Some(inner) = sel.child() {
                        let f = gio::File::for_path(inner.widget_name().as_str());
                        if f.trash(gio::Cancellable::NONE).is_ok() {
                            rf();
                        }
                    }
                }
                return gtk4::glib::Propagation::Stop;
            }
            gtk4::glib::Propagation::Proceed
        });
        window.add_controller(key_ctrl);
    }

    window.present();
}

pub fn run(args: &[String]) -> i32 {
    let initial = args.first().map(PathBuf::from);
    let app = Application::builder()
        .application_id(APP_ID)
        .flags(gtk4::gio::ApplicationFlags::NON_UNIQUE)
        .build();
    app.connect_activate(move |app| build_ui(app, initial.clone()));
    app.run_with_args(&["kanso-files"]).into()
}
