//! Floating-first & snap/quarter-tiling engine for Hyprland (Kanso DE).

use crate::hypr;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::io::{BufRead, BufReader};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;

const GAP_OUT: i32 = 10;
const GAP_IN: i32 = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct WindowState {
    #[serde(default)]
    snap: String,
    floating_rect: Option<Rect>,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct TilerState {
    #[serde(default)]
    windows: HashMap<String, WindowState>,
}

#[derive(Debug, Deserialize)]
struct HyprMonitor {
    id: i64,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    #[serde(default = "default_scale")]
    scale: f64,
    #[serde(default)]
    transform: i32,
    #[serde(default)]
    reserved: [i32; 4],
    #[serde(default)]
    focused: bool,
    #[serde(rename = "activeWorkspace", default)]
    active_workspace: HyprWorkspace,
}

fn default_scale() -> f64 {
    1.0
}

#[derive(Debug, Default, Deserialize)]
struct HyprWorkspace {
    #[serde(default)]
    id: i64,
}

#[derive(Debug, Deserialize)]
struct HyprWindow {
    #[serde(default)]
    address: String,
    #[serde(default)]
    monitor: i64,
    #[serde(default)]
    floating: bool,
    #[serde(default)]
    mapped: bool,
    #[serde(default)]
    hidden: bool,
    #[serde(default)]
    fullscreen: i32,
    #[serde(rename = "focusHistoryID", default)]
    focus_history_id: i32,
    #[serde(default)]
    class: String,
    #[serde(rename = "initialClass", default)]
    initial_class: String,
    #[serde(default)]
    workspace: HyprWorkspace,
    #[serde(default)]
    at: [i32; 2],
    #[serde(default)]
    size: [i32; 2],
}

fn state_file_path() -> PathBuf {
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(runtime).join("kanso-tiler-state.json")
}

fn load_state() -> TilerState {
    std::fs::read_to_string(state_file_path())
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default()
}

fn save_state(state: &TilerState) {
    let path = state_file_path();
    let tmp = path.with_extension("tmp");
    if let Ok(json) = serde_json::to_string(state) {
        if std::fs::write(&tmp, json).is_ok() {
            let _ = std::fs::rename(tmp, path);
        }
    }
}

pub fn compute_workarea(mon: &HyprMonitor, gap_out: i32) -> Rect {
    let scale = if mon.scale > 0.0 { mon.scale } else { 1.0 };
    let (raw_w, raw_h) = if matches!(mon.transform, 1 | 3 | 5 | 7) {
        (mon.height, mon.width)
    } else {
        (mon.width, mon.height)
    };
    let logical_w = (raw_w as f64 / scale).round() as i32;
    let logical_h = (raw_h as f64 / scale).round() as i32;
    let [res_l, res_t, res_r, res_b] = mon.reserved;
    // Account for hyprbars titlebar (28px above client y) and Dash visual margin.
    let bar_h = 28;
    let dash_pad = if res_b > 0 { 12 } else { 0 };

    Rect {
        x: mon.x + res_l + gap_out,
        y: mon.y + res_t + gap_out + bar_h,
        w: (logical_w - res_l - res_r - 2 * gap_out).max(200),
        h: (logical_h - res_t - res_b - 2 * gap_out - bar_h - dash_pad).max(200),
    }
}

pub fn compute_snap_rect(wa: Rect, target: &str, gap_in: i32) -> Option<Rect> {
    let half_w = (wa.w - gap_in) / 2;
    let right_x = wa.x + half_w + gap_in;
    let right_w = wa.w - half_w - gap_in;

    let half_h = (wa.h - gap_in) / 2;
    let bottom_y = wa.y + half_h + gap_in;
    let bottom_h = wa.h - half_h - gap_in;

    let w65 = ((wa.w - gap_in) as f64 * 0.65).round() as i32;
    let r35_x = wa.x + w65 + gap_in;
    let r35_w = wa.w - w65 - gap_in;

    Some(match target {
        "left" => Rect { x: wa.x, y: wa.y, w: half_w, h: wa.h },
        "right" => Rect { x: right_x, y: wa.y, w: right_w, h: wa.h },
        "left-65" => Rect { x: wa.x, y: wa.y, w: w65, h: wa.h },
        "right-35" => Rect { x: r35_x, y: wa.y, w: r35_w, h: wa.h },
        "maximized" => wa,
        "top-left" => Rect { x: wa.x, y: wa.y, w: half_w, h: half_h },
        "top-right" => Rect { x: right_x, y: wa.y, w: right_w, h: half_h },
        "bottom-left" => Rect { x: wa.x, y: bottom_y, w: half_w, h: bottom_h },
        "bottom-right" => Rect { x: right_x, y: bottom_y, w: right_w, h: bottom_h },
        _ => return None,
    })
}

pub fn next_snap_action(current_snap: &str, direction: &str) -> &'static str {
    match direction {
        "down" => {
            if !current_snap.is_empty() && current_snap != "floating" {
                "floating"
            } else {
                "noop"
            }
        }
        "up" => "maximized",
        "left" => {
            if current_snap == "right" {
                "floating"
            } else {
                "left"
            }
        }
        "right" => {
            if current_snap == "left" {
                "floating"
            } else {
                "right"
            }
        }
        "left-65" => "left-65",
        "right-35" => "right-35",
        "top-left" => "top-left",
        "top-right" => "top-right",
        "bottom-left" => "bottom-left",
        "bottom-right" => "bottom-right",
        _ => "noop",
    }
}

fn active_window_and_monitor() -> Option<(HyprWindow, HyprMonitor)> {
    let win: HyprWindow = hypr::ipc_json("activewindow")?;
    if win.address.is_empty() {
        return None;
    }
    let monitors: Vec<HyprMonitor> = hypr::ipc_json("monitors")?;
    let mon = monitors
        .into_iter()
        .find(|m| m.id == win.monitor)
        .or_else(|| {
            hypr::ipc_json::<Vec<HyprMonitor>>("monitors")?
                .into_iter()
                .find(|m| m.focused)
        })?;
    Some((win, mon))
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WindowBehaviorConfig {
    #[serde(default = "default_focus_mode")]
    pub focus_mode: String,
    #[serde(default = "default_auto_raise")]
    pub auto_raise: bool,
}

fn default_focus_mode() -> String {
    "click".to_string()
}

fn default_auto_raise() -> bool {
    true
}

impl Default for WindowBehaviorConfig {
    fn default() -> Self {
        Self {
            focus_mode: default_focus_mode(),
            auto_raise: default_auto_raise(),
        }
    }
}

fn behavior_config_path() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(home).join(".config/kanso/window_behavior.json")
}

fn load_behavior_config() -> WindowBehaviorConfig {
    std::fs::read_to_string(behavior_config_path())
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default()
}

fn save_behavior_config(cfg: &WindowBehaviorConfig) {
    let path = behavior_config_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("tmp");
    if let Ok(json) = serde_json::to_string_pretty(cfg) {
        if std::fs::write(&tmp, json).is_ok() {
            let _ = std::fs::rename(tmp, path);
        }
    }
}

fn apply_focus_config(cfg: &WindowBehaviorConfig) {
    let (follow_mouse, mouse_refocus) = if cfg.focus_mode == "hover" {
        (1, true)
    } else {
        (0, false)
    };
    let expr = format!(
        "eval hl.config({{ input = {{ follow_mouse = {follow_mouse}, mouse_refocus = {mouse_refocus}, float_switch_override_focus = 0 }}, misc = {{ focus_on_activate = true, on_focus_under_fullscreen = 2 }} }})"
    );
    let _ = hypr::ipc_raw(&expr);
    let _ = hypr::ipc_raw(
        "eval hl.window_rule({ name = 'kanso-no-hypr-maximize', match = { class = '.*' }, suppress_event = 'maximize' })",
    );
    let _ = hypr::ipc_raw(
        "eval if not _G._kanso_micmute_bound then _G._kanso_micmute_bound = true; hl.bind('XF86AudioMicMute', hl.dsp.exec_cmd('/home/lex/.local/bin/kanso-mic-mute'), { locked = true }); end",
    );
}

fn demote_hypr_maximize(win: &HyprWindow) -> bool {
    if !win.mapped || win.fullscreen != 1 || win.address.is_empty() || win.workspace.id <= 0 {
        return false;
    }
    let Some(monitors) = hypr::ipc_json::<Vec<HyprMonitor>>("monitors") else {
        return false;
    };
    let Some(mon) = monitors
        .into_iter()
        .find(|m| m.id == win.monitor)
        .or_else(|| {
            hypr::ipc_json::<Vec<HyprMonitor>>("monitors")?
                .into_iter()
                .find(|m| m.focused)
        })
    else {
        return false;
    };
    let wa = compute_workarea(&mon, GAP_OUT);
    hypr::dispatch(&format!(
        "hl.dsp.window.fullscreen_state({{ internal = 0, client = 0, window = 'address:{}' }})",
        win.address
    ));
    apply_rect_for_window(&win.address, wa, !win.floating);
    let mut state = load_state();
    let mut win_state = state.windows.remove(&win.address).unwrap_or_default();
    if win_state.floating_rect.is_none() {
        win_state.floating_rect = Some(Rect {
            x: wa.x + (wa.w - (wa.w as f64 * 0.72) as i32) / 2,
            y: wa.y + (wa.h - (wa.h as f64 * 0.72) as i32) / 2,
            w: (wa.w as f64 * 0.72) as i32,
            h: (wa.h as f64 * 0.72) as i32,
        });
    }
    win_state.snap = "maximized".into();
    state.windows.insert(win.address.clone(), win_state);
    save_state(&state);
    true
}

fn demote_all_hypr_maximized() {
    if let Some(clients) = hypr::ipc_json::<Vec<HyprWindow>>("clients") {
        for c in clients {
            if c.mapped && c.fullscreen == 1 && c.workspace.id > 0 {
                let _ = demote_hypr_maximize(&c);
            }
        }
    }
}

fn raise_window(addr: &str) {
    hypr::dispatch(&format!(
        "hl.dsp.window.alter_zorder({{ mode = 'top', window = 'address:{}' }})",
        addr
    ));
    hypr::dispatch("hl.dsp.window.bring_to_top()");
}

fn set_focus(args: &[String]) {
    let mut cfg = load_behavior_config();
    if let Some(mode) = args.first() {
        cfg.focus_mode = if mode == "hover" { "hover".into() } else { "click".into() };
    }
    if let Some(raise) = args.get(1) {
        cfg.auto_raise = matches!(raise.as_str(), "true" | "1" | "yes" | "on");
    }
    save_behavior_config(&cfg);
    apply_focus_config(&cfg);
    if let Ok(json) = serde_json::to_string(&cfg) {
        println!("{json}");
    }
}

fn get_focus() {
    let cfg = load_behavior_config();
    if let Ok(json) = serde_json::to_string(&cfg) {
        println!("{json}");
    }
}

fn apply_rect(rect: Rect, ensure_floating: bool) {
    if ensure_floating {
        hypr::dispatch("hl.dsp.window.float({ action = 'set' })");
    }
    hypr::dispatch(&format!("hl.dsp.window.resize({{ x = {}, y = {} }})", rect.w, rect.h));
    hypr::dispatch(&format!("hl.dsp.window.move({{ x = {}, y = {} }})", rect.x, rect.y));
}

fn apply_rect_for_window(addr: &str, rect: Rect, needs_float: bool) {
    if needs_float {
        hypr::dispatch(&format!(
            "hl.dsp.window.float({{ action = 'set', window = 'address:{addr}' }})"
        ));
    }
    hypr::dispatch(&format!(
        "hl.dsp.window.resize({{ x = {}, y = {}, window = 'address:{addr}' }})",
        rect.w, rect.h
    ));
    hypr::dispatch(&format!(
        "hl.dsp.window.move({{ x = {}, y = {}, window = 'address:{addr}' }})",
        rect.x, rect.y
    ));
}

/// Classify applications by layout width needs:
/// 3 = wide/panel-heavy apps (Krita, Photoshop, IDEs, CAD, Video)
/// 1 = compact companion apps (Terminals, Chat, Settings, Calculators)
/// 2 = balanced standard apps (Browsers, File Managers)
pub fn app_priority(class: &str) -> u8 {
    let c = class.to_lowercase();
    const WIDE: &[&str] = &[
        "krita", "gimp", "photoshop", "affinity", "inkscape", "blender",
        "obs", "kdenlive", "resolve", "davinci", "packettracer", "code",
        "codium", "antigravity", "jetbrains", "android-studio", "libreoffice",
        "steam", "virt-manager", "virtualbox", "boxes", "godot", "unity",
    ];
    const COMPACT: &[&str] = &[
        "ghostty", "kitty", "alacritty", "foot", "wezterm", "calculator",
        "editor", "settings", "vesktop", "veskdora", "discord", "telegram",
        "signal", "spotify", "systemmonitor",
    ];
    if WIDE.iter().any(|k| c.contains(k)) {
        3
    } else if COMPACT.iter().any(|k| c.contains(k)) {
        1
    } else {
        2
    }
}

/// Optimal left-pane fraction (0.35..0.65) when two windows are paired side-by-side.
pub fn smart_split_left_fraction(left_class: &str, right_class: &str) -> f64 {
    match (app_priority(left_class), app_priority(right_class)) {
        (3, 1) => 0.65,
        (3, 2) => 0.60,
        (2, 1) => 0.58,
        (1, 3) => 0.35,
        (2, 3) => 0.40,
        (1, 2) => 0.42,
        _ => 0.50,
    }
}

fn win_class_name(w: &HyprWindow) -> &str {
    if !w.class.is_empty() {
        &w.class
    } else {
        &w.initial_class
    }
}

fn find_opposite_snapped(win: &HyprWindow, target_side: &str, state: &TilerState) -> Option<HyprWindow> {
    let want_right = matches!(target_side, "left" | "left-65");
    let want_left = matches!(target_side, "right" | "right-35");
    if !want_right && !want_left {
        return None;
    }
    let clients = hypr::ipc_json::<Vec<HyprWindow>>("clients")?;
    clients.into_iter().find(|c| {
        if c.address == win.address
            || !c.mapped
            || c.hidden
            || c.monitor != win.monitor
            || c.workspace.id != win.workspace.id
        {
            return false;
        }
        let snap = state.windows.get(&c.address).map(|s| s.snap.as_str()).unwrap_or("");
        if !c.floating {
            return true;
        }
        if want_right {
            matches!(snap, "right" | "right-35")
        } else {
            matches!(snap, "left" | "left-65")
        }
    })
}

pub fn snap(direction: &str) {
    let Some((win, mon)) = active_window_and_monitor() else {
        return;
    };
    let mut state = load_state();
    let mut win_state = state.windows.remove(&win.address).unwrap_or_default();
    let current_snap = if win.floating {
        if win_state.snap.is_empty() {
            "floating".to_string()
        } else {
            win_state.snap.clone()
        }
    } else {
        "tiled".to_string()
    };

    let action = next_snap_action(&current_snap, direction);
    if action == "noop" {
        return;
    }

    let wa = compute_workarea(&mon, GAP_OUT);
    if action == "floating" {
        let rect = win_state.floating_rect.unwrap_or_else(|| {
            let w = (wa.w as f64 * 0.72) as i32;
            let h = (wa.h as f64 * 0.72) as i32;
            Rect {
                x: wa.x + (wa.w - w) / 2,
                y: wa.y + (wa.h - h) / 2,
                w,
                h,
            }
        });
        apply_rect(rect, !win.floating);
        win_state.snap = "floating".into();
        state.windows.insert(win.address, win_state);
        save_state(&state);
        return;
    }

    if win.floating && current_snap == "floating" {
        win_state.floating_rect = Some(Rect {
            x: win.at[0],
            y: win.at[1],
            w: win.size[0],
            h: win.size[1],
        });
    }

    if let Some(companion) = find_opposite_snapped(&win, action, &state) {
        let want_left = matches!(action, "left" | "left-65");
        let (left_cls, right_cls) = if want_left {
            (win_class_name(&win), win_class_name(&companion))
        } else {
            (win_class_name(&companion), win_class_name(&win))
        };
        let left_frac = smart_split_left_fraction(left_cls, right_cls);
        let left_w = ((wa.w - GAP_IN) as f64 * left_frac).round() as i32;
        let left_rect = Rect {
            x: wa.x,
            y: wa.y,
            w: left_w,
            h: wa.h,
        };
        let right_rect = Rect {
            x: wa.x + left_w + GAP_IN,
            y: wa.y,
            w: wa.w - left_w - GAP_IN,
            h: wa.h,
        };
        let (win_rect, comp_rect) = if want_left {
            (left_rect, right_rect)
        } else {
            (right_rect, left_rect)
        };
        apply_rect_for_window(&companion.address, comp_rect, !companion.floating);
        apply_rect(win_rect, !win.floating);
        raise_window(&win.address);
        win_state.snap = action.into();
        state.windows.insert(win.address, win_state);
        save_state(&state);
    } else if let Some(target_rect) = compute_snap_rect(wa, action, GAP_IN) {
        apply_rect(target_rect, !win.floating);
        win_state.snap = action.into();
        state.windows.insert(win.address, win_state);
        save_state(&state);
    }
}

pub fn toggle_maximize() {
    let Some((win, _)) = active_window_and_monitor() else {
        return;
    };
    let state = load_state();
    let is_max = state
        .windows
        .get(&win.address)
        .map(|w| w.snap == "maximized")
        .unwrap_or(false);
    snap(if is_max { "down" } else { "up" });
}

pub fn center() {
    let Some((win, mon)) = active_window_and_monitor() else {
        return;
    };
    let wa = compute_workarea(&mon, GAP_OUT);
    let w = win.size[0].min(wa.w).max(200);
    let h = win.size[1].min(wa.h).max(200);
    let rect = Rect {
        x: wa.x + (wa.w - w) / 2,
        y: wa.y + (wa.h - h) / 2,
        w,
        h,
    };
    apply_rect(rect, !win.floating);
    let mut state = load_state();
    state.windows.insert(
        win.address,
        WindowState {
            snap: "floating".into(),
            floating_rect: Some(rect),
        },
    );
    save_state(&state);
}

pub fn toggle_tile() {
    let Some((win, _)) = active_window_and_monitor() else {
        return;
    };
    hypr::dispatch("hl.dsp.window.float({ action = 'toggle' })");
    let mut state = load_state();
    state.windows.remove(&win.address);
    save_state(&state);
}

#[derive(Debug, Deserialize)]
struct CursorPos {
    x: i32,
    y: i32,
}

/// Snap the active window if the cursor was released at a screen edge (Kanso-style).
pub fn snap_edge() {
    let Some(pos) = hypr::ipc_json::<CursorPos>("cursorpos") else {
        return;
    };
    let Some((win, mon)) = active_window_and_monitor() else {
        return;
    };
    if !win.floating {
        return;
    }
    let scale = if mon.scale > 0.0 { mon.scale } else { 1.0 };
    let logical_w = (mon.width as f64 / scale).round() as i32;
    let res_top = mon.reserved[1];
    let margin = 14;

    if pos.x <= mon.x + margin {
        snap("left");
    } else if pos.x >= mon.x + logical_w - margin {
        snap("right");
    } else if pos.y <= mon.y + res_top + margin {
        snap("up");
    }
}

/// Minimize window under cursor (including its Hyprbars titlebar) or active window to `special:minimized`.
pub fn minimize() {
    let target = (|| -> Option<HyprWindow> {
        let pos = hypr::ipc_json::<CursorPos>("cursorpos");
        let clients = hypr::ipc_json::<Vec<HyprWindow>>("clients")?;
        let monitors = hypr::ipc_json::<Vec<HyprMonitor>>("monitors")?;
        let active_ws_id = monitors
            .iter()
            .find(|m| m.focused)
            .map(|m| m.active_workspace.id)
            .unwrap_or(-1);

        if let Some(p) = pos {
            let mut candidates: Vec<HyprWindow> = clients
                .into_iter()
                .filter(|c| {
                    c.mapped
                        && !c.hidden
                        && (active_ws_id <= 0 || c.workspace.id == active_ws_id)
                        && p.x >= c.at[0]
                        && p.x <= c.at[0] + c.size[0]
                        && p.y >= c.at[1] - 34
                        && p.y <= c.at[1] + 4
                })
                .collect();
            candidates.sort_by_key(|c| (!c.floating, c.focus_history_id));
            if let Some(hit) = candidates.into_iter().next() {
                return Some(hit);
            }
        }
        None
    })()
    .or_else(|| active_window_and_monitor().map(|(w, _)| w));

    let Some(win) = target else {
        return;
    };

    if win.fullscreen != 0 {
        hypr::dispatch(&format!(
            "hl.dsp.focus({{ window = 'address:{}' }})",
            win.address
        ));
        hypr::dispatch("hl.dsp.window.fullscreen({ mode = 'none' })");
    }

    hypr::dispatch(&format!(
        "hl.dsp.window.move({{ workspace = 'special:minimized', follow = false, window = 'address:{}' }})",
        win.address
    ));
}

fn preview_file_path() -> PathBuf {
    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(runtime).join("kanso-snap-preview.json")
}

fn write_snap_preview(zone: &str, rect: Option<Rect>) {
    let path = preview_file_path();
    let payload = match rect {
        Some(r) => format!(
            "{{\"zone\":\"{}\",\"x\":{},\"y\":{},\"w\":{},\"h\":{}}}",
            zone, r.x, r.y, r.w, r.h
        ),
        None => "{\"zone\":\"none\",\"x\":0,\"y\":0,\"w\":0,\"h\":0}".to_string(),
    };
    let tmp = path.with_extension("json.tmp");
    if std::fs::write(&tmp, payload).is_ok() {
        let _ = std::fs::rename(tmp, path);
    }
}

fn detect_edge_zone(pos: &CursorPos, mon: &HyprMonitor) -> Option<&'static str> {
    let scale = if mon.scale > 0.0 { mon.scale } else { 1.0 };
    let logical_w = (mon.width as f64 / scale).round() as i32;
    let logical_h = (mon.height as f64 / scale).round() as i32;
    let res_top = mon.reserved[1];
    let margin = 24;
    let corner_h = 90;

    if pos.x <= mon.x + margin {
        if pos.y <= mon.y + res_top + corner_h {
            Some("top-left")
        } else if pos.y >= mon.y + logical_h - corner_h {
            Some("bottom-left")
        } else {
            Some("left")
        }
    } else if pos.x >= mon.x + logical_w - margin {
        if pos.y <= mon.y + res_top + corner_h {
            Some("top-right")
        } else if pos.y >= mon.y + logical_h - corner_h {
            Some("bottom-right")
        } else {
            Some("right")
        }
    } else if pos.y <= mon.y + res_top + margin {
        Some("maximized")
    } else {
        None
    }
}

fn open_evdev_devices() -> Vec<std::fs::File> {
    let mut devs = Vec::new();
    let Ok(entries) = std::fs::read_dir("/dev/input") else {
        return devs;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        if !name.to_string_lossy().starts_with("event") {
            continue;
        }
        if let Ok(file) = std::fs::File::open(entry.path()) {
            devs.push(file);
        }
    }
    devs
}

fn is_left_button_pressed(devs: &[std::fs::File]) -> Option<bool> {
    use std::os::unix::io::AsRawFd;
    // EVIOCGKEY(96): _IOR('E', 0x18, 96) = 0x80604518
    const EVIOCGKEY_96: libc::c_ulong = 0x8060_4518;
    const BTN_LEFT: usize = 0x110;
    if devs.is_empty() {
        return None;
    }
    let mut polled = false;
    for file in devs {
        let mut buf = [0u8; 96];
        let ret = unsafe { libc::ioctl(file.as_raw_fd(), EVIOCGKEY_96 as _, buf.as_mut_ptr()) };
        if ret >= 0 {
            polled = true;
            if (buf[BTN_LEFT / 8] & (1 << (BTN_LEFT % 8))) != 0 {
                return Some(true);
            }
        }
    }
    if polled { Some(false) } else { None }
}

pub fn run_daemon() {
    // Wait up to 20s for Hyprland IPC socket during session boot
    for _ in 0..80 {
        if hypr::socket_path(".socket.sock").is_some() {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(250));
    }

    // Apply persisted window focus & stacking behavior live on Hyprland 0.57+
    apply_focus_config(&load_behavior_config());
    demote_all_hypr_maximized();

    std::thread::spawn(|| {
        loop {
            if let Some(sock_path) = hypr::socket_path(".socket2.sock") {
                if let Ok(stream) = UnixStream::connect(sock_path) {
                    apply_focus_config(&load_behavior_config());
                    demote_all_hypr_maximized();
                    let reader = BufReader::new(stream);
                    for line in reader.lines().map_while(Result::ok) {
                        if let Some(raw) = line.strip_prefix("closewindow>>") {
                            let raw = raw.trim();
                            let addr = if raw.starts_with("0x") {
                                raw.to_string()
                            } else {
                                format!("0x{raw}")
                            };
                            let mut state = load_state();
                            if state.windows.remove(&addr).is_some() {
                                save_state(&state);
                            }
                        } else if let Some(raw) = line.strip_prefix("fullscreen>>") {
                            if raw.trim() == "1" {
                                if let Some(win) = hypr::ipc_json::<HyprWindow>("activewindow") {
                                    if win.fullscreen == 1 && demote_hypr_maximize(&win) {
                                        raise_window(&win.address);
                                    }
                                }
                            }
                        } else if let Some(raw) = line.strip_prefix("activewindowv2>>") {
                            let raw = raw.trim();
                            if !raw.is_empty() && raw != "0" {
                                let addr = if raw.starts_with("0x") {
                                    raw.to_string()
                                } else {
                                    format!("0x{raw}")
                                };
                                if let Some(win) = hypr::ipc_json::<HyprWindow>("activewindow") {
                                    if win.mapped && win.workspace.id > 0 {
                                        let auto_raise = load_behavior_config().auto_raise;
                                        if win.fullscreen == 1 {
                                            let _ = demote_hypr_maximize(&win);
                                            if auto_raise {
                                                raise_window(&addr);
                                            }
                                        } else if win.floating && win.fullscreen == 0 && auto_raise {
                                            raise_window(&addr);
                                        }
                                    }
                                }
                            }
                        } else if let Some(raw) = line.strip_prefix("openwindow>>") {
                            if let Some((addr_raw, _)) = raw.split_once(',') {
                                let addr = if addr_raw.starts_with("0x") {
                                    addr_raw.trim().to_string()
                                } else {
                                    format!("0x{}", addr_raw.trim())
                                };
                                if !addr.is_empty() && addr != "0x" {
                                    hypr::dispatch(&format!(
                                        "hl.dsp.focus({{ window = 'address:{}' }})",
                                        addr
                                    ));
                                    raise_window(&addr);
                                    if let Some(win) = hypr::ipc_json::<HyprWindow>("activewindow") {
                                        if win.address == addr && win.fullscreen == 1 {
                                            let _ = demote_hypr_maximize(&win);
                                            raise_window(&addr);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(500));
        }
    });

    write_snap_preview("none", None);
    let evdev_devs = open_evdev_devices();

    let mut prev_addr = String::new();
    let mut prev_at = [0i32; 2];
    let mut prev_size = [0i32; 2];
    let mut dragging = false;
    let mut last_move = std::time::Instant::now();
    let mut active_zone: Option<&'static str> = None;
    let mut last_self_snap = std::time::Instant::now() - std::time::Duration::from_secs(10);

    loop {
        std::thread::sleep(std::time::Duration::from_millis(45));
        if last_self_snap.elapsed() < std::time::Duration::from_millis(450) {
            if let Some((win, _)) = active_window_and_monitor() {
                prev_addr = win.address;
                prev_at = win.at;
                prev_size = win.size;
            }
            continue;
        }

        let Some((win, mon)) = active_window_and_monitor() else {
            if dragging {
                dragging = false;
                active_zone = None;
                write_snap_preview("none", None);
            }
            continue;
        };

        if win.address != prev_addr {
            prev_addr = win.address.clone();
            prev_at = win.at;
            prev_size = win.size;
            if dragging {
                dragging = false;
                active_zone = None;
                write_snap_preview("none", None);
            }
            continue;
        }

        let moved = (win.at[0] - prev_at[0]).abs() >= 3 || (win.at[1] - prev_at[1]).abs() >= 3;
        let same_size = (win.size[0] - prev_size[0]).abs() <= 2 && (win.size[1] - prev_size[1]).abs() <= 2;

        if win.floating && win.mapped && !win.hidden && win.fullscreen == 0 && moved && same_size {
            dragging = true;
            last_move = std::time::Instant::now();
            prev_at = win.at;
        } else {
            prev_at = win.at;
            prev_size = win.size;
        }

        if !dragging && win.floating && win.mapped && !win.hidden && win.fullscreen == 0 {
            let min_y = mon.y + mon.reserved[1] + 28 + 4;
            if win.at[1] < min_y {
                hypr::dispatch(&format!(
                    "hl.dsp.window.move({{ x = {}, y = {} }})",
                    win.at[0], min_y
                ));
                prev_at = [win.at[0], min_y];
                last_self_snap = std::time::Instant::now();
                continue;
            }
        }

        if dragging {
            let btn_down = is_left_button_pressed(&evdev_devs);
            if let Some(pos) = hypr::ipc_json::<CursorPos>("cursorpos") {
                let next_zone = detect_edge_zone(&pos, &mon);
                if next_zone != active_zone {
                    active_zone = next_zone;
                    if let Some(z) = next_zone {
                        let wa = compute_workarea(&mon, GAP_OUT);
                        let rect = if z == "left" || z == "right" {
                            let state = load_state();
                            if let Some(comp) = find_opposite_snapped(&win, z, &state) {
                                let (lc, rc) = if z == "left" {
                                    (win_class_name(&win), win_class_name(&comp))
                                } else {
                                    (win_class_name(&comp), win_class_name(&win))
                                };
                                let lf = smart_split_left_fraction(lc, rc);
                                let lw = ((wa.w - GAP_IN) as f64 * lf).round() as i32;
                                if z == "left" {
                                    Some(Rect { x: wa.x, y: wa.y, w: lw, h: wa.h })
                                } else {
                                    Some(Rect { x: wa.x + lw + GAP_IN, y: wa.y, w: wa.w - lw - GAP_IN, h: wa.h })
                                }
                            } else {
                                compute_snap_rect(wa, z, GAP_IN)
                            }
                        } else {
                            compute_snap_rect(wa, z, GAP_IN)
                        };
                        write_snap_preview(z, rect);
                    } else {
                        write_snap_preview("none", None);
                    }
                }
            }

            let released = match btn_down {
                Some(false) => true,
                Some(true) => false,
                None => last_move.elapsed() >= std::time::Duration::from_millis(450),
            };
            if released {
                dragging = false;
                let drop_zone = active_zone.take();
                write_snap_preview("none", None);
                if let Some(z) = drop_zone {
                    if z == "maximized" {
                        snap("up");
                    } else {
                        snap(z);
                    }
                    last_self_snap = std::time::Instant::now();
                }
            }
        }
    }
}

pub fn cli(args: &[String]) -> i32 {
    match args.first().map(String::as_str) {
        Some("snap") if args.len() >= 2 => snap(&args[1]),
        Some("snap-edge") => snap_edge(),
        Some("minimize") => minimize(),
        Some("toggle-maximize") => toggle_maximize(),
        Some("center") => center(),
        Some("toggle-tile") => toggle_tile(),
        Some("set-focus") => set_focus(&args[1..]),
        Some("get-focus") => get_focus(),
        Some("daemon") => run_daemon(),
        _ => {
            eprintln!("Usage: kanso tiler <snap <dir>|snap-edge|minimize|toggle-maximize|center|toggle-tile|set-focus <click|hover> [bool]|get-focus|daemon>");
            return 1;
        }
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_workarea_scale_and_reserved() {
        let mon = HyprMonitor {
            id: 0,
            x: 0,
            y: 0,
            width: 3840,
            height: 2160,
            scale: 2.0,
            transform: 0,
            reserved: [0, 38, 0, 0],
            focused: true,
            active_workspace: HyprWorkspace::default(),
        };
        assert_eq!(compute_workarea(&mon, 10), Rect { x: 10, y: 76, w: 1900, h: 994 });
    }

    #[test]
    fn test_snap_halves_and_quarters() {
        let wa = Rect { x: 10, y: 48, w: 1900, h: 1022 };
        let l = compute_snap_rect(wa, "left", 8).unwrap();
        let r = compute_snap_rect(wa, "right", 8).unwrap();
        assert_eq!(l.w + 8 + r.w, wa.w);
        assert_eq!(l.h, wa.h);
        let tl = compute_snap_rect(wa, "top-left", 8).unwrap();
        let br = compute_snap_rect(wa, "bottom-right", 8).unwrap();
        assert_eq!(tl.h + 8 + br.h, wa.h);
    }

    #[test]
    fn test_kanso_transitions() {
        assert_eq!(next_snap_action("floating", "left"), "left");
        assert_eq!(next_snap_action("left", "right"), "floating");
        assert_eq!(next_snap_action("right", "left"), "floating");
        assert_eq!(next_snap_action("maximized", "down"), "floating");
        assert_eq!(next_snap_action("floating", "down"), "noop");
        assert_eq!(next_snap_action("floating", "up"), "maximized");
    }

    #[test]
    fn test_smart_app_priority_and_ratios() {
        assert_eq!(app_priority("org.kde.krita"), 3);
        assert_eq!(app_priority("com.mitchellh.ghostty"), 1);
        assert_eq!(app_priority("brave-browser"), 2);
        assert!((smart_split_left_fraction("org.kde.krita", "com.mitchellh.ghostty") - 0.65).abs() < 0.01);
        assert!((smart_split_left_fraction("com.mitchellh.ghostty", "org.kde.krita") - 0.35).abs() < 0.01);
        assert!((smart_split_left_fraction("org.kde.krita", "org.kde.krita") - 0.50).abs() < 0.01);
    }
}
