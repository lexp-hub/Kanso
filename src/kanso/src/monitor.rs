//! Native Rust + GTK4 System Monitor for Kanso DE (`kanso-monitor`).
//!
//! Classic 3-tab StackSwitcher layout (Processes | Resources | File Systems)
//! matching the Catggrey / GTK4 design language of the rest of the desktop.

use crate::ui;
use gtk4::cairo;
use gtk4::glib;
use gtk4::prelude::*;
use gtk4::{
    Application, Box as GtkBox, Button, DrawingArea, EventControllerMotion, Label, ListBox,
    ListBoxRow, Orientation, ProgressBar, Revealer, RevealerTransitionType, ScrolledWindow,
    SearchEntry, SelectionMode, Stack, StackSwitcher,
};
use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::fs;
use std::rc::Rc;

const APP_ID: &str = "org.kansode.monitor";
const HISTORY_LEN: usize = 60;

#[derive(Clone, Default)]
struct CpuSnapshot {
    total: u64,
    idle: u64,
}

#[derive(Clone, Default)]
struct NetSnapshot {
    rx_bytes: u64,
    tx_bytes: u64,
}

struct ProcEntry {
    pid: i32,
    name: String,
    state: char,
    rss_mb: f64,
    cpu_pct: f64,
}

struct FsEntry {
    device: String,
    mount: String,
    fstype: String,
    used_gb: f64,
    total_gb: f64,
    avail_gb: f64,
}

fn read_cpu() -> CpuSnapshot {
    let Ok(txt) = fs::read_to_string("/proc/stat") else {
        return CpuSnapshot::default();
    };
    let Some(first) = txt.lines().next() else {
        return CpuSnapshot::default();
    };
    let nums: Vec<u64> = first
        .split_whitespace()
        .skip(1)
        .filter_map(|s| s.parse().ok())
        .collect();
    if nums.len() < 4 {
        return CpuSnapshot::default();
    }
    CpuSnapshot {
        total: nums.iter().sum(),
        idle: nums[3] + nums.get(4).copied().unwrap_or(0),
    }
}

fn read_mem() -> (f64, f64, f64, f64) {
    let Ok(txt) = fs::read_to_string("/proc/meminfo") else {
        return (0.0, 1.0, 0.0, 0.0);
    };
    let mut map = HashMap::new();
    for line in txt.lines() {
        if let Some((k, rest)) = line.split_once(':') {
            if let Some(v) = rest.split_whitespace().next().and_then(|s| s.parse::<u64>().ok()) {
                map.insert(k.trim(), v);
            }
        }
    }
    let mt = (*map.get("MemTotal").unwrap_or(&1) as f64 / 1_048_576.0).max(0.1);
    let ma = *map.get("MemAvailable").unwrap_or(&0) as f64 / 1_048_576.0;
    let st = *map.get("SwapTotal").unwrap_or(&0) as f64 / 1_048_576.0;
    let sf = *map.get("SwapFree").unwrap_or(&0) as f64 / 1_048_576.0;
    ((mt - ma).max(0.0), mt, (st - sf).max(0.0), st)
}

fn read_net() -> NetSnapshot {
    let Ok(txt) = fs::read_to_string("/proc/net/dev") else {
        return NetSnapshot::default();
    };
    let (mut rx, mut tx) = (0u64, 0u64);
    for line in txt.lines().skip(2) {
        let Some((iface, rest)) = line.split_once(':') else {
            continue;
        };
        if iface.trim() == "lo" {
            continue;
        }
        let cols: Vec<u64> = rest.split_whitespace().filter_map(|s| s.parse().ok()).collect();
        if cols.len() >= 9 {
            rx += cols[0];
            tx += cols[8];
        }
    }
    NetSnapshot { rx_bytes: rx, tx_bytes: tx }
}

fn read_filesystems() -> Vec<FsEntry> {
    let Ok(mounts) = fs::read_to_string("/proc/mounts") else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen_mounts = std::collections::HashSet::new();
    for line in mounts.lines() {
        let cols: Vec<&str> = line.split_whitespace().collect();
        if cols.len() < 3 {
            continue;
        }
        let dev = cols[0];
        let mnt = cols[1];
        let fstype = cols[2];
        if !dev.starts_with("/dev/") || !seen_mounts.insert(mnt.to_string()) {
            continue;
        }
        let Ok(c_path) = std::ffi::CString::new(mnt) else {
            continue;
        };
        let mut stat: libc::statvfs = unsafe { std::mem::zeroed() };
        let rc = unsafe { libc::statvfs(c_path.as_ptr(), &mut stat) };
        if rc != 0 || stat.f_blocks == 0 {
            continue;
        }
        let total = (stat.f_blocks as f64 * stat.f_frsize as f64) / 1_073_741_824.0;
        let avail = (stat.f_bavail as f64 * stat.f_frsize as f64) / 1_073_741_824.0;
        let free = (stat.f_bfree as f64 * stat.f_frsize as f64) / 1_073_741_824.0;
        out.push(FsEntry {
            device: dev.to_string(),
            mount: mnt.to_string(),
            fstype: fstype.to_string(),
            used_gb: (total - free).max(0.0),
            total_gb: total.max(0.1),
            avail_gb: avail.max(0.0),
        });
    }
    out
}

fn read_procs(prev: &HashMap<i32, u64>, dt_cpu: f64) -> (Vec<ProcEntry>, HashMap<i32, u64>) {
    let mut out = Vec::new();
    let mut next = HashMap::new();
    let Ok(entries) = fs::read_dir("/proc") else {
        return (out, next);
    };
    let page_mb = 4096.0 / 1_048_576.0;
    for entry in entries.flatten() {
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<i32>() else {
            continue;
        };
        let Ok(stat) = fs::read_to_string(entry.path().join("stat")) else {
            continue;
        };
        let (Some(lp), Some(rp)) = (stat.find('('), stat.rfind(')')) else {
            continue;
        };
        let name = stat[lp + 1..rp].to_string();
        let rest: Vec<&str> = stat[rp + 2..].split_whitespace().collect();
        if rest.len() < 22 {
            continue;
        }
        let state = rest[0].chars().next().unwrap_or('S');
        let ticks = rest[11].parse::<u64>().unwrap_or(0) + rest[12].parse::<u64>().unwrap_or(0);
        let rss_pages: u64 = rest[21].parse().unwrap_or(0);
        next.insert(pid, ticks);
        let prev_t = prev.get(&pid).copied().unwrap_or(ticks);
        let cpu_pct = if dt_cpu > 0.0 {
            (ticks.saturating_sub(prev_t) as f64 / dt_cpu) * 100.0
        } else {
            0.0
        };
        out.push(ProcEntry {
            pid,
            name,
            state,
            rss_mb: rss_pages as f64 * page_mb,
            cpu_pct,
        });
    }
    out.sort_by(|a, b| {
        b.cpu_pct
            .partial_cmp(&a.cpu_pct)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| b.rss_mb.partial_cmp(&a.rss_mb).unwrap_or(std::cmp::Ordering::Equal))
    });
    (out, next)
}

fn fmt_rate(bps: f64) -> String {
    if bps >= 1_048_576.0 {
        format!("{:.2} MB/s", bps / 1_048_576.0)
    } else {
        format!("{:.1} KB/s", bps / 1024.0)
    }
}

fn fmt_bytes(b: u64) -> String {
    let f = b as f64;
    if f >= 1_073_741_824.0 {
        format!("{:.2} GiB", f / 1_073_741_824.0)
    } else if f >= 1_048_576.0 {
        format!("{:.1} MiB", f / 1_048_576.0)
    } else {
        format!("{:.0} KiB", f / 1024.0)
    }
}

fn draw_smooth_chart(
    cr: &cairo::Context,
    w: f64,
    h: f64,
    series: &[(&VecDeque<f64>, (f64, f64, f64))],
    max_val: f64,
    hover_x: Option<f64>,
    pct_axis: bool,
    unit_fmt: impl Fn(usize, f64) -> String,
) {
    let pad_l = if pct_axis { 36.0 } else { 8.0 };
    let pad_r = 8.0;
    let pad_t = 10.0;
    let pad_b = 10.0;
    let plot_w = (w - pad_l - pad_r).max(20.0);
    let plot_h = (h - pad_t - pad_b).max(16.0);

    // Subtle inset chart frame matching GTK4 / Catggrey
    cr.set_source_rgba(0.16, 0.19, 0.24, 0.85);
    cr.rectangle(pad_l, pad_t, plot_w, plot_h);
    let _ = cr.fill();

    cr.set_source_rgba(0.85, 0.87, 0.91, 0.08);
    cr.set_line_width(1.0);
    for (idx, frac) in [0.0, 0.25, 0.50, 0.75, 1.0].iter().enumerate() {
        let gy = pad_t + plot_h * frac;
        cr.move_to(pad_l, gy);
        cr.line_to(pad_l + plot_w, gy);
        if pct_axis && idx % 2 == 0 {
            let lbl = format!("{}%", 100 - idx * 25);
            cr.set_font_size(10.0);
            cr.set_source_rgba(0.85, 0.87, 0.91, 0.50);
            cr.move_to(4.0, gy + 3.5);
            let _ = cr.show_text(&lbl);
            cr.set_source_rgba(0.85, 0.87, 0.91, 0.08);
        }
    }
    for frac in [0.25, 0.50, 0.75] {
        let gx = pad_l + plot_w * frac;
        cr.move_to(gx, pad_t);
        cr.line_to(gx, pad_t + plot_h);
    }
    let _ = cr.stroke();

    cr.set_source_rgba(0.85, 0.87, 0.91, 0.14);
    cr.rectangle(pad_l, pad_t, plot_w, plot_h);
    let _ = cr.stroke();

    let n = series.first().map(|(q, _)| q.len()).unwrap_or(0);
    if n < 2 {
        return;
    }

    let step_x = plot_w / (n - 1) as f64;
    let to_y = |v: f64| -> f64 {
        let norm = (v / max_val.max(0.0001)).clamp(0.0, 1.0);
        pad_t + plot_h * (1.0 - norm)
    };

    for (queue, (r, g, b)) in series {
        let pts: Vec<(f64, f64)> = queue
            .iter()
            .enumerate()
            .map(|(i, &v)| (pad_l + i as f64 * step_x, to_y(v)))
            .collect();

        let grad = cairo::LinearGradient::new(0.0, pad_t, 0.0, pad_t + plot_h);
        grad.add_color_stop_rgba(0.0, *r, *g, *b, 0.30);
        grad.add_color_stop_rgba(1.0, *r, *g, *b, 0.02);

        cr.move_to(pts[0].0, pad_t + plot_h);
        cr.line_to(pts[0].0, pts[0].1);
        for i in 0..pts.len() - 1 {
            let (x0, y0) = pts[i];
            let (x1, y1) = pts[i + 1];
            let cx = (x0 + x1) * 0.5;
            cr.curve_to(cx, y0, cx, y1, x1, y1);
        }
        cr.line_to(pts[pts.len() - 1].0, pad_t + plot_h);
        cr.close_path();
        let _ = cr.set_source(&grad);
        let _ = cr.fill();

        cr.move_to(pts[0].0, pts[0].1);
        for i in 0..pts.len() - 1 {
            let (x0, y0) = pts[i];
            let (x1, y1) = pts[i + 1];
            let cx = (x0 + x1) * 0.5;
            cr.curve_to(cx, y0, cx, y1, x1, y1);
        }
        cr.set_source_rgb(*r, *g, *b);
        cr.set_line_width(2.0);
        let _ = cr.stroke();
    }

    if let Some(hx) = hover_x {
        if hx >= pad_l && hx <= pad_l + plot_w {
            let idx = (((hx - pad_l) / step_x).round() as usize).min(n - 1);
            let cx = pad_l + idx as f64 * step_x;
            cr.set_source_rgba(0.93, 0.94, 0.96, 0.35);
            cr.set_line_width(1.0);
            cr.move_to(cx, pad_t);
            cr.line_to(cx, pad_t + plot_h);
            let _ = cr.stroke();

            let mut labels = Vec::new();
            for (s_idx, (queue, (r, g, b))) in series.iter().enumerate() {
                if let Some(&val) = queue.get(idx) {
                    let cy = to_y(val);
                    cr.set_source_rgb(*r, *g, *b);
                    cr.arc(cx, cy, 4.0, 0.0, std::f64::consts::TAU);
                    let _ = cr.fill();
                    labels.push(unit_fmt(s_idx, val));
                }
            }
            if !labels.is_empty() {
                let txt = labels.join("  •  ");
                cr.set_font_size(11.0);
                if let Ok(ext) = cr.text_extents(&txt) {
                    let bw = ext.width() + 14.0;
                    let bh = 20.0;
                    let bx = (cx + 8.0).min(pad_l + plot_w - bw - 4.0).max(pad_l + 4.0);
                    let by = pad_t + 6.0;
                    cr.set_source_rgba(0.16, 0.19, 0.24, 0.94);
                    cr.rectangle(bx, by, bw, bh);
                    let _ = cr.fill();
                    cr.set_source_rgb(0.93, 0.94, 0.96);
                    cr.move_to(bx + 7.0, by + 14.0);
                    let _ = cr.show_text(&txt);
                }
            }
        }
    }
}

fn attach_hover(area: &DrawingArea, hover_x: Rc<RefCell<Option<f64>>>) {
    let ctrl = EventControllerMotion::new();
    {
        let hx = hover_x.clone();
        let a = area.clone();
        ctrl.connect_motion(move |_, x, _| {
            *hx.borrow_mut() = Some(x);
            a.queue_draw();
        });
    }
    {
        let hx = hover_x;
        let a = area.clone();
        ctrl.connect_leave(move |_| {
            *hx.borrow_mut() = None;
            a.queue_draw();
        });
    }
    area.add_controller(ctrl);
}

fn history_path() -> std::path::PathBuf {
    let home = std::env::var_os("HOME")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from("/tmp"));
    home.join(".local/state/kanso/monitor_history.dat")
}

fn load_history() -> [VecDeque<f64>; 5] {
    let empty = || VecDeque::from(vec![0.0; HISTORY_LEN]);
    let mut out = [empty(), empty(), empty(), empty(), empty()];
    let Ok(txt) = fs::read_to_string(history_path()) else {
        return out;
    };
    for (idx, line) in txt.lines().take(5).enumerate() {
        let mut vals: Vec<f64> = line
            .split(',')
            .filter_map(|s| s.trim().parse::<f64>().ok())
            .collect();
        if vals.len() > HISTORY_LEN {
            vals = vals[vals.len() - HISTORY_LEN..].to_vec();
        }
        while vals.len() < HISTORY_LEN {
            vals.insert(0, 0.0);
        }
        out[idx] = VecDeque::from(vals);
    }
    out
}

fn save_history(
    cpu: &VecDeque<f64>,
    mem: &VecDeque<f64>,
    swap: &VecDeque<f64>,
    rx: &VecDeque<f64>,
    tx: &VecDeque<f64>,
) {
    let p = history_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let fmt = |q: &VecDeque<f64>| -> String {
        q.iter().map(|v| format!("{v:.3}")).collect::<Vec<_>>().join(",")
    };
    let data = format!(
        "{}\n{}\n{}\n{}\n{}\n",
        fmt(cpu),
        fmt(mem),
        fmt(swap),
        fmt(rx),
        fmt(tx)
    );
    let _ = fs::write(p, data);
}

fn build_ui(app: &Application) {
    let (window, header) = ui::build_window(app, "System Monitor", 960, 620);

    let stack = Stack::new();
    stack.set_transition_type(gtk4::StackTransitionType::SlideLeftRight);
    stack.set_transition_duration(360);
    stack.set_hhomogeneous(false);
    stack.set_vhomogeneous(false);
    let switcher = StackSwitcher::new();
    switcher.set_stack(Some(&stack));
    header.set_title_widget(Some(&switcher));

    let search = SearchEntry::new();
    search.set_placeholder_text(Some("Search processes..."));
    let search_rev = Revealer::new();
    search_rev.set_transition_type(RevealerTransitionType::SlideRight);
    search_rev.set_transition_duration(260);
    search_rev.set_child(Some(&search));
    header.pack_start(&search_rev);

    let end_btn = Button::with_label("End Process");
    let kill_btn = Button::with_label("Kill");
    kill_btn.add_css_class("destructive-action");
    end_btn.set_sensitive(false);
    kill_btn.set_sensitive(false);
    let act_box = GtkBox::new(Orientation::Horizontal, 6);
    act_box.append(&end_btn);
    act_box.append(&kill_btn);
    let act_rev = Revealer::new();
    act_rev.set_transition_type(RevealerTransitionType::SlideLeft);
    act_rev.set_transition_duration(260);
    act_rev.set_child(Some(&act_box));
    header.pack_end(&act_rev);

    // --- Page 1: Processes ---
    let proc_page = GtkBox::new(Orientation::Vertical, 0);

    let proc_hdr = GtkBox::new(Orientation::Horizontal, 10);
    proc_hdr.add_css_class("kanso-table-hdr");
    for (title, expand, w) in [
        ("Process Name", true, 0),
        ("ID", false, 10),
        ("Status", false, 6),
        ("% CPU", false, 8),
        ("Memory", false, 10),
    ] {
        let l = Label::new(Some(title));
        l.add_css_class("kanso-muted");
        l.set_halign(gtk4::Align::Start);
        if expand {
            l.set_hexpand(true);
        } else {
            l.set_width_chars(w);
        }
        proc_hdr.append(&l);
    }
    proc_page.append(&proc_hdr);

    let list_box = ListBox::new();
    list_box.set_selection_mode(SelectionMode::Single);
    let proc_scroll = ScrolledWindow::builder().vexpand(true).hexpand(true).child(&list_box).build();
    proc_page.append(&proc_scroll);
    stack.add_titled(&proc_page, Some("processes"), "Processes");

    // --- Page 2: Resources (2-column compact grid, zero wasted space) ---
    let res_box = GtkBox::new(Orientation::Vertical, 12);
    res_box.set_margin_top(10);
    res_box.set_margin_bottom(12);
    res_box.set_margin_start(14);
    res_box.set_margin_end(14);
    res_box.set_vexpand(true);

    let make_section = |title: &str, h: i32| -> (GtkBox, Label, DrawingArea, Label) {
        let sec = GtkBox::new(Orientation::Vertical, 6);
        sec.add_css_class("kanso-card");
        sec.set_hexpand(true);
        sec.set_vexpand(true);
        let top = GtkBox::new(Orientation::Horizontal, 8);
        let t = Label::new(Some(title));
        t.add_css_class("kanso-title");
        t.set_halign(gtk4::Align::Start);
        t.set_hexpand(true);
        let v = Label::new(Some(""));
        v.add_css_class("kanso-val");
        top.append(&t);
        top.append(&v);
        let area = DrawingArea::new();
        area.set_content_height(h);
        area.set_hexpand(true);
        area.set_vexpand(true);
        let sub = Label::new(Some(""));
        sub.add_css_class("kanso-muted");
        sub.set_halign(gtk4::Align::Start);
        sec.append(&top);
        sec.append(&area);
        sec.append(&sub);
        (sec, v, area, sub)
    };

    let (cpu_s, cpu_v, cpu_area, cpu_sub) = make_section("CPU", 160);
    let (mem_s, mem_v, mem_area, mem_sub) = make_section("Memory and Swap", 160);
    let (net_s, net_v, net_area, net_sub) = make_section("Network", 150);

    let top_row = GtkBox::new(Orientation::Horizontal, 12);
    top_row.set_homogeneous(true);
    top_row.set_vexpand(true);
    top_row.append(&cpu_s);
    top_row.append(&mem_s);

    res_box.append(&top_row);
    res_box.append(&net_s);

    stack.add_titled(&res_box, Some("resources"), "Resources");

    // --- Page 3: File Systems ---
    let fs_list = ListBox::new();
    fs_list.set_selection_mode(SelectionMode::None);
    let fs_scroll = ScrolledWindow::builder().vexpand(true).child(&fs_list).build();
    let fs_wrap = GtkBox::new(Orientation::Vertical, 8);
    fs_wrap.set_margin_top(10);
    fs_wrap.set_margin_bottom(12);
    fs_wrap.set_margin_start(14);
    fs_wrap.set_margin_end(14);
    fs_wrap.append(&fs_scroll);
    stack.add_titled(&fs_wrap, Some("filesystems"), "File Systems");

    stack.set_visible_child_name("resources");
    window.set_child(Some(&stack));

    // Smoothly reveal header search/kill controls only on Processes tab
    {
        search_rev.set_reveal_child(false);
        act_rev.set_reveal_child(false);
        let search_rev = search_rev.clone();
        let act_rev = act_rev.clone();
        stack.connect_visible_child_name_notify(move |st| {
            let is_proc = st.visible_child_name().as_deref() == Some("processes");
            search_rev.set_reveal_child(is_proc);
            act_rev.set_reveal_child(is_proc);
        });
    }

    let [h0, h1, h2, h3, h4] = load_history();
    let cpu_hist = Rc::new(RefCell::new(h0));
    let mem_hist = Rc::new(RefCell::new(h1));
    let swap_hist = Rc::new(RefCell::new(h2));
    let rx_hist = Rc::new(RefCell::new(h3));
    let tx_hist = Rc::new(RefCell::new(h4));

    let cpu_hover = Rc::new(RefCell::new(None));
    let mem_hover = Rc::new(RefCell::new(None));
    let net_hover = Rc::new(RefCell::new(None));
    attach_hover(&cpu_area, cpu_hover.clone());
    attach_hover(&mem_area, mem_hover.clone());
    attach_hover(&net_area, net_hover.clone());

    {
        let h = cpu_hist.clone();
        let hv = cpu_hover.clone();
        cpu_area.set_draw_func(move |_, cr, w, height| {
            let q = h.borrow();
            draw_smooth_chart(
                cr,
                w as f64,
                height as f64,
                &[(&q, (0.533, 0.753, 0.816))],
                100.0,
                *hv.borrow(),
                true,
                |_, v| format!("CPU {:.1}%", v),
            );
        });
    }
    {
        let mh = mem_hist.clone();
        let sh = swap_hist.clone();
        let hv = mem_hover.clone();
        mem_area.set_draw_func(move |_, cr, w, height| {
            let mq = mh.borrow();
            let sq = sh.borrow();
            draw_smooth_chart(
                cr,
                w as f64,
                height as f64,
                &[(&mq, (0.706, 0.557, 0.678)), (&sq, (0.922, 0.796, 0.545))],
                100.0,
                *hv.borrow(),
                true,
                |i, v| if i == 0 { format!("RAM {:.1}%", v) } else { format!("Swap {:.1}%", v) },
            );
        });
    }
    {
        let rx_h = rx_hist.clone();
        let tx_h = tx_hist.clone();
        let hv = net_hover.clone();
        net_area.set_draw_func(move |_, cr, w, height| {
            let rq = rx_h.borrow();
            let tq = tx_h.borrow();
            let peak = rq
                .iter()
                .chain(tq.iter())
                .copied()
                .fold(65_536.0_f64, f64::max)
                * 1.15;
            draw_smooth_chart(
                cr,
                w as f64,
                height as f64,
                &[(&rq, (0.533, 0.753, 0.816)), (&tq, (0.749, 0.380, 0.416))],
                peak,
                *hv.borrow(),
                false,
                |i, v| if i == 0 { format!("Receiving {}", fmt_rate(v)) } else { format!("Sending {}", fmt_rate(v)) },
            );
        });
    }

    let selected_pid: Rc<RefCell<Option<i32>>> = Rc::new(RefCell::new(None));
    {
        let selected_pid = selected_pid.clone();
        let end_btn = end_btn.clone();
        let kill_btn = kill_btn.clone();
        list_box.connect_row_selected(move |_, row| {
            let pid = row.and_then(|r| unsafe { r.data::<i32>("pid").map(|p| *p.as_ref()) });
            *selected_pid.borrow_mut() = pid;
            end_btn.set_sensitive(pid.is_some());
            kill_btn.set_sensitive(pid.is_some());
        });
    }
    {
        let selected_pid = selected_pid.clone();
        end_btn.connect_clicked(move |_| {
            if let Some(pid) = *selected_pid.borrow() {
                unsafe { libc::kill(pid, libc::SIGTERM) };
            }
        });
    }
    {
        let selected_pid = selected_pid.clone();
        kill_btn.connect_clicked(move |_| {
            if let Some(pid) = *selected_pid.borrow() {
                unsafe { libc::kill(pid, libc::SIGKILL) };
            }
        });
    }

    let prev_cpu = Rc::new(RefCell::new(read_cpu()));
    let prev_net = Rc::new(RefCell::new(read_net()));
    let prev_ticks = Rc::new(RefCell::new(HashMap::<i32, u64>::new()));
    let filter = Rc::new(RefCell::new(String::new()));
    {
        let filter = filter.clone();
        search.connect_search_changed(move |s| *filter.borrow_mut() = s.text().to_lowercase());
    }

    // Populate File Systems once and refresh periodically
    let populate_fs = {
        let fs_list = fs_list.clone();
        move || {
            while let Some(c) = fs_list.first_child() {
                fs_list.remove(&c);
            }
            for fs_item in read_filesystems() {
                let row = GtkBox::new(Orientation::Vertical, 6);
                row.add_css_class("kanso-card");
                row.set_margin_bottom(8);
                let top = GtkBox::new(Orientation::Horizontal, 8);
                let left = Label::new(Some(&format!("{}  ({})", fs_item.mount, fs_item.device)));
                left.add_css_class("kanso-title");
                left.set_halign(gtk4::Align::Start);
                left.set_hexpand(true);
                let right = Label::new(Some(&format!(
                    "{:.1} / {:.1} GiB  ({:.1} GiB free • {})",
                    fs_item.used_gb, fs_item.total_gb, fs_item.avail_gb, fs_item.fstype
                )));
                right.add_css_class("kanso-val");
                top.append(&left);
                top.append(&right);
                let bar = ProgressBar::new();
                bar.set_fraction((fs_item.used_gb / fs_item.total_gb).clamp(0.0, 1.0));
                row.append(&top);
                row.append(&bar);
                fs_list.append(&row);
            }
        }
    };
    populate_fs();

    let refresh = move || {
        let cur_cpu = read_cpu();
        let dt = cur_cpu.total.saturating_sub(prev_cpu.borrow().total);
        let di = cur_cpu.idle.saturating_sub(prev_cpu.borrow().idle);
        *prev_cpu.borrow_mut() = cur_cpu;
        let cpu_pct = if dt > 0 {
            (((dt - di) as f64 / dt as f64) * 100.0).clamp(0.0, 100.0)
        } else {
            0.0
        };
        {
            let mut q = cpu_hist.borrow_mut();
            q.pop_front();
            q.push_back(cpu_pct);
        }
        cpu_v.set_text(&format!("{:.1}%", cpu_pct));
        cpu_sub.set_text(&format!("Total CPU utilization: {:.1}%", cpu_pct));
        cpu_area.queue_draw();

        let (mu, mt, su, st) = read_mem();
        let mem_pct = ((mu / mt) * 100.0).clamp(0.0, 100.0);
        let swap_pct = if st > 0.0 { ((su / st) * 100.0).clamp(0.0, 100.0) } else { 0.0 };
        {
            let mut mq = mem_hist.borrow_mut();
            mq.pop_front();
            mq.push_back(mem_pct);
            let mut sq = swap_hist.borrow_mut();
            sq.pop_front();
            sq.push_back(swap_pct);
        }
        mem_v.set_text(&format!("{:.2} / {:.2} GiB ({:.1}%)", mu, mt, mem_pct));
        mem_sub.set_text(&format!("Memory: {:.2} GiB   •   Swap: {:.2} / {:.2} GiB", mu, su, st));
        mem_area.queue_draw();

        let cur_net = read_net();
        let rx = cur_net.rx_bytes.saturating_sub(prev_net.borrow().rx_bytes) as f64 / 1.5;
        let tx = cur_net.tx_bytes.saturating_sub(prev_net.borrow().tx_bytes) as f64 / 1.5;
        let rx_tot = cur_net.rx_bytes;
        let tx_tot = cur_net.tx_bytes;
        *prev_net.borrow_mut() = cur_net;
        {
            let mut rq = rx_hist.borrow_mut();
            rq.pop_front();
            rq.push_back(rx);
            let mut tq = tx_hist.borrow_mut();
            tq.pop_front();
            tq.push_back(tx);
        }
        net_v.set_text(&format!("↓ {}   ↑ {}", fmt_rate(rx), fmt_rate(tx)));
        net_sub.set_text(&format!(
            "Total Received: {}   •   Total Sent: {}",
            fmt_bytes(rx_tot),
            fmt_bytes(tx_tot)
        ));
        net_area.queue_draw();

        save_history(
            &cpu_hist.borrow(),
            &mem_hist.borrow(),
            &swap_hist.borrow(),
            &rx_hist.borrow(),
            &tx_hist.borrow(),
        );

        let (procs, next_t) = read_procs(&prev_ticks.borrow(), dt as f64);
        *prev_ticks.borrow_mut() = next_t;
        let q = filter.borrow().clone();
        let prev_sel = *selected_pid.borrow();
        while let Some(c) = list_box.first_child() {
            list_box.remove(&c);
        }
        let mut reselect_row: Option<ListBoxRow> = None;
        for p in procs
            .into_iter()
            .filter(|p| q.is_empty() || p.name.to_lowercase().contains(&q) || p.pid.to_string().contains(&q))
            .take(80)
        {
            let row = ListBoxRow::new();
            unsafe { row.set_data("pid", p.pid) };
            let h = GtkBox::new(Orientation::Horizontal, 10);
            h.set_margin_top(2);
            h.set_margin_bottom(2);
            h.set_margin_start(10);
            h.set_margin_end(10);
            let n = Label::new(Some(&p.name));
            n.set_hexpand(true);
            n.set_halign(gtk4::Align::Start);
            let pid_l = Label::new(Some(&format!("{}", p.pid)));
            pid_l.add_css_class("kanso-muted");
            pid_l.set_width_chars(10);
            pid_l.set_halign(gtk4::Align::Start);
            let st_l = Label::new(Some(&format!("{}", p.state)));
            st_l.add_css_class("kanso-muted");
            st_l.set_width_chars(6);
            st_l.set_halign(gtk4::Align::Start);
            let cp_l = Label::new(Some(&format!("{:.1}%", p.cpu_pct)));
            cp_l.add_css_class("kanso-val");
            cp_l.set_width_chars(8);
            cp_l.set_halign(gtk4::Align::Start);
            let mm_l = Label::new(Some(&format!("{:.1} MB", p.rss_mb)));
            mm_l.add_css_class("kanso-muted");
            mm_l.set_width_chars(10);
            mm_l.set_halign(gtk4::Align::Start);
            h.append(&n);
            h.append(&pid_l);
            h.append(&st_l);
            h.append(&cp_l);
            h.append(&mm_l);
            row.set_child(Some(&h));
            if prev_sel == Some(p.pid) {
                reselect_row = Some(row.clone());
            }
            list_box.append(&row);
        }
        if let Some(r) = reselect_row {
            list_box.select_row(Some(&r));
        }
        glib::ControlFlow::Continue
    };

    let refresh_rc = Rc::new(RefCell::new(refresh));
    {
        let r = refresh_rc.clone();
        glib::timeout_add_local_once(std::time::Duration::from_millis(120), move || {
            let _ = (r.borrow_mut())();
        });
    }
    glib::timeout_add_local(std::time::Duration::from_millis(1000), move || (refresh_rc.borrow_mut())());
    window.present();
}

pub fn run() -> i32 {
    ui::run_non_unique(APP_ID, "kanso-monitor", build_ui)
}
