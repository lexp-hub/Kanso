//! Native Rust + GTK4 Image Viewer for Kanso DE (`kanso-viewer`).

use crate::ui;
use gtk4::gio;
use gtk4::prelude::*;
use gtk4::{Application, Box as GtkBox, Button, FileDialog, Label, Orientation, Picture, ScrolledWindow};
use std::cell::RefCell;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::rc::Rc;

const APP_ID: &str = "org.kansode.viewer";

fn is_image(p: &Path) -> bool {
    let Some(ext) = p.extension().and_then(|e| e.to_str()) else {
        return false;
    };
    matches!(
        ext.to_ascii_lowercase().as_str(),
        "png" | "jpg" | "jpeg" | "webp" | "gif" | "bmp" | "svg" | "avif"
    )
}

fn folder_images(path: &Path) -> Vec<PathBuf> {
    let Some(dir) = path.parent() else {
        return vec![path.to_path_buf()];
    };
    let mut items: Vec<PathBuf> = std::fs::read_dir(dir)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| is_image(p))
        .collect();
    items.sort();
    items
}

fn build_ui(app: &Application, initial: Option<PathBuf>) {
    let (window, header) = ui::build_window(app, "Kanso Image Viewer", 900, 620);

    let open_btn = Button::from_icon_name("document-open-symbolic");
    open_btn.set_tooltip_text(Some("Open Image"));
    let prev_btn = Button::from_icon_name("go-previous-symbolic");
    let next_btn = Button::from_icon_name("go-next-symbolic");
    let zoom_out = Button::from_icon_name("zoom-out-symbolic");
    let zoom_in = Button::from_icon_name("zoom-in-symbolic");
    let wall_btn = Button::with_label("Set Wallpaper");

    header.pack_start(&open_btn);
    header.pack_start(&prev_btn);
    header.pack_start(&next_btn);
    header.pack_end(&wall_btn);
    header.pack_end(&zoom_in);
    header.pack_end(&zoom_out);

    let vbox = GtkBox::new(Orientation::Vertical, 0);
    let picture = Picture::new();
    picture.set_can_shrink(true);
    picture.set_hexpand(true);
    picture.set_vexpand(true);

    let scroller = ScrolledWindow::builder()
        .hexpand(true)
        .vexpand(true)
        .child(&picture)
        .build();
    let status = Label::new(Some("Open an image to view"));
    status.add_css_class("kanso-muted");
    status.set_margin_top(6);
    status.set_margin_bottom(6);

    vbox.append(&scroller);
    vbox.append(&status);
    window.set_child(Some(&vbox));

    let current_path: Rc<RefCell<Option<PathBuf>>> = Rc::new(RefCell::new(None));
    let scale_pct: Rc<RefCell<f64>> = Rc::new(RefCell::new(1.0));

    let load_image: Rc<dyn Fn(PathBuf)> = {
        let picture = picture.clone();
        let status = status.clone();
        let window = window.clone();
        let current_path = current_path.clone();
        let scale_pct = scale_pct.clone();
        Rc::new(move |p: PathBuf| {
            let file = gio::File::for_path(&p);
            picture.set_file(Some(&file));
            *scale_pct.borrow_mut() = 1.0;
            picture.set_size_request(-1, -1);
            let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("Image");
            let kb = std::fs::metadata(&p).map(|m| m.len() / 1024).unwrap_or(0);
            window.set_title(Some(&format!("{name} — Kanso Image Viewer")));
            status.set_text(&format!("{}  ({} KB)", p.display(), kb));
            *current_path.borrow_mut() = Some(p);
        })
    };

    if let Some(p) = initial {
        if p.exists() {
            load_image(p);
        }
    }

    {
        let window_ref = window.clone();
        let load_image = load_image.clone();
        open_btn.connect_clicked(move |_| {
            let dlg = FileDialog::builder().title("Open Image").build();
            let load_image = load_image.clone();
            dlg.open(Some(&window_ref), None::<&gio::Cancellable>, move |res| {
                if let Ok(file) = res {
                    if let Some(path) = file.path() {
                        load_image(path);
                    }
                }
            });
        });
    }

    {
        let current_path = current_path.clone();
        let load_image = load_image.clone();
        prev_btn.connect_clicked(move |_| {
            let cur = current_path.borrow().clone();
            if let Some(p) = cur {
                let imgs = folder_images(&p);
                if let Some(idx) = imgs.iter().position(|x| x == &p) {
                    let prev_idx = if idx == 0 { imgs.len() - 1 } else { idx - 1 };
                    load_image(imgs[prev_idx].clone());
                }
            }
        });
    }

    {
        let current_path = current_path.clone();
        let load_image = load_image.clone();
        next_btn.connect_clicked(move |_| {
            let cur = current_path.borrow().clone();
            if let Some(p) = cur {
                let imgs = folder_images(&p);
                if let Some(idx) = imgs.iter().position(|x| x == &p) {
                    let next_idx = (idx + 1) % imgs.len();
                    load_image(imgs[next_idx].clone());
                }
            }
        });
    }

    {
        let picture = picture.clone();
        let scale_pct = scale_pct.clone();
        zoom_in.connect_clicked(move |_| {
            let mut s = scale_pct.borrow_mut();
            *s = (*s * 1.25).min(4.0);
            picture.set_size_request((860.0 * *s) as i32, (560.0 * *s) as i32);
        });
    }
    {
        let picture = picture.clone();
        let scale_pct = scale_pct.clone();
        zoom_out.connect_clicked(move |_| {
            let mut s = scale_pct.borrow_mut();
            *s = (*s / 1.25).max(0.25);
            if (*s - 1.0).abs() < 0.05 {
                picture.set_size_request(-1, -1);
            } else {
                picture.set_size_request((860.0 * *s) as i32, (560.0 * *s) as i32);
            }
        });
    }

    {
        let current_path = current_path.clone();
        let status = status.clone();
        wall_btn.connect_clicked(move |_| {
            if let Some(p) = current_path.borrow().clone() {
                let home = std::env::var("HOME").unwrap_or_default();
                let cfg_path = format!("{home}/.config/illogical-impulse/config.json");
                let _ = Command::new("python3")
                    .args([
                        "-c",
                        &format!(
                            "import json; p={cfg_path:?}; d=json.load(open(p)); d.setdefault('background',{{}})['wallpaperPath']={:?}; json.dump(d,open(p,'w'),indent=4)",
                            p.display().to_string()
                        ),
                    ])
                    .status();
                status.set_text(&format!("Wallpaper updated to {}", p.display()));
            }
        });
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
    app.run_with_args(&["kanso-viewer"]).into()
}
