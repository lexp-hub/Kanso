//! Native Rust + GTK4 suite of Kanso DE desktop utilities.
//!
//! Designed with familiar split-pane, StackSwitcher, and card-grid GTK4 layouts
//! using Ghostty as the unified system terminal.

use crate::ui;
use gtk4::gio;
use gtk4::prelude::*;
use gtk4::{
    Application, Box as GtkBox, Button, DropDown, FileDialog, FlowBox, Image, Label, ListBox,
    ListBoxRow, Orientation, Picture, ProgressBar, Scale, ScrolledWindow, SearchEntry, Stack,
    StackSwitcher, StringList, Switch, TextView,
};
use std::cell::RefCell;
use std::path::PathBuf;
use std::process::Command;
use std::rc::Rc;

fn cmd_out(bin: &str, args: &[&str]) -> String {
    Command::new(bin)
        .args(args)
        .output()
        .map(|o| {
            let s = String::from_utf8_lossy(&o.stdout).to_string();
            if s.trim().is_empty() {
                String::from_utf8_lossy(&o.stderr).to_string()
            } else {
                s
            }
        })
        .unwrap_or_else(|e| format!("Failed to run {bin}: {e}"))
}

// -----------------------------------------------------------------------------
// 1. Kanso Disks (`kanso-disks`) — Classic 2-pane Drive & Partition Inspector
// -----------------------------------------------------------------------------
pub fn run_disks() -> i32 {
    ui::run_non_unique("org.kansode.disks", "kanso-disks", |app| {
        let (window, header) = ui::build_window(app, "Disks", 880, 560);
        let refresh_btn = Button::from_icon_name("view-refresh-symbolic");
        header.pack_end(&refresh_btn);

        let root = GtkBox::new(Orientation::Horizontal, 0);
        let drive_list = ListBox::new();
        drive_list.set_size_request(230, -1);
        drive_list.add_css_class("places-sidebar");
        let left_scroll = ScrolledWindow::builder().child(&drive_list).build();

        let right_box = GtkBox::new(Orientation::Vertical, 12);
        right_box.set_hexpand(true);
        right_box.set_margin_top(16);
        right_box.set_margin_bottom(16);
        right_box.set_margin_start(18);
        right_box.set_margin_end(18);

        let part_list = ListBox::new();
        let right_scroll = ScrolledWindow::builder().vexpand(true).child(&part_list).build();
        let drive_title = Label::new(Some("Select a drive"));
        drive_title.add_css_class("kanso-title");
        drive_title.set_halign(gtk4::Align::Start);
        let drive_sub = Label::new(Some(""));
        drive_sub.add_css_class("kanso-muted");
        drive_sub.set_halign(gtk4::Align::Start);
        right_box.append(&drive_title);
        right_box.append(&drive_sub);
        right_box.append(&right_scroll);

        root.append(&left_scroll);
        root.append(&right_box);
        window.set_child(Some(&root));

        let drives_data: Rc<RefCell<Vec<(String, String, String)>>> = Rc::new(RefCell::new(Vec::new()));

        let show_drive = {
            let part_list = part_list.clone();
            let drive_title = drive_title.clone();
            let drive_sub = drive_sub.clone();
            Rc::new(move |dev: &str, size: &str, model: &str| {
                drive_title.set_text(&format!("/dev/{dev} — {model}"));
                drive_sub.set_text(&format!("Capacity: {size}"));
                while let Some(c) = part_list.first_child() {
                    part_list.remove(&c);
                }
                let raw = cmd_out("lsblk", &["-n", "-l", "-o", "NAME,SIZE,FSTYPE,MOUNTPOINT", &format!("/dev/{dev}")]);
                for line in raw.lines().skip(1).filter(|l| !l.trim().is_empty()) {
                    let cols: Vec<&str> = line.split_whitespace().collect();
                    let pdev = cols.first().copied().unwrap_or("");
                    let psize = cols.get(1).copied().unwrap_or("");
                    let pfs = cols.get(2).copied().unwrap_or("unformatted");
                    let pmnt = cols.get(3).copied().unwrap_or("Not mounted");

                    let card = GtkBox::new(Orientation::Horizontal, 10);
                    card.add_css_class("kanso-card");
                    card.set_margin_bottom(8);

                    let info = GtkBox::new(Orientation::Vertical, 2);
                    info.set_hexpand(true);
                    let t = Label::new(Some(&format!("/dev/{pdev}  ({psize})")));
                    t.add_css_class("kanso-title");
                    t.set_halign(gtk4::Align::Start);
                    let s = Label::new(Some(&format!("Filesystem: {pfs}   •   Mounted at: {pmnt}")));
                    s.add_css_class("kanso-muted");
                    s.set_halign(gtk4::Align::Start);
                    info.append(&t);
                    info.append(&s);
                    card.append(&info);

                    let is_mounted = pmnt != "Not mounted" && pmnt.starts_with('/');
                    if is_mounted {
                        let m_path = pmnt.to_string();
                        let open_b = Button::with_label("Open");
                        open_b.connect_clicked(move |_| {
                            let _ = Command::new("kanso-files").arg(&m_path).spawn();
                        });
                        card.append(&open_b);
                    }
                    let dev_path = format!("/dev/{pdev}");
                    let mnt_btn = Button::with_label(if is_mounted { "Unmount" } else { "Mount" });
                    mnt_btn.connect_clicked(move |_| {
                        let op = if is_mounted { "unmount" } else { "mount" };
                        let _ = Command::new("udisksctl").args([op, "-b", &dev_path]).spawn();
                    });
                    card.append(&mnt_btn);
                    part_list.append(&card);
                }
            })
        };

        let load_drives = {
            let drive_list = drive_list.clone();
            let drives_data = drives_data.clone();
            let show_drive = show_drive.clone();
            move || {
                while let Some(c) = drive_list.first_child() {
                    drive_list.remove(&c);
                }
                drives_data.borrow_mut().clear();
                let raw = cmd_out("lsblk", &["-d", "-n", "-o", "NAME,SIZE,MODEL"]);
                for line in raw.lines().filter(|l| !l.trim().is_empty()) {
                    let cols: Vec<&str> = line.split_whitespace().collect();
                    let dev = cols.first().copied().unwrap_or("");
                    if dev.starts_with("loop") || dev.starts_with("zram") {
                        continue;
                    }
                    let size = cols.get(1).copied().unwrap_or("");
                    let model = if cols.len() > 2 { cols[2..].join(" ") } else { "Drive".into() };
                    let row = ListBoxRow::new();
                    let h = GtkBox::new(Orientation::Horizontal, 10);
                    h.set_margin_top(8);
                    h.set_margin_bottom(8);
                    h.set_margin_start(10);
                    h.set_margin_end(10);
                    let icon = Image::from_icon_name("drive-harddisk-symbolic");
                    let v = GtkBox::new(Orientation::Vertical, 2);
                    let l1 = Label::new(Some(&model));
                    l1.set_halign(gtk4::Align::Start);
                    let l2 = Label::new(Some(&format!("/dev/{dev} • {size}")));
                    l2.add_css_class("kanso-muted");
                    l2.set_halign(gtk4::Align::Start);
                    v.append(&l1);
                    v.append(&l2);
                    h.append(&icon);
                    h.append(&v);
                    row.set_child(Some(&h));
                    drive_list.append(&row);
                    drives_data.borrow_mut().push((dev.to_string(), size.to_string(), model));
                }
                if let Some((d, s, m)) = drives_data.borrow().first().cloned() {
                    show_drive(&d, &s, &m);
                }
            }
        };

        load_drives();
        {
            let drives_data = drives_data.clone();
            let show_drive = show_drive.clone();
            drive_list.connect_row_activated(move |_, row| {
                if let Some((d, s, m)) = drives_data.borrow().get(row.index() as usize).cloned() {
                    show_drive(&d, &s, &m);
                }
            });
        }
        refresh_btn.connect_clicked(move |_| load_drives());
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 2. Kanso Logs (`kanso-logs`) — 2-pane Category Sidebar + Searchable Log View
// -----------------------------------------------------------------------------
pub fn run_logs() -> i32 {
    ui::run_non_unique("org.kansode.logs", "kanso-logs", |app| {
        let (window, header) = ui::build_window(app, "Kanso Logs", 980, 620);
        let search = SearchEntry::new();
        search.set_placeholder_text(Some("Search logs..."));
        header.pack_start(&search);

        let count_lbl = Label::new(Some("0 lines"));
        count_lbl.add_css_class("kanso-muted");
        count_lbl.set_margin_end(8);
        let copy_btn = Button::from_icon_name("edit-copy-symbolic");
        copy_btn.set_tooltip_text(Some("Copy visible logs"));
        let refresh_btn = Button::from_icon_name("view-refresh-symbolic");
        refresh_btn.set_tooltip_text(Some("Refresh"));
        header.pack_end(&refresh_btn);
        header.pack_end(&copy_btn);
        header.pack_end(&count_lbl);

        let root = GtkBox::new(Orientation::Horizontal, 0);
        let cat_list = ListBox::new();
        cat_list.add_css_class("navigation-sidebar");
        cat_list.set_size_request(210, -1);
        cat_list.set_margin_top(8);
        cat_list.set_margin_bottom(8);
        cat_list.set_margin_start(8);
        cat_list.set_margin_end(4);
        let categories = [
            ("Important (Errors)", "dialog-error-symbolic"),
            ("All Logs", "view-list-symbolic"),
            ("System", "computer-symbolic"),
            ("Kernel", "emblem-system-symbolic"),
            ("User Apps", "view-app-grid-symbolic"),
        ];
        for (cat, icon_name) in categories {
            let row = ListBoxRow::new();
            let h = GtkBox::new(Orientation::Horizontal, 10);
            h.set_margin_top(8);
            h.set_margin_bottom(8);
            h.set_margin_start(10);
            h.set_margin_end(10);
            let ic = Image::from_icon_name(icon_name);
            ic.set_pixel_size(16);
            let lbl = Label::new(Some(cat));
            lbl.set_halign(gtk4::Align::Start);
            h.append(&ic);
            h.append(&lbl);
            row.set_child(Some(&h));
            cat_list.append(&row);
        }
        if let Some(first) = cat_list.row_at_index(0) {
            cat_list.select_row(Some(&first));
        }

        let tv = TextView::new();
        tv.set_editable(false);
        tv.set_wrap_mode(gtk4::WrapMode::WordChar);
        tv.add_css_class("kanso-mono");
        tv.set_margin_top(12);
        tv.set_margin_bottom(12);
        tv.set_margin_start(14);
        tv.set_margin_end(14);
        let scroller = ScrolledWindow::builder().vexpand(true).hexpand(true).child(&tv).build();

        let log_card = GtkBox::new(Orientation::Vertical, 0);
        log_card.add_css_class("kanso-card");
        log_card.set_margin_top(10);
        log_card.set_margin_bottom(10);
        log_card.set_margin_start(6);
        log_card.set_margin_end(12);
        log_card.append(&scroller);

        root.append(&cat_list);
        root.append(&log_card);
        window.set_child(Some(&root));

        let active_cat = Rc::new(RefCell::new(0usize));
        let load = {
            let tv = tv.clone();
            let search = search.clone();
            let active_cat = active_cat.clone();
            let count_lbl = count_lbl.clone();
            Rc::new(move || {
                let mut args = vec!["-n", "250", "--no-pager", "-o", "short-iso"];
                match *active_cat.borrow() {
                    0 => args.extend(["-p", "err"]),
                    2 => args.push("--system"),
                    3 => args.push("-k"),
                    4 => args.push("--user"),
                    _ => {}
                }
                let q = search.text().to_lowercase();
                let raw = cmd_out("journalctl", &args);
                let filtered: String = if q.is_empty() {
                    raw
                } else {
                    raw.lines().filter(|l| l.to_lowercase().contains(&q)).collect::<Vec<_>>().join("\n")
                };
                let n = filtered.lines().count();
                count_lbl.set_text(&format!("{n} lines"));
                tv.buffer().set_text(if filtered.trim().is_empty() {
                    "No log entries matched this filter."
                } else {
                    &filtered
                });
            })
        };
        load();
        {
            let tv = tv.clone();
            copy_btn.connect_clicked(move |_| {
                let buf = tv.buffer();
                let txt = buf.text(&buf.start_iter(), &buf.end_iter(), false);
                if let Some(disp) = gtk4::gdk::Display::default() {
                    disp.clipboard().set_text(&txt);
                }
            });
        }
        {
            let load = load.clone();
            let active_cat = active_cat.clone();
            cat_list.connect_row_activated(move |_, row| {
                *active_cat.borrow_mut() = row.index().max(0) as usize;
                load();
            });
        }
        {
            let load = load.clone();
            refresh_btn.connect_clicked(move |_| load());
        }
        {
            let load = load.clone();
            search.connect_search_changed(move |_| load());
        }
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 3. Kanso Software (`kanso-software` / `kanso-packages`) — StackSwitcher Store
// -----------------------------------------------------------------------------
pub fn run_software() -> i32 {
    ui::run_non_unique("org.kansode.software", "kanso-software", |app| {
        let (window, header) = ui::build_window(app, "Software", 900, 620);

        let stack = Stack::new();
        stack.set_transition_type(gtk4::StackTransitionType::SlideLeftRight);
        stack.set_transition_duration(380);
        let switcher = StackSwitcher::new();
        switcher.set_stack(Some(&stack));
        header.set_title_widget(Some(&switcher));

        let search = SearchEntry::new();
        search.set_placeholder_text(Some("Search apps & packages..."));
        header.pack_start(&search);

        // Explore / Search page
        let explore_list = ListBox::new();
        let explore_scroll = ScrolledWindow::builder().vexpand(true).child(&explore_list).build();
        stack.add_titled(&explore_scroll, Some("explore"), "Explore");

        // Installed page
        let inst_list = ListBox::new();
        let inst_scroll = ScrolledWindow::builder().vexpand(true).child(&inst_list).build();
        stack.add_titled(&inst_scroll, Some("installed"), "Installed");

        // Updates page
        let upd_box = GtkBox::new(Orientation::Vertical, 12);
        upd_box.set_margin_top(18);
        upd_box.set_margin_start(18);
        upd_box.set_margin_end(18);
        let upd_card = ui::make_card("System & App Updates", Some("Update DNF packages and Flatpak apps in Ghostty"));
        let upd_btn = Button::with_label("Check & Update All");
        upd_btn.add_css_class("suggested-action");
        upd_btn.connect_clicked(|_| {
            let _ = Command::new("ghostty")
                .args(["-e", "bash", "-c", "sudo dnf upgrade --refresh && flatpak update -y; read -p 'Press Enter to close...'"])
                .spawn();
        });
        upd_card.append(&upd_btn);
        upd_box.append(&upd_card);
        stack.add_titled(&upd_box, Some("updates"), "Updates");

        window.set_child(Some(&stack));

        // Populate Installed Flatpaks
        let inst_raw = cmd_out("flatpak", &["list", "--app", "--columns=name,application"]);
        for line in inst_raw.lines().filter(|l| !l.trim().is_empty()) {
            let mut parts = line.split('\t');
            let name = parts.next().unwrap_or(line).trim();
            let app_id = parts.next().unwrap_or("").trim().to_string();
            let row = GtkBox::new(Orientation::Horizontal, 10);
            row.add_css_class("kanso-card");
            row.set_margin_top(4);
            row.set_margin_bottom(4);
            row.set_margin_start(12);
            row.set_margin_end(12);
            let lbl = Label::new(Some(&format!("{name}  ({app_id})")));
            lbl.set_hexpand(true);
            lbl.set_halign(gtk4::Align::Start);
            row.append(&lbl);
            if !app_id.is_empty() {
                let rm = Button::with_label("Uninstall");
                rm.connect_clicked(move |_| {
                    let _ = Command::new("ghostty")
                        .args(["-e", "bash", "-c", &format!("flatpak uninstall -y {app_id}; read -p 'Done...'")])
                        .spawn();
                });
                row.append(&rm);
            }
            inst_list.append(&row);
        }

        let search_fn = {
            let explore_list = explore_list.clone();
            let stack = stack.clone();
            move |q: String| {
                stack.set_visible_child_name("explore");
                while let Some(c) = explore_list.first_child() {
                    explore_list.remove(&c);
                }
                if q.trim().is_empty() {
                    explore_list.append(&ui::make_card("Search DNF & Flatpak", Some("Type an application or package name above and press Enter.")));
                    return;
                }
                let raw = cmd_out("dnf", &["search", "-q", q.trim()]);
                for line in raw.lines().filter(|l| !l.trim().is_empty() && !l.starts_with("===")).take(40) {
                    let row = GtkBox::new(Orientation::Horizontal, 10);
                    row.add_css_class("kanso-card");
                    row.set_margin_top(4);
                    row.set_margin_bottom(4);
                    row.set_margin_start(12);
                    row.set_margin_end(12);
                    let lbl = Label::new(Some(line));
                    lbl.set_hexpand(true);
                    lbl.set_halign(gtk4::Align::Start);
                    row.append(&lbl);
                    if let Some(pkg) = line.split('.').next().map(|s| s.trim().to_string()) {
                        let btn = Button::with_label("Install");
                        btn.connect_clicked(move |_| {
                            let _ = Command::new("ghostty")
                                .args(["-e", "bash", "-c", &format!("sudo dnf install -y {pkg}; read -p 'Done...'")])
                                .spawn();
                        });
                        row.append(&btn);
                    }
                    explore_list.append(&row);
                }
            }
        };
        search_fn(String::new());
        search.connect_activate(move |s| search_fn(s.text().to_string()));

        window.present();
    })
}

// -----------------------------------------------------------------------------
// 4. Kanso Tweaks (`kanso-tweaks`)
// -----------------------------------------------------------------------------
pub fn run_tweaks() -> i32 {
    ui::run_non_unique("org.kansode.tweaks", "kanso-tweaks", |app| {
        let (window, _header) = ui::build_window(app, "Tweaks", 640, 500);
        let root = GtkBox::new(Orientation::Vertical, 12);
        root.set_margin_top(16);
        root.set_margin_bottom(16);
        root.set_margin_start(16);
        root.set_margin_end(16);

        let make_row = |title: &str, sub: &str, widget: &gtk4::Widget| -> GtkBox {
            let card = GtkBox::new(Orientation::Horizontal, 12);
            card.add_css_class("kanso-card");
            let text_box = GtkBox::new(Orientation::Vertical, 2);
            text_box.set_hexpand(true);
            let t = Label::new(Some(title));
            t.add_css_class("kanso-title");
            t.set_halign(gtk4::Align::Start);
            let s = Label::new(Some(sub));
            s.add_css_class("kanso-muted");
            s.set_halign(gtk4::Align::Start);
            text_box.append(&t);
            text_box.append(&s);
            card.append(&text_box);
            card.append(widget);
            card
        };

        let anim_sw = Switch::new();
        anim_sw.set_active(true);
        anim_sw.set_valign(gtk4::Align::Center);
        anim_sw.connect_state_set(|_, active| {
            let val = if active { "true" } else { "false" };
            let _ = Command::new("hyprctl").args(["keyword", "animations:enabled", val]).status();
            gtk4::glib::Propagation::Proceed
        });
        root.append(&make_row("Smooth Animations", "Weighted window & snap glide curves", anim_sw.upcast_ref()));

        let cursor_dd = DropDown::new(
            Some(StringList::new(&["Bibata-Modern-Classic", "Bibata-Modern-Ice", "Adwaita"])),
            None::<gtk4::Expression>,
        );
        cursor_dd.set_valign(gtk4::Align::Center);
        cursor_dd.connect_selected_notify(|dd| {
            let names = ["Bibata-Modern-Classic", "Bibata-Modern-Ice", "Adwaita"];
            if let Some(chosen) = names.get(dd.selected() as usize) {
                let _ = Command::new("hyprctl").args(["setcursor", chosen, "24"]).status();
            }
        });
        root.append(&make_row("Cursor Theme", "Apply cursor theme immediately", cursor_dd.upcast_ref()));

        let gaps_scale = Scale::with_range(Orientation::Horizontal, 0.0, 20.0, 2.0);
        gaps_scale.set_value(8.0);
        gaps_scale.set_size_request(180, -1);
        gaps_scale.connect_value_changed(|s| {
            let _ = Command::new("hyprctl")
                .args(["keyword", "general:gaps_out", &format!("{}", s.value() as i32)])
                .status();
        });
        root.append(&make_row("Window Gaps", "Outer spacing between windows & edges", gaps_scale.upcast_ref()));

        let round_scale = Scale::with_range(Orientation::Horizontal, 0.0, 24.0, 2.0);
        round_scale.set_value(18.0);
        round_scale.set_size_request(180, -1);
        round_scale.connect_value_changed(|s| {
            let _ = Command::new("hyprctl")
                .args(["keyword", "decoration:rounding", &format!("{}", s.value() as i32)])
                .status();
        });
        root.append(&make_row("Corner Rounding", "Window & titlebar corner radius", round_scale.upcast_ref()));

        window.set_child(Some(&root));
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 5. Kanso Document Viewer (`kanso-docs`)
// -----------------------------------------------------------------------------
pub fn run_docs(args: &[String]) -> i32 {
    let initial = args.first().map(PathBuf::from);
    let app = Application::builder()
        .application_id("org.kansode.docs")
        .flags(gtk4::gio::ApplicationFlags::NON_UNIQUE)
        .build();
    app.connect_activate(move |app| {
        let (window, header) = ui::build_window(app, "Document Viewer", 860, 640);
        let open_btn = Button::from_icon_name("document-open-symbolic");
        let prev_btn = Button::from_icon_name("go-previous-symbolic");
        let next_btn = Button::from_icon_name("go-next-symbolic");
        let page_lbl = Label::new(Some("Open a PDF or document"));
        header.pack_start(&open_btn);
        header.pack_start(&prev_btn);
        header.pack_start(&next_btn);
        header.pack_end(&page_lbl);

        let pic = Picture::new();
        pic.set_can_shrink(true);
        let scroller = ScrolledWindow::builder().vexpand(true).hexpand(true).child(&pic).build();
        window.set_child(Some(&scroller));

        let current_pdf: Rc<RefCell<Option<PathBuf>>> = Rc::new(RefCell::new(None));
        let current_page: Rc<RefCell<usize>> = Rc::new(RefCell::new(1));

        let render_page = {
            let pic = pic.clone();
            let page_lbl = page_lbl.clone();
            Rc::new(move |pdf: &PathBuf, page: usize| {
                let out_prefix = "/tmp/kanso-doc-page";
                let _ = Command::new("pdftoppm")
                    .args(["-png", "-r", "150", "-f", &page.to_string(), "-l", &page.to_string(), "-singlefile", &pdf.display().to_string(), out_prefix])
                    .status();
                let img = PathBuf::from(format!("{out_prefix}.png"));
                if img.exists() {
                    pic.set_file(Some(&gio::File::for_path(&img)));
                    page_lbl.set_text(&format!("Page {page}"));
                } else {
                    page_lbl.set_text("Install poppler-utils (pdftoppm) to render PDFs");
                }
            })
        };

        if let Some(p) = &initial {
            if p.exists() {
                *current_pdf.borrow_mut() = Some(p.clone());
                render_page(p, 1);
            }
        }

        {
            let window_ref = window.clone();
            let current_pdf = current_pdf.clone();
            let current_page = current_page.clone();
            let render_page = render_page.clone();
            open_btn.connect_clicked(move |_| {
                let dlg = FileDialog::builder().title("Open Document").build();
                let current_pdf = current_pdf.clone();
                let current_page = current_page.clone();
                let render_page = render_page.clone();
                dlg.open(Some(&window_ref), None::<&gio::Cancellable>, move |res| {
                    if let Ok(f) = res {
                        if let Some(path) = f.path() {
                            *current_pdf.borrow_mut() = Some(path.clone());
                            *current_page.borrow_mut() = 1;
                            render_page(&path, 1);
                        }
                    }
                });
            });
        }
        {
            let current_pdf = current_pdf.clone();
            let current_page = current_page.clone();
            let render_page = render_page.clone();
            prev_btn.connect_clicked(move |_| {
                if let Some(p) = current_pdf.borrow().as_ref() {
                    let mut pg = current_page.borrow_mut();
                    if *pg > 1 {
                        *pg -= 1;
                        render_page(p, *pg);
                    }
                }
            });
        }
        {
            let current_pdf = current_pdf.clone();
            let current_page = current_page.clone();
            let render_page = render_page.clone();
            next_btn.connect_clicked(move |_| {
                if let Some(p) = current_pdf.borrow().as_ref() {
                    let mut pg = current_page.borrow_mut();
                    *pg += 1;
                    render_page(p, *pg);
                }
            });
        }
        window.present();
    });
    app.run_with_args(&["kanso-docs"]).into()
}

// -----------------------------------------------------------------------------
// 6. Kanso Camera (`kanso-camera`)
// -----------------------------------------------------------------------------
fn list_video_devices() -> Vec<String> {
    let mut devs = Vec::new();
    if let Ok(entries) = std::fs::read_dir("/dev") {
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().to_string();
            if name.starts_with("video") {
                devs.push(format!("/dev/{name}"));
            }
        }
    }
    devs.sort();
    if devs.is_empty() {
        devs.push("/dev/video0".to_string());
    }
    devs
}

pub fn run_camera() -> i32 {
    ui::run_non_unique("org.kansode.camera", "kanso-camera", |app| {
        let (window, header) = ui::build_window(app, "Kanso Camera", 800, 580);

        let devices = Rc::new(list_video_devices());
        let dev_refs: Vec<&str> = devices.iter().map(|s| s.as_str()).collect();
        let dev_list = StringList::new(&dev_refs);
        let dev_dd = DropDown::new(Some(dev_list), gtk4::Expression::NONE);
        header.pack_start(&dev_dd);

        let gallery_btn = Button::from_icon_name("folder-pictures-symbolic");
        gallery_btn.set_tooltip_text(Some("Open Camera Folder"));
        let snap_btn = Button::with_label("Take Photo");
        snap_btn.add_css_class("suggested-action");
        header.pack_end(&snap_btn);
        header.pack_end(&gallery_btn);

        let preview_frame = GtkBox::new(Orientation::Vertical, 0);
        preview_frame.add_css_class("kanso-card");
        preview_frame.set_vexpand(true);
        preview_frame.set_hexpand(true);

        let pic = Picture::new();
        pic.set_vexpand(true);
        pic.set_hexpand(true);
        pic.set_content_fit(gtk4::ContentFit::Contain);
        preview_frame.append(&pic);

        let status = Label::new(Some("Starting live camera preview..."));
        status.add_css_class("kanso-muted");
        status.set_halign(gtk4::Align::Start);

        let root = GtkBox::new(Orientation::Vertical, 10);
        root.set_margin_top(12);
        root.set_margin_bottom(12);
        root.set_margin_start(14);
        root.set_margin_end(14);
        root.append(&preview_frame);
        root.append(&status);

        let preview_path = format!("/tmp/kanso_cam_preview_{}.jpg", std::process::id());
        let child_proc: Rc<RefCell<Option<std::process::Child>>> = Rc::new(RefCell::new(None));
        let active_dev = Rc::new(RefCell::new(devices[0].clone()));

        let start_preview = {
            let child_proc = child_proc.clone();
            let preview_path = preview_path.clone();
            let status = status.clone();
            Rc::new(move |dev: &str| {
                if let Some(mut old) = child_proc.borrow_mut().take() {
                    let _ = old.kill();
                    let _ = old.wait();
                }
                let _ = std::fs::remove_file(&preview_path);
                let spawned = Command::new("ffmpeg")
                    .args([
                        "-loglevel", "error",
                        "-f", "v4l2",
                        "-video_size", "640x480",
                        "-i", dev,
                        "-vf", "fps=12",
                        "-update", "1",
                        "-y", &preview_path,
                    ])
                    .stdin(std::process::Stdio::null())
                    .stdout(std::process::Stdio::null())
                    .stderr(std::process::Stdio::null())
                    .spawn();
                match spawned {
                    Ok(c) => {
                        *child_proc.borrow_mut() = Some(c);
                        status.set_text(&format!("Live preview active on {dev}"));
                    }
                    Err(_) => {
                        status.set_text("ffmpeg not found — cannot start live preview.");
                    }
                }
            })
        };

        start_preview(&devices[0]);

        {
            let devices = devices.clone();
            let active_dev = active_dev.clone();
            let start_preview = start_preview.clone();
            dev_dd.connect_selected_notify(move |dd| {
                let idx = dd.selected() as usize;
                if let Some(dev) = devices.get(idx) {
                    *active_dev.borrow_mut() = dev.clone();
                    start_preview(dev);
                }
            });
        }

        // Poll preview frame every 90ms
        let timer_active = Rc::new(RefCell::new(true));
        {
            let pic = pic.clone();
            let preview_path = preview_path.clone();
            let timer_active = timer_active.clone();
            let last_mtime: Rc<RefCell<Option<std::time::SystemTime>>> = Rc::new(RefCell::new(None));
            gtk4::glib::timeout_add_local(std::time::Duration::from_millis(90), move || {
                if !*timer_active.borrow() {
                    return gtk4::glib::ControlFlow::Break;
                }
                if let Ok(meta) = std::fs::metadata(&preview_path) {
                    if let Ok(mt) = meta.modified() {
                        let changed = last_mtime.borrow().map(|prev| prev != mt).unwrap_or(true);
                        if changed && meta.len() > 512 {
                            *last_mtime.borrow_mut() = Some(mt);
                            pic.set_file(Some(&gio::File::for_path(&preview_path)));
                        }
                    }
                }
                gtk4::glib::ControlFlow::Continue
            });
        }

        {
            let preview_path = preview_path.clone();
            let status = status.clone();
            let active_dev = active_dev.clone();
            snap_btn.connect_clicked(move |_| {
                let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
                let dir = format!("{home}/Pictures/Camera");
                let _ = std::fs::create_dir_all(&dir);
                let out = format!("{dir}/kanso-{}.jpg", chrono_stamp());
                if std::fs::copy(&preview_path, &out).is_ok() {
                    status.set_text(&format!("Photo saved: {out}"));
                } else {
                    let dev = active_dev.borrow().clone();
                    let rc = Command::new("ffmpeg")
                        .args(["-y", "-f", "v4l2", "-i", &dev, "-frames:v", "1", &out])
                        .status();
                    if rc.map(|s| s.success()).unwrap_or(false) {
                        status.set_text(&format!("Photo saved: {out}"));
                    } else {
                        status.set_text(&format!("No camera signal on {dev}"));
                    }
                }
            });
        }

        gallery_btn.connect_clicked(|_| {
            let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
            let dir = format!("{home}/Pictures/Camera");
            let _ = std::fs::create_dir_all(&dir);
            let _ = Command::new("kanso-files").arg(&dir).spawn();
        });

        {
            let child_proc = child_proc.clone();
            let timer_active = timer_active.clone();
            let preview_path = preview_path.clone();
            window.connect_close_request(move |_| {
                *timer_active.borrow_mut() = false;
                if let Some(mut c) = child_proc.borrow_mut().take() {
                    let _ = c.kill();
                    let _ = c.wait();
                }
                let _ = std::fs::remove_file(&preview_path);
                gtk4::glib::Propagation::Proceed
            });
        }

        window.set_child(Some(&root));
        window.present();
    })
}

fn chrono_stamp() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

// -----------------------------------------------------------------------------
// 7. Kanso Boxes (`kanso-boxes`) — Iconic VM Card Grid + Quick Controls
// -----------------------------------------------------------------------------
pub fn run_boxes() -> i32 {
    ui::run_non_unique("org.kansode.boxes", "kanso-boxes", |app| {
        let (window, header) = ui::build_window(app, "Kanso Boxes", 900, 560);
        let new_btn = Button::from_icon_name("list-add-symbolic");
        new_btn.set_tooltip_text(Some("New VM (virt-manager)"));
        new_btn.connect_clicked(|_| {
            let _ = Command::new("virt-manager").spawn();
        });
        let refresh = Button::from_icon_name("view-refresh-symbolic");
        refresh.set_tooltip_text(Some("Refresh VMs & Containers"));
        header.pack_start(&new_btn);
        header.pack_end(&refresh);

        let flow = FlowBox::new();
        flow.set_valign(gtk4::Align::Start);
        flow.set_selection_mode(gtk4::SelectionMode::None);
        flow.set_max_children_per_line(4);
        flow.set_min_children_per_line(1);
        flow.set_row_spacing(14);
        flow.set_column_spacing(14);
        flow.set_margin_top(16);
        flow.set_margin_bottom(16);
        flow.set_margin_start(16);
        flow.set_margin_end(16);
        let scroller = ScrolledWindow::builder().vexpand(true).child(&flow).build();
        window.set_child(Some(&scroller));

        let load_rc: Rc<RefCell<Option<Rc<dyn Fn()>>>> = Rc::new(RefCell::new(None));
        let load = {
            let flow = flow.clone();
            let load_rc = load_rc.clone();
            Rc::new(move || {
                while let Some(c) = flow.first_child() {
                    flow.remove(&c);
                }

                enum BoxKind {
                    Libvirt(&'static str),
                    Distrobox,
                }
                let mut entries: Vec<(String, String, bool, BoxKind)> = Vec::new();

                for (uri, label) in [("qemu:///session", "session")] {
                    let raw = cmd_out("virsh", &["--connect", uri, "list", "--all"]);
                    for line in raw.lines().skip(2).filter(|l| !l.trim().is_empty()) {
                        let cols: Vec<&str> = line.split_whitespace().collect();
                        if cols.len() >= 3 {
                            let name = cols[1].to_string();
                            let state = cols[2..].join(" ");
                            let running = state.to_lowercase().contains("running");
                            entries.push((
                                name,
                                format!("VM ({label}) · {state}"),
                                running,
                                BoxKind::Libvirt(uri),
                            ));
                        }
                    }
                }

                let db_raw = cmd_out("distrobox", &["list", "--no-color"]);
                for line in db_raw.lines().skip(1).filter(|l| l.contains('|')) {
                    let cols: Vec<&str> = line.split('|').map(|s| s.trim()).collect();
                    if cols.len() >= 4 && !cols[1].is_empty() {
                        let name = cols[1].to_string();
                        let status = cols[2].to_string();
                        let running = status.to_lowercase().starts_with("up");
                        entries.push((
                            name,
                            format!("Distrobox · {status}"),
                            running,
                            BoxKind::Distrobox,
                        ));
                    }
                }

                for (name, subtitle, running, kind) in entries {
                    let card = GtkBox::new(Orientation::Vertical, 10);
                    card.add_css_class("kanso-card");
                    card.set_size_request(250, 155);

                    let top = GtkBox::new(Orientation::Horizontal, 10);
                    let icon = Image::from_icon_name(match kind {
                        BoxKind::Libvirt(_) => "computer-symbolic",
                        BoxKind::Distrobox => "utilities-terminal-symbolic",
                    });
                    icon.set_pixel_size(28);
                    let title_col = GtkBox::new(Orientation::Vertical, 2);
                    title_col.set_hexpand(true);
                    let title = Label::new(Some(&name));
                    title.add_css_class("kanso-title");
                    title.set_halign(gtk4::Align::Start);
                    let st_lbl = Label::new(Some(&subtitle));
                    st_lbl.add_css_class(if running { "kanso-val" } else { "kanso-muted" });
                    st_lbl.set_halign(gtk4::Align::Start);
                    st_lbl.set_ellipsize(gtk4::pango::EllipsizeMode::End);
                    title_col.append(&title);
                    title_col.append(&st_lbl);
                    top.append(&icon);
                    top.append(&title_col);

                    let spacer = GtkBox::new(Orientation::Vertical, 0);
                    spacer.set_vexpand(true);

                    let btn_row = GtkBox::new(Orientation::Horizontal, 8);
                    btn_row.set_halign(gtk4::Align::End);
                    match kind {
                        BoxKind::Libvirt(uri) => {
                            if !running {
                                let n1 = name.clone();
                                let lr = load_rc.clone();
                                let sb = Button::with_label("Start");
                                sb.add_css_class("suggested-action");
                                sb.connect_clicked(move |_| {
                                    let _ = Command::new("virsh").args(["--connect", uri, "start", &n1]).status();
                                    if let Some(f) = lr.borrow().as_ref() {
                                        f();
                                    }
                                });
                                btn_row.append(&sb);
                            } else {
                                let n2 = name.clone();
                                let vb = Button::with_label("Open");
                                vb.add_css_class("suggested-action");
                                vb.connect_clicked(move |_| {
                                    let _ = Command::new("virt-viewer").args(["--connect", uri, &n2]).spawn();
                                });
                                let n3 = name.clone();
                                let lr = load_rc.clone();
                                let pb = Button::with_label("Stop");
                                pb.connect_clicked(move |_| {
                                    let _ = Command::new("virsh").args(["--connect", uri, "shutdown", &n3]).status();
                                    if let Some(f) = lr.borrow().as_ref() {
                                        f();
                                    }
                                });
                                btn_row.append(&vb);
                                btn_row.append(&pb);
                            }
                        }
                        BoxKind::Distrobox => {
                            let n1 = name.clone();
                            let eb = Button::with_label("Terminal");
                            eb.add_css_class("suggested-action");
                            eb.connect_clicked(move |_| {
                                let _ = Command::new("ghostty")
                                    .args(["-e", "distrobox", "enter", &n1])
                                    .spawn();
                            });
                            btn_row.append(&eb);
                            if running {
                                let n2 = name.clone();
                                let lr = load_rc.clone();
                                let sb = Button::with_label("Stop");
                                sb.connect_clicked(move |_| {
                                    let _ = Command::new("distrobox").args(["stop", "-Y", &n2]).status();
                                    if let Some(f) = lr.borrow().as_ref() {
                                        f();
                                    }
                                });
                                btn_row.append(&sb);
                            }
                        }
                    }

                    card.append(&top);
                    card.append(&spacer);
                    card.append(&btn_row);
                    flow.insert(&card, -1);
                }

                if flow.first_child().is_none() {
                    flow.insert(
                        &ui::make_card(
                            "No VMs or Distrobox Containers",
                            Some("Click + to create a VM in virt-manager, or create a container with distrobox."),
                        ),
                        -1,
                    );
                }
            })
        };
        *load_rc.borrow_mut() = Some(load.clone());
        load();
        refresh.connect_clicked(move |_| load());
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 8. Kanso Help (`kanso-help`)
// -----------------------------------------------------------------------------
pub fn run_help() -> i32 {
    ui::run_non_unique("org.kansode.help", "kanso-help", |app| {
        let (window, _header) = ui::build_window(app, "Kanso Help", 680, 500);
        let root = GtkBox::new(Orientation::Vertical, 12);
        root.set_margin_top(16);
        root.set_margin_bottom(16);
        root.set_margin_start(16);
        root.set_margin_end(16);

        root.append(&ui::make_card(
            "Multitasking & Window Controls",
            Some("• Drag any window by its titlebar to move it.\n• Drag to left/right/top edges for translucent snap preview.\n• Click the Snap Layouts icon on the topbar for 50/50, 65/35, 1+2, and 2x2 grids."),
        ));
        root.append(&ui::make_card(
            "Dash & Terminal",
            Some("• Drag Dash icons directly left or right to reorder them.\n• Ghostty is the default system terminal everywhere."),
        ));
        window.set_child(Some(&root));
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 9. Kanso Problem Reporting (`kanso-reports`)
// -----------------------------------------------------------------------------
pub fn run_reports() -> i32 {
    ui::run_non_unique("org.kansode.reports", "kanso-reports", |app| {
        let (window, header) = ui::build_window(app, "Problem Reporting", 780, 520);
        let refresh = Button::from_icon_name("view-refresh-symbolic");
        header.pack_end(&refresh);

        let tv = TextView::new();
        tv.set_editable(false);
        tv.add_css_class("kanso-mono");
        tv.set_margin_top(12);
        tv.set_margin_bottom(12);
        tv.set_margin_start(12);
        tv.set_margin_end(12);
        let scroller = ScrolledWindow::builder().vexpand(true).child(&tv).build();

        let load = {
            let tv = tv.clone();
            move || {
                let sys = cmd_out("systemctl", &["--failed", "--no-pager"]);
                let usr = cmd_out("systemctl", &["--user", "--failed", "--no-pager"]);
                let dumps = cmd_out("coredumpctl", &["list", "--no-pager", "-n", "15"]);
                tv.buffer().set_text(&format!(
                    "=== System Failed Units ===\n{sys}\n=== User Failed Units ===\n{usr}\n=== Recent Core Dumps ===\n{dumps}"
                ));
            }
        };
        load();
        refresh.connect_clicked(move |_| load());
        window.set_child(Some(&scroller));
        window.present();
    })
}

// -----------------------------------------------------------------------------
// 10. Kanso Color Profiles (`kanso-color`)
// -----------------------------------------------------------------------------
pub fn run_color() -> i32 {
    ui::run_non_unique("org.kansode.color", "kanso-color", |app| {
        let (window, _header) = ui::build_window(app, "Color Profiles", 660, 440);
        let root = GtkBox::new(Orientation::Vertical, 12);
        root.set_margin_top(16);
        root.set_margin_bottom(16);
        root.set_margin_start(16);
        root.set_margin_end(16);

        let mon_info = cmd_out("hyprctl", &["monitors"]);
        root.append(&ui::make_card("Connected Displays", Some(mon_info.trim())));

        let night_card = ui::make_card("Night Light Temperature (K)", Some("Adjust screen warmth via hyprsunset"));
        let scale = Scale::with_range(Orientation::Horizontal, 2500.0, 6500.0, 100.0);
        scale.set_value(6500.0);
        scale.connect_value_changed(|s| {
            let temp = s.value() as i32;
            if temp >= 6400 {
                let _ = Command::new("pkill").args(["-x", "hyprsunset"]).status();
            } else {
                let _ = Command::new("pkill").args(["-x", "hyprsunset"]).status();
                let _ = Command::new("hyprsunset").args(["-t", &temp.to_string()]).spawn();
            }
        });
        night_card.append(&scale);
        root.append(&night_card);

        window.set_child(Some(&root));
        window.present();
    })
}
