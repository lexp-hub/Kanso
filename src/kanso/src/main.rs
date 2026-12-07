//! Unified Rust binary for Kanso DE (`kanso`).
//!
//! Supports subcommands (`kanso dash|control|settings|files|editor|term|tiler`)
//! AND busybox-style argv[0] symlinks (`kanso-dash`, `kanso-files`, etc.).

mod apps_extra;
mod calc;
mod control;
mod dash;
mod editor;
mod files;
mod hypr;
mod monitor;
mod settings;
mod steam_theme;
mod term;
mod tiler;
mod ui;
mod viewer;

use std::path::Path;
use std::process::ExitCode;

pub fn attach_minimize_button(header: &gtk4::HeaderBar) {
    header.set_show_title_buttons(false);
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    let bin_name = args
        .first()
        .and_then(|s| Path::new(s).file_name())
        .and_then(|s| s.to_str())
        .unwrap_or("kanso");

    let code = match bin_name {
        "kanso-dash" => dash::run(),
        "kanso-control" => control::run(),
        "kanso-settings" => settings::run(),
        "kanso-files" => files::run(&args[1..]),
        "kanso-editor" => editor::run(&args[1..]),
        "kanso-term" => term::run(),
        "kanso-tiler" => tiler::cli(&args[1..]),
        "kanso-monitor" => monitor::run(),
        "kanso-calc" => calc::run(),
        "kanso-viewer" => viewer::run(&args[1..]),
        "kanso-disks" => apps_extra::run_disks(),
        "kanso-logs" => apps_extra::run_logs(),
        "kanso-software" | "kanso-packages" => apps_extra::run_software(),
        "kanso-docs" => apps_extra::run_docs(&args[1..]),
        "kanso-camera" => apps_extra::run_camera(),
        "kanso-boxes" => apps_extra::run_boxes(),
        "kanso-help" => apps_extra::run_help(),
        "kanso-reports" => apps_extra::run_reports(),
        "kanso-color" => apps_extra::run_color(),
        "kanso-steam-theme" => steam_theme::run(),
        _ => match args.get(1).map(String::as_str) {
            Some("dash") => dash::run(),
            Some("control") => control::run(),
            Some("settings") => settings::run(),
            Some("files") => files::run(&args[2..]),
            Some("editor") => editor::run(&args[2..]),
            Some("term") => term::run(),
            Some("tiler") => tiler::cli(&args[2..]),
            Some("monitor") => monitor::run(),
            Some("calc") => calc::run(),
            Some("viewer") => viewer::run(&args[2..]),
            Some("disks") => apps_extra::run_disks(),
            Some("logs") => apps_extra::run_logs(),
            Some("software") | Some("packages") => apps_extra::run_software(),
            Some("docs") => apps_extra::run_docs(&args[2..]),
            Some("camera") => apps_extra::run_camera(),
            Some("boxes") => apps_extra::run_boxes(),
            Some("help") => apps_extra::run_help(),
            Some("reports") => apps_extra::run_reports(),
            Some("color") => apps_extra::run_color(),
            Some("steam-theme") => steam_theme::run(),
            _ => {
                eprintln!(
                    "Usage: kanso <dash|control|settings|files|editor|term|monitor|calc|viewer|disks|logs|software|tweaks|docs|camera|boxes|help|reports|color|tiler <cmd>>"
                );
                1
            }
        },
    };

    ExitCode::from(code as u8)
}
