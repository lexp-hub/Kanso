//! Native Rust + GTK4 + VTE4 Terminal Emulator for Kanso DE (`kanso term` / `kanso-term`).
//!
//! Styled in Nord Polar Night + Frost with a clean HeaderBar,
//! tabbed terminal support, and a full 16-color Nord ANSI palette.
//! - Copy (`Ctrl+Shift+C`), Paste (`Ctrl+Shift+V`), Font Zoom (`Ctrl+Plus/Minus/0`)
//! - Tabbed shells (`Ctrl+Shift+T`), close-tab button, and auto-close on shell exit

use gtk4::gdk;
use gtk4::glib;
use gtk4::glib::translate::FromGlibPtrNone;
use gtk4::prelude::*;
use gtk4::{
    Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, HeaderBar, Label,
    Notebook, Orientation, Widget,
};
use std::ffi::{c_char, c_int, c_uint, c_void, CString};
use std::ptr;

const APP_ID: &str = "org.kansode.Terminal";

const TERM_CSS: &str = r#"
window,
window.background {
    background-color: #2e3440;
    color: #eceff4;
}

headerbar {
    background-color: #292e39;
    border-bottom: 1px solid rgba(136, 192, 208, 0.16);
    color: #eceff4;
}

notebook > header {
    background-color: #242933;
    border-bottom: 1px solid rgba(136, 192, 208, 0.14);
}

notebook > header tab {
    padding: 4px 10px;
    color: #d8dee9;
}

notebook > header tab:checked {
    color: #88c0d0;
    border-bottom: 2px solid #88c0d0;
}
"#;

#[repr(C)]
#[derive(Clone, Copy)]
struct GdkRGBA {
    red: f32,
    green: f32,
    blue: f32,
    alpha: f32,
}

const fn rgba(hex: u32) -> GdkRGBA {
    GdkRGBA {
        red: ((hex >> 16) & 0xff) as f32 / 255.0,
        green: ((hex >> 8) & 0xff) as f32 / 255.0,
        blue: (hex & 0xff) as f32 / 255.0,
        alpha: 1.0,
    }
}

const NORD_PALETTE: [GdkRGBA; 16] = [
    rgba(0x3b4252),
    rgba(0xbf616a),
    rgba(0xa3be8c),
    rgba(0xebcb8b),
    rgba(0x81a1c1),
    rgba(0xb48ead),
    rgba(0x88c0d0),
    rgba(0xe5e9f0),
    rgba(0x4c566a),
    rgba(0xbf616a),
    rgba(0xa3be8c),
    rgba(0xebcb8b),
    rgba(0x81a1c1),
    rgba(0xb48ead),
    rgba(0x8fbcbb),
    rgba(0xeceff4),
];

extern "C" {
    fn vte_terminal_new() -> *mut gtk4::ffi::GtkWidget;
    fn vte_terminal_set_colors(
        terminal: *mut c_void,
        foreground: *const GdkRGBA,
        background: *const GdkRGBA,
        palette: *const GdkRGBA,
        palette_size: usize,
    );
    fn vte_terminal_set_font(terminal: *mut c_void, font_desc: *const c_void);
    fn vte_terminal_set_font_scale(terminal: *mut c_void, scale: f64);
    fn vte_terminal_get_font_scale(terminal: *mut c_void) -> f64;
    fn vte_terminal_set_scrollback_lines(terminal: *mut c_void, lines: isize);
    fn vte_terminal_copy_clipboard_format(terminal: *mut c_void, format: c_int);
    fn vte_terminal_paste_clipboard(terminal: *mut c_void);
    fn vte_terminal_spawn_async(
        terminal: *mut c_void,
        pty_flags: c_int,
        working_directory: *const c_char,
        argv: *const *const c_char,
        envv: *const *const c_char,
        spawn_flags: c_uint,
        child_setup: *const c_void,
        child_setup_data: *mut c_void,
        child_setup_data_destroy: *const c_void,
        timeout: c_int,
        cancellable: *mut c_void,
        callback: *const c_void,
        user_data: *mut c_void,
    );
}

fn current_vte_ptr(notebook: &Notebook) -> Option<*mut c_void> {
    let idx = notebook.current_page()?;
    let page = notebook.nth_page(Some(idx))?;
    Some(page.as_ptr().cast())
}

fn spawn_terminal_tab(notebook: &Notebook, window: &ApplicationWindow) {
    let vte_ptr = unsafe { vte_terminal_new() };
    let fg = rgba(0xeceff4);
    let bg = rgba(0x2e3440);
    unsafe {
        vte_terminal_set_colors(
            vte_ptr.cast(),
            &fg,
            &bg,
            NORD_PALETTE.as_ptr(),
            NORD_PALETTE.len(),
        );
        vte_terminal_set_scrollback_lines(vte_ptr.cast(), 10_000);
        let font = gtk4::pango::FontDescription::from_string("JetBrainsMono Nerd Font Mono 12");
        vte_terminal_set_font(vte_ptr.cast(), font.as_ptr().cast());

        let shell = std::env::var("SHELL").unwrap_or_else(|_| "/bin/bash".to_string());
        let c_shell = CString::new(shell).unwrap_or_else(|_| CString::new("/bin/bash").unwrap());
        let argv = [c_shell.as_ptr(), ptr::null()];
        let cwd = std::env::current_dir()
            .ok()
            .or_else(|| std::env::var_os("HOME").map(std::path::PathBuf::from))
            .and_then(|p| CString::new(p.to_string_lossy().as_bytes()).ok());
        let wd = cwd.as_ref().map(|c| c.as_ptr()).unwrap_or(ptr::null());

        vte_terminal_spawn_async(
            vte_ptr.cast(),
            0,
            wd,
            argv.as_ptr(),
            ptr::null(),
            0,
            ptr::null(),
            ptr::null_mut(),
            ptr::null(),
            -1,
            ptr::null_mut(),
            ptr::null(),
            ptr::null_mut(),
        );
    }

    let widget = unsafe { Widget::from_glib_none(vte_ptr) };

    let tab_box = GtkBox::new(Orientation::Horizontal, 6);
    let idx = notebook.n_pages() + 1;
    let tab_lbl = Label::new(Some(&format!("Terminal {idx}")));
    let close_btn = Button::from_icon_name("window-close-symbolic");
    close_btn.set_has_frame(false);
    tab_box.append(&tab_lbl);
    tab_box.append(&close_btn);

    let page_num = notebook.append_page(&widget, Some(&tab_box));
    notebook.set_current_page(Some(page_num));
    widget.grab_focus();

    let nb_c = notebook.clone();
    let w_c = widget.clone();
    let win_c = window.clone();
    close_btn.connect_clicked(move |_| {
        if let Some(p) = nb_c.page_num(&w_c) {
            nb_c.remove_page(Some(p));
        }
        if nb_c.n_pages() == 0 {
            win_c.close();
        }
    });

    // Close tab automatically when shell process exits
    let nb_e = notebook.clone();
    let w_e = widget.clone();
    let win_e = window.clone();
    widget.connect_local("child-exited", false, move |_| {
        if let Some(p) = nb_e.page_num(&w_e) {
            nb_e.remove_page(Some(p));
        }
        if nb_e.n_pages() == 0 {
            win_e.close();
        }
        None
    });
}

fn build_ui(app: &Application) {
    crate::ui::apply_nord_css();
    let provider = CssProvider::new();
    provider.load_from_data(TERM_CSS);
    if let Some(display) = gdk::Display::default() {
        gtk4::style_context_add_provider_for_display(
            &display,
            &provider,
            gtk4::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }

    let window = ApplicationWindow::builder()
        .application(app)
        .title("Kanso Terminal")
        .default_width(960)
        .default_height(620)
        .build();

    let header = HeaderBar::new();
    crate::attach_minimize_button(&header);
    let new_tab_btn = Button::from_icon_name("tab-new-symbolic");
    new_tab_btn.set_tooltip_text(Some("New Tab (Ctrl+Shift+T)"));
    let copy_btn = Button::from_icon_name("edit-copy-symbolic");
    copy_btn.set_tooltip_text(Some("Copy (Ctrl+Shift+C)"));
    let paste_btn = Button::from_icon_name("edit-paste-symbolic");
    paste_btn.set_tooltip_text(Some("Paste (Ctrl+Shift+V)"));
    header.pack_start(&new_tab_btn);
    header.pack_end(&paste_btn);
    header.pack_end(&copy_btn);
    window.set_titlebar(Some(&header));

    let notebook = Notebook::new();
    notebook.set_scrollable(true);
    window.set_child(Some(&notebook));

    spawn_terminal_tab(&notebook, &window);

    let (nb_c, win_c) = (notebook.clone(), window.clone());
    new_tab_btn.connect_clicked(move |_| spawn_terminal_tab(&nb_c, &win_c));

    let nb_cp = notebook.clone();
    copy_btn.connect_clicked(move |_| {
        if let Some(vte) = current_vte_ptr(&nb_cp) {
            unsafe { vte_terminal_copy_clipboard_format(vte, 1) };
        }
    });

    let nb_ps = notebook.clone();
    paste_btn.connect_clicked(move |_| {
        if let Some(vte) = current_vte_ptr(&nb_ps) {
            unsafe { vte_terminal_paste_clipboard(vte) };
        }
    });

    let (nb_k, win_k) = (notebook.clone(), window.clone());
    let key_ctrl = gtk4::EventControllerKey::new();
    key_ctrl.connect_key_pressed(move |_, key, _, mods| {
        let ctrl_shift = gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::SHIFT_MASK;
        if mods.contains(ctrl_shift) && key == gdk::Key::T {
            spawn_terminal_tab(&nb_k, &win_k);
            return glib::Propagation::Stop;
        }
        if mods.contains(ctrl_shift) && key == gdk::Key::C {
            if let Some(vte) = current_vte_ptr(&nb_k) {
                unsafe { vte_terminal_copy_clipboard_format(vte, 1) };
            }
            return glib::Propagation::Stop;
        }
        if mods.contains(ctrl_shift) && key == gdk::Key::V {
            if let Some(vte) = current_vte_ptr(&nb_k) {
                unsafe { vte_terminal_paste_clipboard(vte) };
            }
            return glib::Propagation::Stop;
        }
        if mods.contains(gdk::ModifierType::CONTROL_MASK)
            && (key == gdk::Key::plus || key == gdk::Key::equal)
        {
            if let Some(vte) = current_vte_ptr(&nb_k) {
                unsafe {
                    let s = vte_terminal_get_font_scale(vte);
                    vte_terminal_set_font_scale(vte, (s + 0.1).min(2.5));
                }
            }
            return glib::Propagation::Stop;
        }
        if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::minus {
            if let Some(vte) = current_vte_ptr(&nb_k) {
                unsafe {
                    let s = vte_terminal_get_font_scale(vte);
                    vte_terminal_set_font_scale(vte, (s - 0.1).max(0.5));
                }
            }
            return glib::Propagation::Stop;
        }
        if mods.contains(gdk::ModifierType::CONTROL_MASK) && key == gdk::Key::_0 {
            if let Some(vte) = current_vte_ptr(&nb_k) {
                unsafe { vte_terminal_set_font_scale(vte, 1.0) };
            }
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    });
    window.add_controller(key_ctrl);

    window.present();
}

pub fn run() -> i32 {
    let app = Application::builder()
        .application_id(APP_ID)
        .flags(gtk4::gio::ApplicationFlags::NON_UNIQUE)
        .build();
    app.connect_activate(build_ui);
    app.run_with_args(&["kanso-term"]).into()
}
