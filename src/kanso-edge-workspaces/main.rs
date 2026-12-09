use std::env;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::thread;
use std::time::{Duration, Instant};

fn hypr_sock_path() -> Option<String> {
    let runtime = env::var("XDG_RUNTIME_DIR").ok()?;
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    Some(format!("{}/hypr/{}/.socket.sock", runtime, sig))
}

fn hypr_query(sock_path: &str, cmd: &str) -> Option<String> {
    let mut stream = UnixStream::connect(sock_path).ok()?;
    stream.write_all(cmd.as_bytes()).ok()?;
    let mut out = String::new();
    stream.read_to_string(&mut out).ok()?;
    Some(out)
}

fn extract_num(json: &str, key: &str) -> Option<i64> {
    let pat = format!("\"{}\":", key);
    let idx = json.find(&pat)?;
    let rest = json[idx + pat.len()..].trim_start();
    let end = rest
        .find(|c: char| !c.is_ascii_digit() && c != '-')
        .unwrap_or(rest.len());
    rest[..end].parse::<i64>().ok()
}

fn extract_pair(json: &str, key: &str) -> Option<(i64, i64)> {
    let pat = format!("\"{}\":", key);
    let idx = json.find(&pat)?;
    let rest = json[idx + pat.len()..].trim_start();
    let lb = rest.find('[')?;
    let rb = rest[lb..].find(']')?;
    let inner = &rest[lb + 1..lb + rb];
    let mut parts = inner.split(',').map(|s| s.trim().parse::<i64>().ok());
    Some((parts.next()??, parts.next()??))
}

fn extract_str(json: &str, key: &str) -> Option<String> {
    let pat = format!("\"{}\":", key);
    let idx = json.find(&pat)?;
    let rest = json[idx + pat.len()..].trim_start();
    if !rest.starts_with('"') {
        return None;
    }
    let after = &rest[1..];
    let end = after.find('"')?;
    Some(after[..end].to_string())
}

fn parse_cursor(s: &str) -> Option<(i64, i64)> {
    let mut parts = s.trim().split(',').map(|p| p.trim().parse::<i64>().ok());
    Some((parts.next()??, parts.next()??))
}

fn active_monitor_bounds(monitors_json: &str) -> Option<(i64, i64, i64, i64)> {
    // Find the monitor object with "focused": true
    let mut search_start = 0;
    while let Some(pos) = monitors_json[search_start..].find("\"focused\": true") {
        let abs_pos = search_start + pos;
        let obj_start = monitors_json[..abs_pos].rfind('{').unwrap_or(0);
        let obj_end = monitors_json[abs_pos..]
            .find("\n  },")
            .map(|e| abs_pos + e)
            .unwrap_or(monitors_json.len());
        let slice = &monitors_json[obj_start..obj_end];
        let x = extract_num(slice, "x").unwrap_or(0);
        let y = extract_num(slice, "y").unwrap_or(0);
        let w = extract_num(slice, "width").unwrap_or(1920);
        let h = extract_num(slice, "height").unwrap_or(1080);
        // Hyprland cursorpos is in logical coordinates (scaled)
        let scale_str = slice.find("\"scale\":").and_then(|i| {
            let r = slice[i + 8..].trim_start();
            let e = r.find(|c: char| !c.is_ascii_digit() && c != '.').unwrap_or(r.len());
            r[..e].parse::<f64>().ok()
        }).unwrap_or(1.0);
        let lw = ((w as f64) / scale_str).round() as i64;
        let lh = ((h as f64) / scale_str).round() as i64;
        return Some((x, y, lw, lh));
    }
    search_start = 0;
    let _ = search_start;
    None
}

fn main() {
    let Some(sock) = hypr_sock_path() else {
        eprintln!("Missing Hyprland socket env");
        std::process::exit(1);
    };

    let mut last_addr = String::new();
    let mut last_at = (0i64, 0i64);
    let mut last_move_time = Instant::now() - Duration::from_secs(10);
    let mut last_switch_time = Instant::now() - Duration::from_secs(10);

    loop {
        thread::sleep(Duration::from_millis(55));

        if last_switch_time.elapsed() < Duration::from_millis(750) {
            continue;
        }

        let Some(win_json) = hypr_query(&sock, "j/activewindow") else { continue; };
        if win_json.trim() == "{}" || win_json.is_empty() {
            continue;
        }
        let Some(addr) = extract_str(&win_json, "address") else { continue; };
        let Some(at) = extract_pair(&win_json, "at") else { continue; };
        let Some(size) = extract_pair(&win_json, "size") else { continue; };
        let ws_id = win_json
            .find("\"workspace\"")
            .and_then(|i| extract_num(&win_json[i..], "id"))
            .unwrap_or(1);
        let fullscreen = win_json.contains("\"fullscreen\": 1") || win_json.contains("\"fullscreen\": 2");

        if addr != last_addr {
            last_addr = addr;
            last_at = at;
            continue;
        }

        if at != last_at {
            last_at = at;
            last_move_time = Instant::now();
        }

        // Only trigger if the window was actively moved within the last 300ms and isn't fullscreen
        if fullscreen || last_move_time.elapsed() > Duration::from_millis(300) {
            continue;
        }

        let Some(cursor_str) = hypr_query(&sock, "cursorpos") else { continue; };
        let Some((cx, cy)) = parse_cursor(&cursor_str) else { continue; };
        let Some(mons_json) = hypr_query(&sock, "j/monitors") else { continue; };
        let Some((mx, _my, mw, _mh)) = active_monitor_bounds(&mons_json) else { continue; };

        let edge_margin = 6;
        let at_left_edge = cx <= mx + edge_margin || at.0 < mx - 35;
        let at_right_edge = cx >= mx + mw - edge_margin || (at.0 + size.0) > mx + mw + 35;

        if at_left_edge && ws_id > 1 {
            let _ = hypr_query(&sock, "dispatch movetoworkspace r-1");
            let new_cx = mx + mw - 72;
            let _ = hypr_query(&sock, &format!("dispatch movecursor {} {}", new_cx, cy));
            last_switch_time = Instant::now();
        } else if at_right_edge {
            let _ = hypr_query(&sock, "dispatch movetoworkspace r+1");
            let new_cx = mx + 72;
            let _ = hypr_query(&sock, &format!("dispatch movecursor {} {}", new_cx, cy));
            last_switch_time = Instant::now();
        }
    }
}
