//! Native Rust + GTK4 Text Editor for Kanso DE (`kanso editor` / `kanso-editor`).
//!
//! Includes community-requested features:
//! - Inline Find bar (`Ctrl+F`) with Next match
//! - Live `Ln X, Col Y` cursor indicator
//! - Word Wrap toggle & monospace Nord editing

use gtk4::gdk;
use gtk4::gio;
use gtk4::prelude::*;
use gtk4::{
    Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, FileDialog, HeaderBar,
    Label, Orientation, SearchBar, SearchEntry, TextSearchFlags, TextView, ToggleButton,
    WrapMode,
};
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

const APP_ID: &str = "org.kansode.Editor";

const EDITOR_CSS: &str = r#"
window,
window.background {
    background-color: #2e3440;
    color: #eceff4;
}

headerbar {
    background-color: #242933;
    border-bottom: 1px solid rgba(67, 76, 94, 0.65);
    color: #eceff4;
}

.editor-surface {
    background-color: #1e222a;
    border: 1px solid rgba(76, 86, 106, 0.45);
    border-radius: 18px;
    margin: 10px 12px 6px 12px;
}

textview,
textview text {
    background-color: #1e222a;
    color: #eceff4;
    font-family: "JetBrainsMono Nerd Font Mono", "Adwaita Mono", monospace;
    font-size: 13px;
}

searchbar > revealer > box {
    background-color: #292e39;
    border-bottom: 1px solid rgba(67, 76, 94, 0.55);
    padding: 6px 12px;
}

.status-bar {
    background-color: #292e39;
    border: 1px solid rgba(76, 86, 106, 0.4);
    border-radius: 14px;
    margin: 2px 12px 10px 12px;
    padding: 6px 14px;
    font-size: 11.5px;
    color: #d8dee9;
}

.cursor-pill {
    background-color: #3b4252;
    color: #88c0d0;
    border-radius: 999px;
    padding: 2px 10px;
    font-weight: 700;
}
"#;

struct EditorState {
    file: Option<PathBuf>,
    dirty: bool,
}

fn update_status(
    window: &ApplicationWindow,
    path_lbl: &Label,
    cursor_lbl: &Label,
    buffer: &gtk4::TextBuffer,
    state: &EditorState,
) {
    let name = state
        .file
        .as_ref()
        .and_then(|p| p.file_name())
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "Untitled".to_string());
    let mark = if state.dirty { " *" } else { "" };
    window.set_title(Some(&format!("{name}{mark} — Kanso Editor")));
    let path_str = state
        .file
        .as_ref()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_else(|| "Unsaved buffer".to_string());
    path_lbl.set_text(&format!("{path_str}{mark}"));

    let iter = buffer.iter_at_offset(buffer.cursor_position());
    cursor_lbl.set_text(&format!("Ln {}, Col {}", iter.line() + 1, iter.line_offset() + 1));
}

fn build_ui(app: &Application, initial_file: Option<PathBuf>) {
    crate::ui::apply_nord_css();
    let provider = CssProvider::new();
    provider.load_from_data(EDITOR_CSS);
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_USER + 12,
        );
    }

    let state = Rc::new(RefCell::new(EditorState {
        file: initial_file.clone(),
        dirty: false,
    }));

    let window = ApplicationWindow::builder()
        .application(app)
        .title("Kanso Editor")
        .default_width(880)
        .default_height(600)
        .build();

    let header = HeaderBar::new();
    crate::attach_minimize_button(&header);
    let new_btn = Button::from_icon_name("document-new-symbolic");
    new_btn.set_tooltip_text(Some("New File"));
    let open_btn = Button::from_icon_name("document-open-symbolic");
    open_btn.set_tooltip_text(Some("Open File (Ctrl+O)"));
    let find_btn = ToggleButton::new();
    find_btn.set_icon_name("edit-find-symbolic");
    find_btn.set_tooltip_text(Some("Find (Ctrl+F)"));
    let wrap_btn = ToggleButton::new();
    wrap_btn.set_icon_name("format-justify-left-symbolic");
    wrap_btn.set_tooltip_text(Some("Toggle Word Wrap"));
    let save_btn = Button::with_label("Save");
    save_btn.add_css_class("suggested-action");
    save_btn.set_tooltip_text(Some("Save File (Ctrl+S)"));

    header.pack_start(&new_btn);
    header.pack_start(&open_btn);
    header.pack_end(&save_btn);
    header.pack_end(&wrap_btn);
    header.pack_end(&find_btn);
    window.set_titlebar(Some(&header));

    // Inline Find Bar (Ctrl+F)
    let search_bar = SearchBar::new();
    let search_box = GtkBox::new(Orientation::Horizontal, 6);
    let search_entry = SearchEntry::new();
    search_entry.set_placeholder_text(Some("Find in file..."));
    let next_btn = Button::from_icon_name("go-down-symbolic");
    search_box.append(&search_entry);
    search_box.append(&next_btn);
    search_bar.set_child(Some(&search_box));
    search_bar.connect_entry(&search_entry);
    find_btn
        .bind_property("active", &search_bar, "search-mode-enabled")
        .bidirectional()
        .build();

    let view = TextView::new();
    view.set_monospace(true);
    view.set_top_margin(12);
    view.set_bottom_margin(12);
    view.set_left_margin(16);
    view.set_right_margin(16);

    let scroll = gtk4::ScrolledWindow::new();
    scroll.set_hexpand(true);
    scroll.set_vexpand(true);
    scroll.set_child(Some(&view));

    let editor_card = GtkBox::new(Orientation::Vertical, 0);
    editor_card.add_css_class("editor-surface");
    editor_card.set_overflow(gtk4::Overflow::Hidden);
    editor_card.set_hexpand(true);
    editor_card.set_vexpand(true);
    editor_card.append(&scroll);

    let status_row = GtkBox::new(Orientation::Horizontal, 12);
    status_row.add_css_class("status-bar");
    let path_lbl = Label::new(Some("Unsaved buffer"));
    path_lbl.set_hexpand(true);
    path_lbl.set_halign(gtk4::Align::Start);
    let cursor_lbl = Label::new(Some("Ln 1, Col 1"));
    cursor_lbl.add_css_class("cursor-pill");
    status_row.append(&path_lbl);
    status_row.append(&cursor_lbl);

    let root = GtkBox::new(Orientation::Vertical, 0);
    root.append(&search_bar);
    root.append(&editor_card);
    root.append(&status_row);
    window.set_child(Some(&root));

    let buffer = view.buffer();
    if let Some(path) = initial_file {
        if let Ok(contents) = std::fs::read_to_string(&path) {
            buffer.set_text(&contents);
        }
    }
    update_status(&window, &path_lbl, &cursor_lbl, &buffer, &state.borrow());

    let (win_c, pl_c, cl_c, st_c) = (
        window.clone(),
        path_lbl.clone(),
        cursor_lbl.clone(),
        state.clone(),
    );
    buffer.connect_changed(move |b| {
        st_c.borrow_mut().dirty = true;
        update_status(&win_c, &pl_c, &cl_c, b, &st_c.borrow());
    });

    let (win_c, pl_c, cl_c, st_c) = (
        window.clone(),
        path_lbl.clone(),
        cursor_lbl.clone(),
        state.clone(),
    );
    buffer.connect_cursor_position_notify(move |b| {
        update_status(&win_c, &pl_c, &cl_c, b, &st_c.borrow());
    });

    let view_w = view.clone();
    wrap_btn.connect_toggled(move |b| {
        view_w.set_wrap_mode(if b.is_active() {
            WrapMode::WordChar
        } else {
            WrapMode::None
        });
    });

    let find_next = {
        let buf_f = buffer.clone();
        let view_f = view.clone();
        let entry_f = search_entry.clone();
        move || {
            let query = entry_f.text().to_string();
            if query.is_empty() {
                return;
            }
            let start = buf_f.iter_at_offset(buf_f.cursor_position());
            if let Some((m_start, mut m_end)) =
                start.forward_search(&query, TextSearchFlags::CASE_INSENSITIVE, None)
            {
                buf_f.select_range(&m_end, &m_start);
                view_f.scroll_to_iter(&mut m_end, 0.2, false, 0.0, 0.0);
            } else if let Some((m_start, mut m_end)) = buf_f
                .start_iter()
                .forward_search(&query, TextSearchFlags::CASE_INSENSITIVE, None)
            {
                buf_f.select_range(&m_end, &m_start);
                view_f.scroll_to_iter(&mut m_end, 0.2, false, 0.0, 0.0);
            }
        }
    };
    let fn1 = find_next.clone();
    search_entry.connect_activate(move |_| fn1());
    let fn2 = find_next;
    next_btn.connect_clicked(move |_| fn2());

    // New buffer
    let (buf_c, win_c, pl_c, cl_c, st_c) = (
        buffer.clone(),
        window.clone(),
        path_lbl.clone(),
        cursor_lbl.clone(),
        state.clone(),
    );
    new_btn.connect_clicked(move |_| {
        buf_c.set_text("");
        let mut st = st_c.borrow_mut();
        st.file = None;
        st.dirty = false;
        update_status(&win_c, &pl_c, &cl_c, &buf_c, &st);
    });

    // Open file dialog
    let (buf_c, win_c, pl_c, cl_c, st_c) = (
        buffer.clone(),
        window.clone(),
        path_lbl.clone(),
        cursor_lbl.clone(),
        state.clone(),
    );
    open_btn.connect_clicked(move |_| {
        let dialog = FileDialog::builder().title("Open File").build();
        let (buf_i, win_i, pl_i, cl_i, st_i) = (
            buf_c.clone(),
            win_c.clone(),
            pl_c.clone(),
            cl_c.clone(),
            st_c.clone(),
        );
        dialog.open(Some(&win_c), gio::Cancellable::NONE, move |res| {
            if let Ok(file) = res {
                if let Some(path) = file.path() {
                    if let Ok(text) = std::fs::read_to_string(&path) {
                        buf_i.set_text(&text);
                        let mut st = st_i.borrow_mut();
                        st.file = Some(path);
                        st.dirty = false;
                        update_status(&win_i, &pl_i, &cl_i, &buf_i, &st);
                    }
                }
            }
        });
    });

    // Save action
    let do_save = {
        let (buf_c, win_c, pl_c, cl_c, st_c) = (
            buffer.clone(),
            window.clone(),
            path_lbl.clone(),
            cursor_lbl.clone(),
            state.clone(),
        );
        move || {
            let existing = st_c.borrow().file.clone();
            let text = buf_c
                .text(&buf_c.start_iter(), &buf_c.end_iter(), true)
                .to_string();
            if let Some(path) = existing {
                if std::fs::write(&path, text).is_ok() {
                    let mut st = st_c.borrow_mut();
                    st.dirty = false;
                    update_status(&win_c, &pl_c, &cl_c, &buf_c, &st);
                }
            } else {
                let dialog = FileDialog::builder().title("Save File").build();
                let (buf_i, win_i, pl_i, cl_i, st_i) = (
                    buf_c.clone(),
                    win_c.clone(),
                    pl_c.clone(),
                    cl_c.clone(),
                    st_c.clone(),
                );
                dialog.save(Some(&win_c), gio::Cancellable::NONE, move |res| {
                    if let Ok(file) = res {
                        if let Some(path) = file.path() {
                            if std::fs::write(&path, &text).is_ok() {
                                let mut st = st_i.borrow_mut();
                                st.file = Some(path);
                                st.dirty = false;
                                update_status(&win_i, &pl_i, &cl_i, &buf_i, &st);
                            }
                        }
                    }
                });
            }
        }
    };

    let save_fn = do_save.clone();
    save_btn.connect_clicked(move |_| save_fn());

    let fb_c = find_btn.clone();
    let key_ctrl = gtk4::EventControllerKey::new();
    key_ctrl.connect_key_pressed(move |_, key, _, mods| {
        if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::s {
            do_save();
            return gtk4::glib::Propagation::Stop;
        }
        if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::f {
            fb_c.set_active(true);
            return gtk4::glib::Propagation::Stop;
        }
        gtk4::glib::Propagation::Proceed
    });
    window.add_controller(key_ctrl);

    window.present();
}

pub fn run(args: &[String]) -> i32 {
    let initial = args.first().map(PathBuf::from);
    let app = Application::builder()
        .application_id(APP_ID)
        .flags(gtk4::gio::ApplicationFlags::NON_UNIQUE)
        .build();
    app.connect_activate(move |app| build_ui(app, initial.clone()));
    app.run_with_args(&["kanso-editor"]).into()
}
