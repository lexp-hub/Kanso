use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::io::{BufRead, BufReader};
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 8);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                out.push_str(&format!("\\u{:04x}", c as u32));
            }
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn home_dir() -> String {
    env::var("HOME").unwrap_or_else(|_| "/home/lex".to_string())
}

fn human_size(n: u64) -> String {
    if n < 1024 {
        return format!("{} B", n);
    }
    let mut val = n as f64;
    for unit in ["KB", "MB", "GB", "TB"] {
        val /= 1024.0;
        if val < 1024.0 {
            if val < 10.0 {
                return format!("{:.1} {}", val, unit);
            } else {
                return format!("{:.0} {}", val, unit);
            }
        }
    }
    format!("{:.1} PB", val / 1024.0)
}

fn format_mode(mode: u32, is_dir: bool, is_link: bool) -> String {
    let mut s = String::with_capacity(10);
    s.push(if is_link { 'l' } else if is_dir { 'd' } else { '-' });
    let flags = [
        (0o400, 'r'), (0o200, 'w'), (0o100, 'x'),
        (0o040, 'r'), (0o020, 'w'), (0o010, 'x'),
        (0o004, 'r'), (0o002, 'w'), (0o001, 'x'),
    ];
    for (bit, ch) in flags {
        s.push(if (mode & bit) != 0 { ch } else { '-' });
    }
    s
}

fn human_date(epoch: i64) -> String {
    if epoch <= 0 {
        return String::new();
    }
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(epoch);
    let diff = now - epoch;
    // Fast relative formatting + date fallback using libc-free UTC/local approximation via `date` only for full props
    let days = diff / 86400;
    if days == 0 && diff >= 0 {
        let hrs = diff / 3600;
        if hrs == 0 {
            let mins = (diff / 60).max(1);
            return if mins <= 1 { "Just now".into() } else { format!("{}m ago", mins) };
        }
        return format!("{}h ago", hrs);
    }
    if days == 1 {
        return "Yesterday".to_string();
    }
    if days > 1 && days < 30 {
        return format!("{}d ago", days);
    }
    let months = days / 30;
    if months >= 1 && months < 12 {
        return format!("{}mo ago", months);
    }
    format!("{}y ago", (days / 365).max(1))
}

fn detect_mime_and_label(name: &str, is_dir: bool, is_exec: bool) -> (&'static str, &'static str) {
    if is_dir {
        return ("inode/directory", "Folder");
    }
    let lower = name.to_lowercase();
    if lower.ends_with(".tar.gz") || lower.ends_with(".tgz") {
        return ("application/x-compressed-tar", "TAR.GZ Archive");
    }
    if lower.ends_with(".tar.xz") || lower.ends_with(".txz") {
        return ("application/x-xz-compressed-tar", "TAR.XZ Archive");
    }
    if lower.ends_with(".tar.bz2") || lower.ends_with(".tbz2") {
        return ("application/x-bzip-compressed-tar", "TAR.BZ2 Archive");
    }
    if lower.ends_with(".tar.zst") {
        return ("application/x-zstd-compressed-tar", "TAR.ZST Archive");
    }
    let ext = lower.rsplit('.').next().unwrap_or("");
    match ext {
        "png" => ("image/png", "PNG Image"),
        "jpg" | "jpeg" => ("image/jpeg", "JPEG Image"),
        "webp" => ("image/webp", "WebP Image"),
        "gif" => ("image/gif", "GIF Image"),
        "svg" => ("image/svg+xml", "SVG Image"),
        "bmp" => ("image/bmp", "BMP Image"),
        "mp4" => ("video/mp4", "MP4 Video"),
        "mkv" => ("video/x-matroska", "MKV Video"),
        "webm" => ("video/webm", "WebM Video"),
        "mov" => ("video/quicktime", "MOV Video"),
        "avi" => ("video/x-msvideo", "AVI Video"),
        "mp3" => ("audio/mpeg", "MP3 Audio"),
        "flac" => ("audio/flac", "FLAC Audio"),
        "wav" => ("audio/wav", "WAV Audio"),
        "ogg" => ("audio/ogg", "OGG Audio"),
        "m4a" => ("audio/mp4", "M4A Audio"),
        "pdf" => ("application/pdf", "PDF Document"),
        "zip" => ("application/zip", "ZIP Archive"),
        "7z" => ("application/x-7z-compressed", "7-Zip Archive"),
        "rar" => ("application/vnd.rar", "RAR Archive"),
        "tar" => ("application/x-tar", "TAR Archive"),
        "gz" => ("application/gzip", "Gzip Archive"),
        "xz" => ("application/x-xz", "XZ Archive"),
        "json" => ("application/json", "JSON File"),
        "qml" => ("text/x-qml", "QML Source"),
        "rs" => ("text/x-rust", "Rust Source"),
        "py" => ("text/x-python", "Python Script"),
        "sh" | "bash" | "zsh" => ("application/x-shellscript", "Shell Script"),
        "js" => ("text/javascript", "JavaScript File"),
        "ts" | "tsx" => ("text/typescript", "TypeScript File"),
        "html" | "htm" => ("text/html", "HTML Document"),
        "css" => ("text/css", "CSS Stylesheet"),
        "md" => ("text/markdown", "Markdown Document"),
        "txt" | "log" | "cfg" | "conf" | "ini" => ("text/plain", "Plain Text"),
        "yaml" | "yml" => ("application/x-yaml", "YAML File"),
        "toml" => ("application/toml", "TOML File"),
        "c" | "cpp" | "h" => ("text/x-c", "C/C++ Source"),
        "xml" => ("application/xml", "XML Document"),
        "doc" | "docx" => ("application/vnd.openxmlformats-officedocument.wordprocessingml.document", "Word Document"),
        "odt" => ("application/vnd.oasis.opendocument.text", "OpenDocument Text"),
        "xls" | "xlsx" => ("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "Spreadsheet"),
        "csv" => ("text/csv", "CSV File"),
        "desktop" => ("application/x-desktop", "Desktop Entry"),
        "appimage" => ("application/x-executable", "AppImage"),
        "iso" => ("application/x-iso9660-image", "Disk Image"),
        "deb" => ("application/vnd.debian.binary-package", "Debian Package"),
        "rpm" => ("application/x-rpm", "RPM Package"),
        _ => {
            if is_exec {
                ("application/x-executable", "Executable")
            } else {
                ("application/octet-stream", "File")
            }
        }
    }
}

fn item_to_json(path: &Path, name_override: Option<&str>) -> String {
    let name = name_override
        .map(|s| s.to_string())
        .unwrap_or_else(|| path.file_name().and_then(|n| n.to_str()).unwrap_or("").to_string());

    let lmeta = fs::symlink_metadata(path);
    let (is_dir, is_link, is_exec, size, mtime, mode_str) = match lmeta {
        Ok(lm) => {
            let link = lm.file_type().is_symlink();
            let meta = if link { fs::metadata(path).unwrap_or(lm) } else { lm };
            let dir = meta.is_dir();
            let mode = meta.permissions().mode();
            let exec = !dir && (mode & 0o111) != 0;
            let sz = if dir { 0 } else { meta.size() };
            let mt = meta.mtime();
            (dir, link, exec, sz, mt, format_mode(mode, dir, link))
        }
        Err(_) => (false, false, false, 0, 0, "----------".to_string()),
    };

    let (mime, type_label) = detect_mime_and_label(&name, is_dir, is_exec);
    let size_human = if is_dir { String::new() } else { human_size(size) };
    let mtime_human = human_date(mtime);

    format!(
        "{{\"name\":{},\"path\":{},\"isDir\":{},\"isLink\":{},\"isExec\":{},\"size\":{},\"sizeHuman\":{},\"mtime\":{},\"mtimeHuman\":{},\"modeStr\":{},\"mime\":{},\"typeLabel\":{}}}",
        json_escape(&name),
        json_escape(&path.to_string_lossy()),
        is_dir,
        is_link,
        is_exec,
        size,
        json_escape(&size_human),
        mtime,
        json_escape(&mtime_human),
        json_escape(&mode_str),
        json_escape(mime),
        json_escape(type_label),
    )
}

fn load_starred() -> Vec<String> {
    let p = format!("{}/.config/kanso/starred.json", home_dir());
    let Ok(txt) = fs::read_to_string(p) else { return Vec::new(); };
    // Simple JSON string array parser
    let mut out = Vec::new();
    let mut in_str = false;
    let mut esc = false;
    let mut cur = String::new();
    for ch in txt.chars() {
        if !in_str {
            if ch == '"' {
                in_str = true;
                cur.clear();
            }
        } else if esc {
            match ch {
                'n' => cur.push('\n'),
                'r' => cur.push('\r'),
                't' => cur.push('\t'),
                _ => cur.push(ch),
            }
            esc = false;
        } else if ch == '\\' {
            esc = true;
        } else if ch == '"' {
            in_str = false;
            out.push(cur.clone());
        } else {
            cur.push(ch);
        }
    }
    out
}

fn save_starred(arr: &[String]) {
    let dir = format!("{}/.config/kanso", home_dir());
    let _ = fs::create_dir_all(&dir);
    let p = format!("{}/starred.json", dir);
    let items: Vec<String> = arr.iter().map(|s| json_escape(s)).collect();
    let _ = fs::write(p, format!("[{}]", items.join(",")));
}

fn url_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Ok(h1), Ok(h2)) = (
                u8::from_str_radix(std::str::from_utf8(&bytes[i + 1..i + 2]).unwrap_or(""), 16),
                u8::from_str_radix(std::str::from_utf8(&bytes[i + 2..i + 3]).unwrap_or(""), 16),
            ) {
                out.push((h1 << 4) | h2);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

fn now_epoch_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn file_mtime_secs(p: &Path) -> u64 {
    fs::metadata(p)
        .and_then(|m| m.modified())
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Parse ISO-8601 date/time prefix `YYYY-MM-DDTHH:MM:SS` (UTC) into Unix epoch seconds.
fn parse_iso_epoch(s: &str) -> u64 {
    if s.len() < 19 {
        return 0;
    }
    let y: i64 = s[0..4].parse().unwrap_or(0);
    let m: i64 = s[5..7].parse().unwrap_or(0);
    let d: i64 = s[8..10].parse().unwrap_or(0);
    let hh: i64 = s[11..13].parse().unwrap_or(0);
    let mm: i64 = s[14..16].parse().unwrap_or(0);
    let ss: i64 = s[17..19].parse().unwrap_or(0);
    if y < 1970 || !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return 0;
    }
    let y_adj = y - if m <= 2 { 1 } else { 0 };
    let era = y_adj.div_euclid(400);
    let yoe = y_adj - era * 400;
    let m_adj = m + if m > 2 { -3 } else { 9 };
    let doy = (153 * m_adj + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146097 + doe - 719468;
    let secs = days * 86400 + hh * 3600 + mm * 60 + ss;
    secs.max(0) as u64
}

fn recent_state_path() -> PathBuf {
    PathBuf::from(format!("{}/.local/state/kanso/recent.json", home_dir()))
}

fn json_unescape_at(src: &str, mut i: usize) -> Option<(String, usize)> {
    let bytes = src.as_bytes();
    if i >= bytes.len() || bytes[i] != b'"' {
        return None;
    }
    i += 1;
    let mut out = String::new();
    while i < bytes.len() {
        let ch = bytes[i] as char;
        if ch == '"' {
            return Some((out, i + 1));
        } else if ch == '\\' && i + 1 < bytes.len() {
            let next = bytes[i + 1] as char;
            match next {
                'n' => out.push('\n'),
                'r' => out.push('\r'),
                't' => out.push('\t'),
                'u' if i + 5 < bytes.len() => {
                    if let Ok(code) = u32::from_str_radix(&src[i + 2..i + 6], 16) {
                        if let Some(uc) = char::from_u32(code) {
                            out.push(uc);
                        }
                    }
                    i += 6;
                    continue;
                }
                _ => out.push(next),
            }
            i += 2;
        } else {
            let s_rem = &src[i..];
            let first = s_rem.chars().next()?;
            out.push(first);
            i += first.len_utf8();
        }
    }
    None
}

fn load_recent_store() -> Vec<(u64, String)> {
    let Ok(txt) = fs::read_to_string(recent_state_path()) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut pos = 0;
    while let Some(rel) = txt[pos..].find("\"path\"") {
        let obj_start = pos + rel;
        let Some(colon_rel) = txt[obj_start + 6..].find(':') else { break; };
        let val_start = txt[obj_start + 6 + colon_rel + 1..]
            .find('"')
            .map(|x| obj_start + 6 + colon_rel + 1 + x);
        let Some(qs) = val_start else { break; };
        let Some((path_val, next_i)) = json_unescape_at(&txt, qs) else { break; };
        let mut ts_val: u64 = 0;
        let window_end = (next_i + 64).min(txt.len());
        if let Some(ts_rel) = txt[next_i..window_end].find("\"ts\"") {
            let after_ts = &txt[next_i + ts_rel + 4..];
            if let Some(c2) = after_ts.find(':') {
                let digits: String = after_ts[c2 + 1..]
                    .trim_start()
                    .chars()
                    .take_while(|c| c.is_ascii_digit())
                    .collect();
                ts_val = digits.parse().unwrap_or(0);
            }
        }
        out.push((ts_val, path_val));
        pos = next_i;
    }
    out
}

fn save_recent_store(entries: &[(u64, String)]) {
    let p = recent_state_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let items: Vec<String> = entries
        .iter()
        .map(|(ts, path)| format!("{{\"path\":{},\"ts\":{}}}", json_escape(path), ts))
        .collect();
    let tmp = p.with_extension("json.tmp");
    if fs::write(&tmp, format!("[{}]", items.join(","))).is_ok() {
        let _ = fs::rename(tmp, p);
    }
}

fn cmd_add_recent(raw_path: &str) {
    let clean = raw_path.strip_prefix("file://").unwrap_or(raw_path).trim();
    if clean.is_empty() || clean.starts_with("/tmp/") {
        return;
    }
    let abs = fs::canonicalize(clean)
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_else(|_| clean.to_string());
    if !Path::new(&abs).exists() {
        return;
    }
    if abs.contains("/.cache/") || abs.contains("/.local/share/Trash/") {
        return;
    }
    let now = now_epoch_secs();
    let mut entries = load_recent_store();
    entries.retain(|(_, p)| p != &abs);
    entries.insert(0, (now, abs));
    entries.truncate(120);
    save_recent_store(&entries);
}

fn scan_recent_dirs(now: u64, map: &mut HashMap<String, u64>) {
    let home = home_dir();
    let max_age_secs = 30 * 86400;
    let mut stack: Vec<(PathBuf, usize, usize)> = vec![
        (PathBuf::from(format!("{}/Downloads", home)), 0, 3),
        (PathBuf::from(format!("{}/Desktop", home)), 0, 3),
        (PathBuf::from(format!("{}/Documents", home)), 0, 3),
        (PathBuf::from(format!("{}/Pictures", home)), 0, 3),
        (PathBuf::from(format!("{}/Videos", home)), 0, 3),
        (PathBuf::from(format!("{}/Music", home)), 0, 3),
        (PathBuf::from(&home), 0, 1),
    ];
    let mut inspected = 0usize;
    while let Some((dir, depth, max_d)) = stack.pop() {
        if inspected >= 4500 {
            break;
        }
        let Ok(rd) = fs::read_dir(&dir) else { continue; };
        for entry in rd.flatten() {
            inspected += 1;
            if inspected >= 4500 {
                break;
            }
            let fname = entry.file_name();
            let name = fname.to_string_lossy();
            if name.starts_with('.') {
                continue;
            }
            let p = entry.path();
            let Ok(meta) = fs::symlink_metadata(&p) else { continue; };
            if meta.file_type().is_symlink() {
                continue;
            }
            if meta.is_dir() {
                if depth < max_d
                    && !matches!(
                        name.as_ref(),
                        "node_modules" | "target" | "__pycache__" | "venv" | "build" | "dist" | "Cache" | "cache"
                    )
                {
                    stack.push((p, depth + 1, max_d));
                }
                continue;
            }
            if !meta.is_file() {
                continue;
            }
            let mtime = meta
                .modified()
                .ok()
                .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                .map(|d| d.as_secs())
                .unwrap_or(0);
            if mtime > 0 && now.saturating_sub(mtime) <= max_age_secs {
                let s = p.to_string_lossy().to_string();
                let cur = map.entry(s).or_insert(0);
                if mtime > *cur {
                    *cur = mtime;
                }
            }
        }
    }
}

fn cmd_list(target_dir: &str, show_hidden: bool) {
    if target_dir == "starred://" {
        let items: Vec<String> = load_starred()
            .into_iter()
            .filter(|p| Path::new(p).exists())
            .map(|p| item_to_json(Path::new(&p), None))
            .collect();
        println!("[{}]", items.join(","));
        return;
    }

    if target_dir == "recent://" {
        let now = now_epoch_secs();
        let mut best: HashMap<String, u64> = HashMap::new();
        let mut store_paths: HashSet<String> = HashSet::new();

        // 1) Kanso recently opened / saved files
        for (ts, fp) in load_recent_store() {
            let p = Path::new(&fp);
            if p.exists() {
                let mt = file_mtime_secs(p);
                let eff = ts.max(mt);
                store_paths.insert(fp.clone());
                let cur = best.entry(fp).or_insert(0);
                if eff > *cur {
                    *cur = eff;
                }
            }
        }

        // 2) GTK/Qt recently-used.xbel
        let xbel = format!("{}/.local/share/recently-used.xbel", home_dir());
        if let Ok(f) = fs::File::open(xbel) {
            for line in BufReader::new(f).lines().flatten() {
                if let Some(pos) = line.find("href=\"file://") {
                    let rest = &line[pos + 13..];
                    if let Some(end) = rest.find('"') {
                        let decoded = url_decode(&rest[..end]);
                        let p = Path::new(&decoded);
                        if p.is_file() {
                            let parse_attr = |attr: &str| -> u64 {
                                line.find(attr)
                                    .and_then(|ap| {
                                        let ar = &line[ap + attr.len()..];
                                        ar.find('"').map(|ae| parse_iso_epoch(&ar[..ae]))
                                    })
                                    .unwrap_or(0)
                            };
                            let ts_v = parse_attr("visited=\"");
                            let ts_m = parse_attr("modified=\"");
                            let mt = file_mtime_secs(p);
                            let eff = ts_v.max(ts_m).max(mt);
                            let cur = best.entry(decoded).or_insert(0);
                            if eff > *cur {
                                *cur = eff;
                            }
                        }
                    }
                }
            }
        }

        // 3) Bounded mtime scan of standard user folders (last 30 days)
        scan_recent_dirs(now, &mut best);

        let mut entries: Vec<(u64, String)> = best
            .into_iter()
            .filter(|(fp, _)| {
                let p = Path::new(fp);
                p.is_file() || (store_paths.contains(fp) && p.exists())
            })
            .map(|(fp, ts)| (ts, fp))
            .collect();
        entries.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

        let items: Vec<String> = entries
            .into_iter()
            .take(80)
            .map(|(_, fp)| item_to_json(Path::new(&fp), None))
            .collect();
        println!("[{}]", items.join(","));
        return;
    }

    let real_dir = if target_dir == "trash://" {
        format!("{}/.local/share/Trash/files", home_dir())
    } else {
        target_dir.to_string()
    };

    match fs::read_dir(&real_dir) {
        Ok(rd) => {
            let mut items = Vec::new();
            for entry in rd.flatten() {
                let fname = entry.file_name();
                let name_str = fname.to_string_lossy();
                if !show_hidden && name_str.starts_with('.') {
                    continue;
                }
                items.push(item_to_json(&entry.path(), Some(&name_str)));
            }
            println!("[{}]", items.join(","));
        }
        Err(e) => {
            println!("[{{\"error\":{}}}]", json_escape(&e.to_string()));
        }
    }
}

fn cmd_mounts() {
    let user = env::var("USER").unwrap_or_else(|_| "lex".to_string());
    let roots = [format!("/run/media/{}", user), "/media".into(), "/mnt".into()];
    let mut out = Vec::new();
    for r in roots {
        if let Ok(rd) = fs::read_dir(&r) {
            let mut names: Vec<String> = rd
                .flatten()
                .filter(|e| e.path().is_dir())
                .map(|e| e.file_name().to_string_lossy().to_string())
                .collect();
            names.sort();
            for name in names {
                let full = format!("{}/{}", r, name);
                let icon = if name.to_lowercase().contains("iso") { "album" } else { "usb" };
                out.push(format!(
                    "{{\"name\":{},\"path\":{},\"icon\":{}}}",
                    json_escape(&name),
                    json_escape(&full),
                    json_escape(icon)
                ));
            }
        }
    }
    println!("[{}]", out.join(","));
}

fn unique_dest_path(dest_dir: &Path, base_name: &str, is_dir: bool) -> PathBuf {
    let cand = dest_dir.join(base_name);
    if !cand.exists() {
        return cand;
    }
    let (stem, ext) = if is_dir {
        (base_name.to_string(), String::new())
    } else if let Some(dot) = base_name.rfind('.') {
        if dot > 0 {
            (base_name[..dot].to_string(), base_name[dot..].to_string())
        } else {
            (base_name.to_string(), String::new())
        }
    } else {
        (base_name.to_string(), String::new())
    };
    let mut n = 1;
    loop {
        let suffix = if n == 1 { " (copy)".to_string() } else { format!(" (copy {})", n) };
        let c = dest_dir.join(format!("{}{}{}", stem, suffix, ext));
        if !c.exists() {
            return c;
        }
        n += 1;
    }
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> std::io::Result<()> {
    fs::create_dir_all(dst)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let s = entry.path();
        let d = dst.join(entry.file_name());
        let lm = fs::symlink_metadata(&s)?;
        if lm.file_type().is_symlink() {
            if let Ok(target) = fs::read_link(&s) {
                let _ = fs::remove_file(&d);
                let _ = std::os::unix::fs::symlink(target, &d);
            }
        } else if lm.is_dir() {
            copy_dir_recursive(&s, &d)?;
        } else {
            fs::copy(&s, &d)?;
        }
    }
    Ok(())
}

fn cmd_check_conflicts(dest_dir: &str, srcs: &[String]) {
    let dest = Path::new(dest_dir);
    let mut out = Vec::new();
    for src_str in srcs {
        let src = Path::new(src_str);
        if !src.exists() {
            continue;
        }
        let Some(base) = src.file_name().and_then(|n| n.to_str()) else { continue; };
        let target = dest.join(base);
        if fs::canonicalize(src).ok() == fs::canonicalize(&target).ok() {
            continue;
        }
        if target.exists() {
            let s_meta = fs::symlink_metadata(src).ok();
            let d_meta = fs::symlink_metadata(&target).ok();
            let s_sz = if src.is_dir() { "Folder".into() } else { s_meta.as_ref().map(|m| human_size(m.size())).unwrap_or_default() };
            let d_sz = if target.is_dir() { "Folder".into() } else { d_meta.as_ref().map(|m| human_size(m.size())).unwrap_or_default() };
            let s_mt = s_meta.as_ref().map(|m| human_date(m.mtime())).unwrap_or_default();
            let d_mt = d_meta.as_ref().map(|m| human_date(m.mtime())).unwrap_or_default();
            out.push(format!(
                "{{\"name\":{},\"srcPath\":{},\"destPath\":{},\"isDir\":{},\"srcSize\":{},\"srcMtime\":{},\"destSize\":{},\"destMtime\":{}}}",
                json_escape(base),
                json_escape(src_str),
                json_escape(&target.to_string_lossy()),
                src.is_dir() && target.is_dir(),
                json_escape(&s_sz),
                json_escape(&s_mt),
                json_escape(&d_sz),
                json_escape(&d_mt),
            ));
        }
    }
    println!("[{}]", out.join(","));
}

fn cmd_paste(dest_dir: &str, is_cut: bool, mode: &str, srcs: &[String]) {
    let dest = Path::new(dest_dir);
    for src_str in srcs {
        let src = Path::new(src_str);
        if !src.exists() {
            continue;
        }
        let Some(base) = src.file_name().and_then(|n| n.to_str()) else { continue; };
        let mut target = dest.join(base);
        let same_path = fs::canonicalize(src).ok() == fs::canonicalize(&target).ok();

        if same_path {
            if is_cut {
                continue;
            }
            target = unique_dest_path(dest, base, src.is_dir());
        } else if target.exists() {
            if mode == "skip" {
                continue;
            } else if mode == "rename" {
                target = unique_dest_path(dest, base, src.is_dir());
            } else if mode == "replace" {
                if src.is_dir() && target.is_dir() {
                    let _ = copy_dir_recursive(src, &target);
                    if is_cut {
                        let _ = fs::remove_dir_all(src);
                    }
                    continue;
                } else if target.is_dir() {
                    let _ = fs::remove_dir_all(&target);
                } else {
                    let _ = fs::remove_file(&target);
                }
            }
        }

        if is_cut {
            if fs::rename(src, &target).is_err() {
                if src.is_dir() {
                    if copy_dir_recursive(src, &target).is_ok() {
                        let _ = fs::remove_dir_all(src);
                    }
                } else if fs::copy(src, &target).is_ok() {
                    let _ = fs::remove_file(src);
                }
            }
        } else if src.is_dir() {
            let _ = copy_dir_recursive(src, &target);
        } else {
            let _ = fs::copy(src, &target);
        }
    }
}

fn cmd_props(target_path: &str) {
    let p = Path::new(target_path);
    let Ok(lm) = fs::symlink_metadata(p) else {
        println!("null");
        return;
    };
    let is_link = lm.file_type().is_symlink();
    let is_dir = lm.is_dir();
    let mode = lm.permissions().mode();
    let is_exec = !is_dir && (mode & 0o111) != 0;
    let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("/").to_string();
    let parent = p.parent().map(|x| x.to_string_lossy().to_string()).unwrap_or_else(|| "/".into());
    let (mut mime_owned, type_label) = {
        let (m, l) = detect_mime_and_label(&name, is_dir, is_exec);
        (m.to_string(), l)
    };
    if mime_owned == "application/octet-stream" && !is_dir {
        if let Ok(out) = Command::new("file").args(["-b", "--mime-type", target_path]).output() {
            let s = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !s.is_empty() {
                mime_owned = s;
            }
        }
    }
    let size_human = if is_dir {
        let count = fs::read_dir(p).map(|rd| rd.count()).unwrap_or(0);
        if let Ok(out) = Command::new("du").args(["-sh", target_path]).stderr(Stdio::null()).output() {
            let du = String::from_utf8_lossy(&out.stdout).split_whitespace().next().unwrap_or("").to_string();
            if !du.is_empty() { format!("{} ({} items)", du, count) } else { format!("{} items", count) }
        } else {
            format!("{} items", count)
        }
    } else {
        format!("{} ({} bytes)", human_size(lm.size()), lm.size())
    };
    let mtime_full = Command::new("date")
        .args(["-d", &format!("@{}", lm.mtime()), "+%Y-%m-%d %H:%M:%S"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_else(|_| human_date(lm.mtime()));

    println!(
        "{{\"name\":{},\"path\":{},\"parent\":{},\"isDir\":{},\"isLink\":{},\"isExec\":{},\"mime\":{},\"typeLabel\":{},\"sizeHuman\":{},\"modeStr\":{},\"mtimeFull\":{}}}",
        json_escape(&name),
        json_escape(target_path),
        json_escape(&parent),
        is_dir,
        is_link,
        is_exec,
        json_escape(&mime_owned),
        json_escape(type_label),
        json_escape(&size_human),
        json_escape(&format_mode(mode, is_dir, is_link)),
        json_escape(&mtime_full),
    );
}

fn all_app_dirs() -> Vec<String> {
    let h = home_dir();
    vec![
        format!("{}/.local/share/applications", h),
        format!("{}/.local/share/flatpak/exports/share/applications", h),
        "/var/lib/flatpak/exports/share/applications".into(),
        "/var/lib/snapd/desktop/applications".into(),
        "/usr/local/share/applications".into(),
        "/usr/share/applications".into(),
    ]
}

struct DesktopApp {
    id: String,
    name: String,
    icon: String,
    cats: Vec<String>,
    mimes: Vec<String>,
    path: String,
}

fn parse_desktop(path: &Path) -> Option<DesktopApp> {
    let f = fs::File::open(path).ok()?;
    let mut in_entry = false;
    let mut name: Option<String> = None;
    let mut icon = String::new();
    let mut has_exec = false;
    let mut nodisplay = false;
    let mut mimes = Vec::new();
    let mut cats = Vec::new();
    for line in BufReader::new(f).lines().flatten() {
        let t = line.trim();
        if t.is_empty() || t.starts_with('#') {
            continue;
        }
        if t.starts_with('[') {
            in_entry = t == "[Desktop Entry]";
            continue;
        }
        if !in_entry {
            continue;
        }
        if let Some((k, v)) = t.split_once('=') {
            match k {
                "Name" if name.is_none() => name = Some(v.trim().to_string()),
                "Icon" if icon.is_empty() => {
                    let iv = v.trim();
                    if !iv.to_lowercase().ends_with(".webp") {
                        icon = iv.to_string();
                    }
                }
                "Exec" => has_exec = true,
                "NoDisplay" | "Hidden" if v.eq_ignore_ascii_case("true") => nodisplay = true,
                "MimeType" => {
                    mimes = v.split(';').map(|s| s.trim().to_lowercase()).filter(|s| !s.is_empty()).collect();
                }
                "Categories" => {
                    cats = v.split(';').map(|s| s.trim().to_lowercase()).filter(|s| !s.is_empty()).collect();
                }
                _ => {}
            }
        }
    }
    let name_val = name?;
    if nodisplay || !has_exec || name_val.is_empty() || name_val.eq_ignore_ascii_case("hidden") {
        return None;
    }
    Some(DesktopApp {
        id: path.file_name()?.to_string_lossy().to_string(),
        name: name_val,
        icon,
        cats,
        mimes,
        path: path.to_string_lossy().to_string(),
    })
}

fn load_all_desktop_apps() -> Vec<DesktopApp> {
    let mut seen: HashMap<String, DesktopApp> = HashMap::new();
    for d in all_app_dirs() {
        if let Ok(rd) = fs::read_dir(&d) {
            for e in rd.flatten() {
                let ep = e.path();
                if ep.extension().and_then(|x| x.to_str()) != Some("desktop") {
                    continue;
                }
                let id = e.file_name().to_string_lossy().to_string();
                if id.to_lowercase().contains("nautilus") || seen.contains_key(&id) {
                    continue;
                }
                if let Some(app) = parse_desktop(&ep) {
                    seen.insert(id, app);
                }
            }
        }
    }
    let mut list: Vec<DesktopApp> = seen.into_values().collect();
    list.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    list
}

fn find_desktop_path(desktop_id: &str) -> Option<PathBuf> {
    for d in all_app_dirs() {
        let cand = Path::new(&d).join(desktop_id);
        if cand.exists() {
            return Some(cand);
        }
    }
    None
}

fn detect_real_mime(file_path: &str) -> (String, &'static str) {
    let p = Path::new(file_path);
    let is_dir = p.is_dir();
    let is_exec = !is_dir && fs::metadata(p).map(|m| (m.permissions().mode() & 0o111) != 0).unwrap_or(false);
    let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
    let (m, type_label) = detect_mime_and_label(name, is_dir, is_exec);
    let mut mime = m.to_string();
    if mime == "application/octet-stream" && p.is_file() {
        if let Ok(out) = Command::new("file").args(["-b", "--mime-type", file_path]).output() {
            let s = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if !s.is_empty() {
                mime = s;
            }
        }
    }
    (mime, type_label)
}

fn mimeapps_path() -> PathBuf {
    PathBuf::from(format!("{}/.config/mimeapps.list", home_dir()))
}

fn read_mimeapps_default(mime: &str) -> Option<String> {
    let content = fs::read_to_string(mimeapps_path()).ok()?;
    let mut in_def = false;
    for line in content.lines() {
        let t = line.trim();
        if t.starts_with('[') {
            in_def = t == "[Default Applications]";
            continue;
        }
        if in_def {
            if let Some((k, v)) = t.split_once('=') {
                if k.trim() == mime {
                    let first = v.split(';').next().unwrap_or("").trim();
                    if !first.is_empty() {
                        return Some(first.to_string());
                    }
                }
            }
        }
    }
    None
}

fn write_mimeapps_defaults(updates: &[(&str, &str)]) {
    let p = mimeapps_path();
    if let Some(parent) = p.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let existing = fs::read_to_string(&p).unwrap_or_default();
    let mut out_lines: Vec<String> = Vec::new();
    let mut in_def = false;
    let mut saw_def = false;
    let mut seen_keys: HashSet<String> = HashSet::new();

    for line in existing.lines() {
        let t = line.trim();
        if t.starts_with('[') {
            if in_def {
                for (k, v) in updates {
                    if !seen_keys.contains(*k) {
                        out_lines.push(format!("{}={}", k, v));
                        seen_keys.insert((*k).to_string());
                    }
                }
            }
            in_def = t == "[Default Applications]";
            if in_def {
                saw_def = true;
            }
            out_lines.push(line.to_string());
            continue;
        }
        if in_def {
            if let Some((k, _)) = t.split_once('=') {
                let kt = k.trim();
                if let Some((_, v)) = updates.iter().find(|(uk, _)| *uk == kt) {
                    out_lines.push(format!("{}={}", kt, v));
                    seen_keys.insert(kt.to_string());
                    continue;
                }
            }
        }
        out_lines.push(line.to_string());
    }

    if !saw_def {
        if !out_lines.is_empty() && !out_lines.last().map(|l| l.is_empty()).unwrap_or(true) {
            out_lines.push(String::new());
        }
        out_lines.push("[Default Applications]".to_string());
        for (k, v) in updates {
            out_lines.push(format!("{}={}", k, v));
        }
    } else if in_def {
        for (k, v) in updates {
            if !seen_keys.contains(*k) {
                out_lines.push(format!("{}={}", k, v));
                seen_keys.insert((*k).to_string());
            }
        }
    }

    let tmp = p.with_extension("list.tmp");
    if fs::write(&tmp, out_lines.join("\n") + "\n").is_ok() {
        let _ = fs::rename(tmp, p);
    }
}

fn query_default_desktop_for_mime(mime: &str) -> String {
    if let Some(d) = read_mimeapps_default(mime) {
        return d;
    }
    Command::new("gio")
        .args(["mime", mime])
        .stderr(Stdio::null())
        .output()
        .ok()
        .and_then(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .find(|l| l.starts_with("Default application for"))
                .and_then(|l| l.split_once(':').map(|(_, r)| r.trim().to_string()))
        })
        .unwrap_or_default()
}

fn cmd_apps(file_path: &str) {
    let (mime, type_label) = detect_real_mime(file_path);
    let mime_low = mime.to_lowercase();
    let default_app = query_default_desktop_for_mime(&mime_low);
    let apps = load_all_desktop_apps();

    let major = mime_low.split_once('/').map(|(a, _)| format!("{}/*", a)).unwrap_or_default();
    let mut rec = Vec::new();
    let mut oth = Vec::new();
    for app in apps {
        let is_def = app.id == default_app;
        let matches = is_def
            || app.mimes.iter().any(|mm| {
                mm == &mime_low
                    || mm == &major
                    || (mime_low.starts_with("text/") && mm == "text/plain")
                    || (mime_low == "text/html" && mm == "x-scheme-handler/http")
            });
        let entry = format!(
            "{{\"id\":{},\"name\":{},\"icon\":{},\"isDefault\":{}}}",
            json_escape(&app.id),
            json_escape(&app.name),
            json_escape(&app.icon),
            is_def
        );
        if matches {
            rec.push((!is_def, app.name.to_lowercase(), entry));
        } else {
            oth.push((app.name.to_lowercase(), entry));
        }
    }
    rec.sort_by(|a, b| a.0.cmp(&b.0).then(a.1.cmp(&b.1)));
    oth.sort_by(|a, b| a.0.cmp(&b.0));

    let rec_json: Vec<String> = rec.into_iter().map(|x| x.2).collect();
    let oth_json: Vec<String> = oth.into_iter().map(|x| x.1).collect();
    println!(
        "{{\"mime\":{},\"typeLabel\":{},\"recommended\":[{}],\"others\":[{}]}}",
        json_escape(&mime_low),
        json_escape(type_label),
        rec_json.join(","),
        oth_json.join(",")
    );
}

fn cmd_open_with(desktop_id: &str, file_path: &str, set_default: bool) {
    if set_default {
        let (mime, _) = detect_real_mime(file_path);
        let _ = Command::new("gio").args(["mime", &mime, desktop_id]).status();
        write_mimeapps_defaults(&[(mime.as_str(), desktop_id)]);
    }
    if let Some(cand) = find_desktop_path(desktop_id) {
        let ok = Command::new("gio")
            .args(["launch", &cand.to_string_lossy(), file_path])
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if ok {
            return;
        }
    }
    let stem = desktop_id.strip_suffix(".desktop").unwrap_or(desktop_id);
    if Command::new("gtk-launch")
        .args([stem, file_path])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
    {
        return;
    }
    let _ = Command::new("xdg-open").arg(file_path).spawn();
}

fn cmd_open_default(file_path: &str) {
    let (mime, _) = detect_real_mime(file_path);
    let def = query_default_desktop_for_mime(&mime.to_lowercase());
    if !def.is_empty() && find_desktop_path(&def).is_some() {
        cmd_open_with(&def, file_path, false);
        return;
    }
    let _ = Command::new("xdg-open").arg(file_path).spawn();
}

struct DefaultCategory {
    key: &'static str,
    label: &'static str,
    icon: &'static str,
    mimes: &'static [&'static str],
    cat_hints: &'static [&'static str],
}

fn default_categories() -> &'static [DefaultCategory] {
    &[
        DefaultCategory {
            key: "browser",
            label: "Web Browser & Links",
            icon: "language",
            mimes: &[
                "x-scheme-handler/http",
                "x-scheme-handler/https",
                "text/html",
                "application/xhtml+xml",
                "x-scheme-handler/about",
                "x-scheme-handler/unknown",
            ],
            cat_hints: &["webbrowser", "network"],
        },
        DefaultCategory {
            key: "images",
            label: "Images",
            icon: "image",
            mimes: &[
                "image/png",
                "image/jpeg",
                "image/jpg",
                "image/webp",
                "image/gif",
                "image/svg+xml",
                "image/bmp",
                "image/avif",
            ],
            cat_hints: &["graphics", "photography", "viewer"],
        },
        DefaultCategory {
            key: "pdf",
            label: "PDF Documents",
            icon: "picture_as_pdf",
            mimes: &["application/pdf"],
            cat_hints: &["office", "viewer"],
        },
        DefaultCategory {
            key: "documents",
            label: "Office & Documents",
            icon: "description",
            mimes: &[
                "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                "application/msword",
                "application/vnd.oasis.opendocument.text",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            ],
            cat_hints: &["office", "wordprocessor"],
        },
        DefaultCategory {
            key: "text",
            label: "Text & Code",
            icon: "code",
            mimes: &[
                "text/plain",
                "text/markdown",
                "application/json",
                "text/x-python",
                "text/x-rust",
                "text/css",
                "application/javascript",
            ],
            cat_hints: &["texteditor", "development", "ide"],
        },
        DefaultCategory {
            key: "video",
            label: "Video",
            icon: "movie",
            mimes: &["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"],
            cat_hints: &["video", "audiovideo", "player"],
        },
        DefaultCategory {
            key: "audio",
            label: "Music & Audio",
            icon: "music_note",
            mimes: &["audio/mpeg", "audio/flac", "audio/ogg", "audio/wav", "audio/mp4"],
            cat_hints: &["audio", "music", "audiovideo"],
        },
        DefaultCategory {
            key: "archives",
            label: "Archives",
            icon: "folder_zip",
            mimes: &[
                "application/zip",
                "application/x-tar",
                "application/gzip",
                "application/x-7z-compressed",
                "application/vnd.rar",
            ],
            cat_hints: &["archiving", "compression", "utility"],
        },
        DefaultCategory {
            key: "files",
            label: "File Manager",
            icon: "folder",
            mimes: &["inode/directory"],
            cat_hints: &["filemanager"],
        },
    ]
}

fn cmd_default_apps() {
    let apps = load_all_desktop_apps();
    let mut cats_json = Vec::new();
    for cat in default_categories() {
        let primary_mime = cat.mimes[0];
        let cur_id = query_default_desktop_for_mime(primary_mime);
        let cur_name = apps
            .iter()
            .find(|a| a.id == cur_id)
            .map(|a| a.name.clone())
            .unwrap_or_else(|| if cur_id.is_empty() { "Not set".into() } else { cur_id.clone() });

        let mut matching = Vec::new();
        let mut others = Vec::new();
        for a in &apps {
            let is_match = a.id == cur_id
                || a.mimes.iter().any(|mm| {
                    cat.mimes.iter().any(|cm| {
                        mm == cm
                            || cm.split_once('/').map(|(maj, _)| mm == &format!("{}/*", maj)).unwrap_or(false)
                    })
                })
                || a.cats.iter().any(|c| cat.cat_hints.iter().any(|h| c == h));
            let obj = format!(
                "{{\"id\":{},\"name\":{},\"icon\":{}}}",
                json_escape(&a.id),
                json_escape(&a.name),
                json_escape(&a.icon)
            );
            if is_match {
                matching.push(obj);
            } else {
                others.push(obj);
            }
        }
        matching.extend(others);

        cats_json.push(format!(
            "{{\"key\":{},\"label\":{},\"icon\":{},\"currentId\":{},\"currentName\":{},\"candidates\":[{}]}}",
            json_escape(cat.key),
            json_escape(cat.label),
            json_escape(cat.icon),
            json_escape(&cur_id),
            json_escape(&cur_name),
            matching.join(",")
        ));
    }
    println!("[{}]", cats_json.join(","));
}

fn cmd_set_default_category(category: &str, desktop_id: &str) {
    let Some(cat) = default_categories().iter().find(|c| c.key == category) else {
        return;
    };
    let pairs: Vec<(&str, &str)> = cat.mimes.iter().map(|m| (*m, desktop_id)).collect();
    for (m, id) in &pairs {
        let _ = Command::new("gio").args(["mime", m, id]).status();
    }
    write_mimeapps_defaults(&pairs);
}

fn cmd_compress(fmt: &str, out_path: &str, paths: &[String]) {
    if paths.is_empty() {
        std::process::exit(1);
    }
    let parent = Path::new(&paths[0]).parent().unwrap_or_else(|| Path::new("/"));
    let names: Vec<String> = paths
        .iter()
        .filter_map(|p| Path::new(p).file_name().and_then(|n| n.to_str()).map(|s| s.to_string()))
        .collect();
    let status = match fmt {
        "zip" => Command::new("zip").arg("-r").arg(out_path).args(&names).current_dir(parent).status(),
        "tar.xz" => Command::new("tar").arg("-cJf").arg(out_path).args(&names).current_dir(parent).status(),
        "tar.gz" => Command::new("tar").arg("-czf").arg(out_path).args(&names).current_dir(parent).status(),
        "7z" => Command::new("7z").arg("a").arg(out_path).args(&names).current_dir(parent).status(),
        _ => std::process::exit(1),
    };
    std::process::exit(status.map(|s| s.code().unwrap_or(1)).unwrap_or(1));
}

fn cmd_restore_trash(trash_file_path: &str) {
    let p = Path::new(trash_file_path);
    let Some(base) = p.file_name().and_then(|n| n.to_str()) else { return; };
    let info_path = format!("{}/.local/share/Trash/info/{}.trashinfo", home_dir(), base);
    let mut dest: Option<String> = None;
    if let Ok(txt) = fs::read_to_string(&info_path) {
        for line in txt.lines() {
            if let Some(rest) = line.strip_prefix("Path=") {
                dest = Some(url_decode(rest.trim()));
                break;
            }
        }
    }
    let mut final_dest = dest.unwrap_or_else(|| format!("{}/Desktop/{}", home_dir(), base));
    if let Some(parent) = Path::new(&final_dest).parent() {
        let _ = fs::create_dir_all(parent);
    }
    if Path::new(&final_dest).exists() {
        final_dest.push_str(".restored");
    }
    if fs::rename(p, &final_dest).is_err() {
        if p.is_dir() {
            if copy_dir_recursive(p, Path::new(&final_dest)).is_ok() {
                let _ = fs::remove_dir_all(p);
            }
        } else if fs::copy(p, &final_dest).is_ok() {
            let _ = fs::remove_file(p);
        }
    }
    let _ = fs::remove_file(&info_path);
}

fn cmd_dir_stamp(target_dir: &str) {
    let real_dir = if target_dir == "trash://" {
        format!("{}/.local/share/Trash/files", home_dir())
    } else if target_dir == "recent://" || target_dir == "starred://" {
        println!("virtual");
        return;
    } else {
        target_dir.to_string()
    };
    let mtime = fs::metadata(&real_dir)
        .and_then(|m| m.modified())
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let count = fs::read_dir(&real_dir).map(|rd| rd.count()).unwrap_or(0);
    println!("{}:{}", mtime, count);
}

fn cmd_eject(mount_path: &str) {
    let ok = Command::new("gio")
        .args(["mount", "-u", mount_path])
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if !ok {
        let _ = Command::new("umount").arg(mount_path).status();
    }
}

fn cmd_kra_thumb(kra_path: &str) {
    let cache_dir = format!("{}/.cache/thumbnails/kanso", home_dir());
    let _ = fs::create_dir_all(&cache_dir);
    let mut hash: u64 = 14695981039346656037;
    for b in kra_path.as_bytes() {
        hash ^= *b as u64;
        hash = hash.wrapping_mul(1099511628211);
    }
    let out_png = format!("{}/{:016x}.png", cache_dir, hash);
    if !Path::new(&out_png).exists() {
        if let Ok(out) = Command::new("unzip").args(["-p", kra_path, "mergedimage.png"]).output() {
            if out.status.success() && !out.stdout.is_empty() {
                let _ = fs::write(&out_png, &out.stdout);
            }
        }
    }
    if Path::new(&out_png).exists() {
        println!("{}", out_png);
    }
}

fn parse_uri_or_path(s: &str) -> String {
    if let Some(rest) = s.trim().strip_prefix("file://") {
        url_decode(rest)
    } else {
        s.trim().to_string()
    }
}

fn cmd_transfer_uris(dest_dir: &str, is_move: bool, raw_items: &[String]) {
    let mut paths = Vec::new();
    for raw in raw_items {
        for line in raw.lines() {
            let p = parse_uri_or_path(line);
            if !p.is_empty() {
                paths.push(p);
            }
        }
    }
    cmd_paste(dest_dir, is_move, "rename", &paths);
}

fn cmd_v4l2_list() {
    let mut out = Vec::new();
    let mut seen_names: HashSet<String> = HashSet::new();
    if let Ok(rd) = fs::read_dir("/sys/class/video4linux") {
        let mut devs: Vec<String> = rd
            .flatten()
            .map(|e| e.file_name().to_string_lossy().to_string())
            .collect();
        devs.sort();
        let mut candidates: Vec<(String, String, String)> = Vec::new();
        for dev in devs {
            let name_path = format!("/sys/class/video4linux/{}/name", dev);
            let idx_path = format!("/sys/class/video4linux/{}/index", dev);
            let label = fs::read_to_string(&name_path)
                .map(|s| s.trim().to_string())
                .unwrap_or_else(|_| dev.clone());
            let idx = fs::read_to_string(&idx_path)
                .map(|s| s.trim().to_string())
                .unwrap_or_else(|_| "0".to_string());
            candidates.push((dev, label, idx));
        }
        for (dev, label, idx) in &candidates {
            if idx != "0" && candidates.iter().any(|(_, l, i)| l == label && i == "0") {
                continue;
            }
            if !seen_names.insert(label.clone()) {
                continue;
            }
            let dev_node = format!("/dev/{}", dev);
            out.push(format!(
                "{{\"device\":{},\"name\":{}}}",
                json_escape(&dev_node),
                json_escape(label)
            ));
        }
    }
    println!("[{}]", out.join(","));
}

fn srgb_to_linear(c: f64) -> f64 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn linear_to_srgb(c: f64) -> f64 {
    let c = c.clamp(0.0, 1.0);
    if c <= 0.0031308 { 12.92 * c } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 }
}

// Perceptual CIE LCH / HCT-inspired tone mapping in Oklab/OKLCH space
fn rgb_to_oklch(r: u8, g: u8, b: u8) -> (f64, f64, f64) {
    let lr = srgb_to_linear(r as f64 / 255.0);
    let lg = srgb_to_linear(g as f64 / 255.0);
    let lb = srgb_to_linear(b as f64 / 255.0);

    let l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb;
    let m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb;
    let s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb;

    let l_ = l.cbrt();
    let m_ = m.cbrt();
    let s_ = s.cbrt();

    let ok_l = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_;
    let ok_a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
    let ok_b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;

    let c = (ok_a * ok_a + ok_b * ok_b).sqrt();
    let mut h = ok_b.atan2(ok_a).to_degrees();
    if h < 0.0 { h += 360.0; }
    (ok_l, c, h)
}

fn oklch_to_hex(l: f64, c: f64, h_deg: f64) -> String {
    let h = h_deg.to_radians();
    let mut cur_c = c;
    for _ in 0..12 {
        let a = cur_c * h.cos();
        let b = cur_c * h.sin();
        let l_ = l + 0.3963377774 * a + 0.2158037573 * b;
        let m_ = l - 0.1055613458 * a - 0.0638541728 * b;
        let s_ = l - 0.0894841775 * a - 1.2914855480 * b;
        let l3 = l_ * l_ * l_;
        let m3 = m_ * m_ * m_;
        let s3 = s_ * s_ * s_;
        let rr = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3;
        let gg = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3;
        let bb = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3;
        if rr >= -0.002 && rr <= 1.002 && gg >= -0.002 && gg <= 1.002 && bb >= -0.002 && bb <= 1.002 {
            let r8 = (linear_to_srgb(rr) * 255.0).round().clamp(0.0, 255.0) as u8;
            let g8 = (linear_to_srgb(gg) * 255.0).round().clamp(0.0, 255.0) as u8;
            let b8 = (linear_to_srgb(bb) * 255.0).round().clamp(0.0, 255.0) as u8;
            return format!("#{:02x}{:02x}{:02x}", r8, g8, b8);
        }
        cur_c *= 0.88;
    }
    let gray = (linear_to_srgb(l.powi(3)) * 255.0).round().clamp(0.0, 255.0) as u8;
    format!("#{:02x}{:02x}{:02x}", gray, gray, gray)
}

fn extract_seed_rgb(wallpaper_path: &str) -> (u8, u8, u8) {
    if wallpaper_path.is_empty() || !Path::new(wallpaper_path).exists() {
        return (136, 192, 208); // #88c0d0 Nord frost fallback
    }
    if let Ok(out) = Command::new("ffmpeg")
        .args(["-v", "quiet", "-i", wallpaper_path, "-vf", "scale=32:32", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
        .output()
    {
        if out.status.success() && out.stdout.len() >= 3 {
            let mut best_score = -1.0f64;
            let mut best_rgb = (136u8, 192u8, 208u8);
            // Bucket hue into 24 bins (15 deg each) weighted by chroma
            let mut bins = [(0.0f64, 0.0f64, 0.0f64, 0.0f64); 24];
            for chunk in out.stdout.chunks_exact(3) {
                let (r, g, b) = (chunk[0], chunk[1], chunk[2]);
                let (l, c, h) = rgb_to_oklch(r, g, b);
                if l < 0.16 || l > 0.92 || c < 0.035 {
                    continue;
                }
                let bin = (((h % 360.0) / 15.0) as usize).min(23);
                let w = c * (1.0 - (l - 0.58).abs() * 0.6);
                bins[bin].0 += w;
                bins[bin].1 += r as f64 * w;
                bins[bin].2 += g as f64 * w;
                bins[bin].3 += b as f64 * w;
            }
            for &(w, rs, gs, bs) in &bins {
                if w > best_score && w > 0.0 {
                    best_score = w;
                    best_rgb = (
                        (rs / w).round().clamp(0.0, 255.0) as u8,
                        (gs / w).round().clamp(0.0, 255.0) as u8,
                        (bs / w).round().clamp(0.0, 255.0) as u8,
                    );
                }
            }
            return best_rgb;
        }
    }
    (136, 192, 208)
}

fn parse_hex_rgb(s: &str) -> Option<(u8, u8, u8)> {
    let h = s.trim().strip_prefix('#').unwrap_or(s.trim());
    if h.len() != 6 { return None; }
    let r = u8::from_str_radix(&h[0..2], 16).ok()?;
    let g = u8::from_str_radix(&h[2..4], 16).ok()?;
    let b = u8::from_str_radix(&h[4..6], 16).ok()?;
    Some((r, g, b))
}

fn cmd_palette_from_wallpaper(target: &str, mode: &str, accent_override: &str) {
    let trimmed = target.trim();
    let preset_name: String = if trimmed.is_empty()
        || trimmed.eq_ignore_ascii_case("nord")
        || trimmed.ends_with("/Kanso/assets/wallpaper")
        || trimmed.ends_with("/assets/wallpaper")
    {
        "nord".into()
    } else if trimmed.eq_ignore_ascii_case("catppuccin") {
        "catppuccin".into()
    } else if trimmed.eq_ignore_ascii_case("tokyo") {
        "tokyo".into()
    } else if trimmed.eq_ignore_ascii_case("rosepine") {
        "rosepine".into()
    } else {
        "wallpaper".into()
    };

    let (mut sr, mut sg, mut sb) = match preset_name.as_str() {
        "nord" => (136, 192, 208),      // #88c0d0
        "catppuccin" => (137, 180, 250),// #89b4fa
        "tokyo" => (122, 162, 247),     // #7aa2f7
        "rosepine" => (156, 207, 216),  // #9ccfd8
        _ => extract_seed_rgb(trimmed),
    };
    let has_custom_accent = parse_hex_rgb(accent_override).is_some();
    if let Some((ar, ag, ab)) = parse_hex_rgb(accent_override) {
        sr = ar; sg = ag; sb = ab;
    }

    let mut seed_hex = format!("#{:02x}{:02x}{:02x}", sr, sg, sb);
    let (_l, c, h) = rgb_to_oklch(sr, sg, sb);
    let chroma = c.clamp(0.06, 0.16);

    let (
        surface, surface_lowest, surface_low, surface_cont, surface_high, surface_highest,
        on_surface, on_surface_variant,
        mut primary, on_primary, mut primary_cont, mut on_primary_cont,
        mut secondary, mut secondary_cont, mut on_secondary_cont,
        mut tertiary, mut tertiary_cont, mut on_tertiary_cont,
        outline, outline_variant,
        error, error_cont, on_error_cont, success,
    ): (
        String, String, String, String, String, String,
        String, String,
        String, String, String, String,
        String, String, String,
        String, String, String,
        String, String,
        String, String, String, String,
    ) = if mode == "light" {
        let g1 = oklch_to_hex(0.97, 0.008, h);
        let g2 = oklch_to_hex(0.92, 0.012, h);
        let g3 = oklch_to_hex(0.86, 0.014, h);
        let acc = oklch_to_hex(0.48, chroma * 1.05, h);
        let acc_c = oklch_to_hex(0.88, chroma * 0.70, h);
        let on_acc_c = oklch_to_hex(0.20, chroma * 0.90, h);
        (
            g1.clone(), g1.clone(), g1, g2.clone(), g2, g3.clone(),
            oklch_to_hex(0.20, 0.014, h), oklch_to_hex(0.44, 0.016, h),
            acc.clone(), "#ffffff".into(), acc_c.clone(), on_acc_c.clone(),
            acc.clone(), acc_c.clone(), on_acc_c.clone(),
            acc, acc_c, on_acc_c,
            oklch_to_hex(0.55, 0.014, h), g3,
            "#ba1a1a".into(), "#ffdad6".into(), "#410002".into(), "#386a20".into(),
        )
    } else if mode == "pastel" {
        let g1 = oklch_to_hex(0.33, 0.018, h);
        let g2 = oklch_to_hex(0.27, 0.016, h);
        let g3 = oklch_to_hex(0.23, 0.014, h);
        let acc = oklch_to_hex(0.83, chroma * 0.78, h);
        let acc_c = oklch_to_hex(0.39, chroma * 0.55, h);
        let on_acc_c = oklch_to_hex(0.93, 0.03, h);
        (
            g1.clone(), g1.clone(), g1, g2.clone(), g2.clone(), g3.clone(),
            oklch_to_hex(0.93, 0.012, h), oklch_to_hex(0.78, 0.016, h),
            acc.clone(), g2, acc_c.clone(), on_acc_c.clone(),
            acc.clone(), acc_c.clone(), on_acc_c.clone(),
            acc, acc_c, on_acc_c,
            oklch_to_hex(0.62, 0.016, h), g3,
            "#e06c75".into(), "#5c2830".into(), "#ffe0e3".into(), "#b4d69c".into(),
        )
    } else if preset_name == "nord" {
        (
            "#2e3440".into(), "#2e3440".into(), "#2e3440".into(), "#242933".into(), "#242933".into(), "#1d212a".into(),
            "#eceff4".into(), "#b4bece".into(),
            "#88c0d0".into(), "#242933".into(), "#2a3d49".into(), "#eceff4".into(),
            "#88c0d0".into(), "#2a3d49".into(), "#eceff4".into(),
            "#88c0d0".into(), "#2a3d49".into(), "#eceff4".into(),
            "#6d7788".into(), "#1d212a".into(),
            "#e06c75".into(), "#5c2830".into(), "#ffe0e3".into(), "#a3be8c".into(),
        )
    } else if preset_name == "catppuccin" {
        (
            "#2a2b3d".into(), "#2a2b3d".into(), "#2a2b3d".into(), "#1e1e2e".into(), "#1e1e2e".into(), "#171724".into(),
            "#cdd6f4".into(), "#a6adc8".into(),
            "#89b4fa".into(), "#1e1e2e".into(), "#2d3b5e".into(), "#cdd6f4".into(),
            "#89b4fa".into(), "#2d3b5e".into(), "#cdd6f4".into(),
            "#89b4fa".into(), "#2d3b5e".into(), "#cdd6f4".into(),
            "#6c7086".into(), "#171724".into(),
            "#f38ba8".into(), "#5c2839".into(), "#ffd9e2".into(), "#a6e3a1".into(),
        )
    } else if preset_name == "tokyo" {
        (
            "#24283b".into(), "#24283b".into(), "#24283b".into(), "#1a1b26".into(), "#1a1b26".into(), "#14151e".into(),
            "#c0caf5".into(), "#9aa5ce".into(),
            "#7aa2f7".into(), "#1a1b26".into(), "#293856".into(), "#c0caf5".into(),
            "#7aa2f7".into(), "#293856".into(), "#c0caf5".into(),
            "#7aa2f7".into(), "#293856".into(), "#c0caf5".into(),
            "#565f89".into(), "#14151e".into(),
            "#f7768e".into(), "#5e2534".into(), "#ffdbe2".into(), "#9ece6a".into(),
        )
    } else if preset_name == "rosepine" {
        (
            "#232136".into(), "#232136".into(), "#232136".into(), "#191724".into(), "#191724".into(), "#13111c".into(),
            "#e0def4".into(), "#908caa".into(),
            "#9ccfd8".into(), "#191724".into(), "#2d424a".into(), "#e0def4".into(),
            "#9ccfd8".into(), "#2d424a".into(), "#e0def4".into(),
            "#9ccfd8".into(), "#2d424a".into(), "#e0def4".into(),
            "#6e6a86".into(), "#13111c".into(),
            "#eb6f92".into(), "#5e2537".into(), "#ffd9e3".into(), "#9ccfd8".into(),
        )
    } else {
        let g1 = oklch_to_hex(0.32, 0.014, h);
        let g2 = oklch_to_hex(0.26, 0.012, h);
        let g3 = oklch_to_hex(0.22, 0.010, h);
        let acc = oklch_to_hex(0.78, chroma * 0.90, h);
        let acc_c = oklch_to_hex(0.36, chroma * 0.60, h);
        let on_acc_c = oklch_to_hex(0.93, 0.02, h);
        (
            g1.clone(), g1.clone(), g1, g2.clone(), g2.clone(), g3.clone(),
            oklch_to_hex(0.92, 0.008, h), oklch_to_hex(0.75, 0.012, h),
            acc.clone(), g2, acc_c.clone(), on_acc_c.clone(),
            acc.clone(), acc_c.clone(), on_acc_c.clone(),
            acc, acc_c, on_acc_c,
            oklch_to_hex(0.58, 0.012, h), g3,
            "#e06c75".into(), "#5c2830".into(), "#ffe0e3".into(), "#a3be8c".into(),
        )
    };

    if has_custom_accent {
        if mode == "light" {
            primary = oklch_to_hex(0.48, chroma * 1.1, h);
            primary_cont = oklch_to_hex(0.88, chroma * 0.70, h);
            on_primary_cont = oklch_to_hex(0.20, chroma * 0.90, h);
        } else {
            primary = seed_hex.clone();
            primary_cont = oklch_to_hex(0.36, chroma * 0.60, h);
            on_primary_cont = oklch_to_hex(0.93, 0.02, h);
        }
        secondary = primary.clone();
        secondary_cont = primary_cont.clone();
        on_secondary_cont = on_primary_cont.clone();
        tertiary = primary.clone();
        tertiary_cont = primary_cont.clone();
        on_tertiary_cont = on_primary_cont.clone();
    } else if preset_name != "wallpaper" {
        seed_hex = primary.clone();
    }

    let mut map: HashMap<String, String> = HashMap::new();
    map.insert("mode".into(), mode.to_string());
    map.insert("preset".into(), preset_name);
    map.insert("seedHex".into(), seed_hex);
    map.insert("surface".into(), surface);
    map.insert("surfaceContainerLowest".into(), surface_lowest);
    map.insert("surfaceContainerLow".into(), surface_low);
    map.insert("surfaceContainer".into(), surface_cont);
    map.insert("surfaceContainerHigh".into(), surface_high);
    map.insert("surfaceContainerHighest".into(), surface_highest);
    map.insert("onSurface".into(), on_surface);
    map.insert("onSurfaceVariant".into(), on_surface_variant);
    map.insert("primary".into(), primary);
    map.insert("onPrimary".into(), on_primary);
    map.insert("primaryContainer".into(), primary_cont);
    map.insert("onPrimaryContainer".into(), on_primary_cont);
    map.insert("secondary".into(), secondary);
    map.insert("secondaryContainer".into(), secondary_cont);
    map.insert("onSecondaryContainer".into(), on_secondary_cont);
    map.insert("tertiary".into(), tertiary);
    map.insert("tertiaryContainer".into(), tertiary_cont);
    map.insert("onTertiaryContainer".into(), on_tertiary_cont);
    map.insert("outline".into(), outline);
    map.insert("outlineVariant".into(), outline_variant);
    map.insert("error".into(), error);
    map.insert("errorContainer".into(), error_cont);
    map.insert("onErrorContainer".into(), on_error_cont);
    map.insert("success".into(), success);

    write_palette_files(&map);
}

fn load_palette_map() -> HashMap<String, String> {
    let mut map: HashMap<String, String> = HashMap::new();
    let defaults = [
        ("mode", "dark"), ("preset", "nord"), ("seedHex", "#88c0d0"),
        ("surface", "#2e3440"), ("surfaceContainerLowest", "#2e3440"), ("surfaceContainerLow", "#2e3440"),
        ("surfaceContainer", "#242933"), ("surfaceContainerHigh", "#242933"), ("surfaceContainerHighest", "#1d212a"),
        ("onSurface", "#eceff4"), ("onSurfaceVariant", "#b4bece"),
        ("primary", "#88c0d0"), ("onPrimary", "#242933"), ("primaryContainer", "#2a3d49"), ("onPrimaryContainer", "#eceff4"),
        ("secondary", "#88c0d0"), ("secondaryContainer", "#2a3d49"), ("onSecondaryContainer", "#eceff4"),
        ("tertiary", "#88c0d0"), ("tertiaryContainer", "#2a3d49"), ("onTertiaryContainer", "#eceff4"),
        ("outline", "#6d7788"), ("outlineVariant", "#1d212a"),
        ("error", "#e06c75"), ("errorContainer", "#5c2830"), ("onErrorContainer", "#ffe0e3"), ("success", "#a3be8c"),
    ];
    for (k, v) in defaults {
        map.insert(k.to_string(), v.to_string());
    }
    let path = format!("{}/.cache/kanso/palette.json", home_dir());
    if let Ok(txt) = fs::read_to_string(path) {
        for line in txt.lines() {
            let trimmed = line.trim().trim_end_matches(',');
            if let Some(colon) = trimmed.find(':') {
                let k = trimmed[..colon].trim().trim_matches('"');
                let v = trimmed[colon + 1..].trim().trim_matches('"');
                if !k.is_empty() && !v.is_empty() && !v.starts_with('{') {
                    map.insert(k.to_string(), v.to_string());
                }
            }
        }
    }
    map
}

fn write_palette_files(map: &HashMap<String, String>) {
    let get = |k: &str| map.get(k).cloned().unwrap_or_default();
    let json = format!(
        "{{\n  \"mode\": {},\n  \"preset\": {},\n  \"seedHex\": {},\n  \"surface\": {},\n  \"surfaceContainerLowest\": {},\n  \"surfaceContainerLow\": {},\n  \"surfaceContainer\": {},\n  \"surfaceContainerHigh\": {},\n  \"surfaceContainerHighest\": {},\n  \"onSurface\": {},\n  \"onSurfaceVariant\": {},\n  \"primary\": {},\n  \"onPrimary\": {},\n  \"primaryContainer\": {},\n  \"onPrimaryContainer\": {},\n  \"secondary\": {},\n  \"secondaryContainer\": {},\n  \"onSecondaryContainer\": {},\n  \"tertiary\": {},\n  \"tertiaryContainer\": {},\n  \"onTertiaryContainer\": {},\n  \"outline\": {},\n  \"outlineVariant\": {},\n  \"error\": {},\n  \"errorContainer\": {},\n  \"onErrorContainer\": {},\n  \"success\": {}\n}}\n",
        json_escape(&get("mode")), json_escape(&get("preset")), json_escape(&get("seedHex")),
        json_escape(&get("surface")), json_escape(&get("surfaceContainerLowest")), json_escape(&get("surfaceContainerLow")),
        json_escape(&get("surfaceContainer")), json_escape(&get("surfaceContainerHigh")), json_escape(&get("surfaceContainerHighest")),
        json_escape(&get("onSurface")), json_escape(&get("onSurfaceVariant")),
        json_escape(&get("primary")), json_escape(&get("onPrimary")), json_escape(&get("primaryContainer")), json_escape(&get("onPrimaryContainer")),
        json_escape(&get("secondary")), json_escape(&get("secondaryContainer")), json_escape(&get("onSecondaryContainer")),
        json_escape(&get("tertiary")), json_escape(&get("tertiaryContainer")), json_escape(&get("onTertiaryContainer")),
        json_escape(&get("outline")), json_escape(&get("outlineVariant")),
        json_escape(&get("error")), json_escape(&get("errorContainer")), json_escape(&get("onErrorContainer")), json_escape(&get("success")),
    );

    let shell_colors_json = format!(
        "{{\n  \"background\": {},\n  \"on_background\": {},\n  \"surface\": {},\n  \"surface_dim\": {},\n  \"surface_bright\": {},\n  \"surface_container_lowest\": {},\n  \"surface_container_low\": {},\n  \"surface_container\": {},\n  \"surface_container_high\": {},\n  \"surface_container_highest\": {},\n  \"surface_variant\": {},\n  \"surface_tint\": {},\n  \"on_surface\": {},\n  \"on_surface_variant\": {},\n  \"outline\": {},\n  \"outline_variant\": {},\n  \"primary\": {},\n  \"on_primary\": {},\n  \"primary_container\": {},\n  \"on_primary_container\": {},\n  \"secondary\": {},\n  \"on_secondary\": {},\n  \"secondary_container\": {},\n  \"on_secondary_container\": {},\n  \"tertiary\": {},\n  \"on_tertiary\": {},\n  \"tertiary_container\": {},\n  \"on_tertiary_container\": {},\n  \"error\": {},\n  \"on_error\": {},\n  \"error_container\": {},\n  \"on_error_container\": {},\n  \"success\": {},\n  \"on_success\": {},\n  \"success_container\": {},\n  \"on_success_container\": {},\n  \"inverse_surface\": {},\n  \"inverse_on_surface\": {},\n  \"inverse_primary\": {},\n  \"scrim\": \"#000000\",\n  \"shadow\": \"#000000\"\n}}\n",
        json_escape(&get("surface")), json_escape(&get("onSurface")),
        json_escape(&get("surface")), json_escape(&get("surfaceContainerLow")), json_escape(&get("surfaceContainerHighest")),
        json_escape(&get("surfaceContainerLowest")), json_escape(&get("surfaceContainerLow")), json_escape(&get("surfaceContainer")),
        json_escape(&get("surfaceContainerHigh")), json_escape(&get("surfaceContainerHighest")),
        json_escape(&get("surfaceContainerHigh")), json_escape(&get("primary")),
        json_escape(&get("onSurface")), json_escape(&get("onSurfaceVariant")),
        json_escape(&get("outline")), json_escape(&get("outlineVariant")),
        json_escape(&get("primary")), json_escape(&get("onPrimary")),
        json_escape(&get("primaryContainer")), json_escape(&get("onPrimaryContainer")),
        json_escape(&get("secondary")), json_escape(&get("onPrimary")),
        json_escape(&get("secondaryContainer")), json_escape(&get("onSecondaryContainer")),
        json_escape(&get("tertiary")), json_escape(&get("onPrimary")),
        json_escape(&get("tertiaryContainer")), json_escape(&get("onTertiaryContainer")),
        json_escape(&get("error")), json_escape(&get("onPrimary")),
        json_escape(&get("errorContainer")), json_escape(&get("onErrorContainer")),
        json_escape(&get("success")), json_escape(&get("onPrimary")),
        json_escape(&get("surfaceContainerHigh")), json_escape(&get("onSurface")),
        json_escape(&get("onSurface")), json_escape(&get("surface")), json_escape(&get("secondaryContainer")),
    );

    let cache_dir = format!("{}/.cache/kanso", home_dir());
    let _ = fs::create_dir_all(&cache_dir);
    let _ = fs::write(format!("{}/palette.json", cache_dir), &json);

    let shell_dir = format!("{}/.local/state/quickshell/user/generated", home_dir());
    let _ = fs::create_dir_all(&shell_dir);
    let _ = fs::write(format!("{}/colors.json", shell_dir), &shell_colors_json);

    print!("{}", json);
}

fn cmd_set_palette_token(token_key: &str, hex_val: &str) {
    let Some((r, g, b)) = parse_hex_rgb(hex_val) else {
        eprintln!("Invalid hex color: {}", hex_val);
        std::process::exit(2);
    };
    let normalized = format!("#{:02x}{:02x}{:02x}", r, g, b);
    let mut map = load_palette_map();
    map.insert("preset".into(), "custom".into());

    match token_key {
        "base" | "surface" => {
            if token_key == "base" {
                map.insert("surface".into(), normalized.clone());
                map.insert("surfaceContainerLowest".into(), normalized.clone());
                map.insert("surfaceContainerLow".into(), normalized);
            } else {
                map.insert("surfaceContainer".into(), normalized.clone());
                map.insert("surfaceContainerHigh".into(), normalized.clone());
                map.insert("onPrimary".into(), normalized);
            }
        }
        "surfaceHigh" => {
            map.insert("surfaceContainer".into(), normalized.clone());
            map.insert("surfaceContainerHigh".into(), normalized);
        }
        "control" => {
            map.insert("surfaceContainerHighest".into(), normalized.clone());
            map.insert("outlineVariant".into(), normalized);
        }
        "accent" | "primary" => {
            map.insert("primary".into(), normalized.clone());
            map.insert("secondary".into(), normalized.clone());
            map.insert("tertiary".into(), normalized.clone());
            map.insert("seedHex".into(), normalized);
        }
        "accentSoft" | "secondaryContainer" => {
            map.insert("primaryContainer".into(), normalized.clone());
            map.insert("secondaryContainer".into(), normalized.clone());
            map.insert("tertiaryContainer".into(), normalized);
        }
        "text" | "onSurface" => {
            map.insert("onSurface".into(), normalized.clone());
            map.insert("onPrimaryContainer".into(), normalized.clone());
            map.insert("onSecondaryContainer".into(), normalized.clone());
            map.insert("onTertiaryContainer".into(), normalized);
        }
        "muted" | "onSurfaceVariant" => {
            map.insert("onSurfaceVariant".into(), normalized);
        }
        "error" => {
            map.insert("error".into(), normalized);
        }
        "success" => {
            map.insert("success".into(), normalized);
        }
        other => {
            map.insert(other.to_string(), normalized);
        }
    }

    write_palette_files(&map);
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        std::process::exit(1);
    }
    match args[1].as_str() {
        "list" => cmd_list(&args[2], args.get(3).map(|s| s == "1").unwrap_or(false)),
        "add-recent" => if args.len() >= 3 { cmd_add_recent(&args[2]); },
        "dir-stamp" => cmd_dir_stamp(&args[2]),
        "eject" => cmd_eject(&args[2]),
        "kra-thumb" => cmd_kra_thumb(&args[2]),
        "move-files" => cmd_transfer_uris(&args[2], true, &args[3..]),
        "copy-files" => cmd_transfer_uris(&args[2], false, &args[3..]),
        "v4l2-list" => cmd_v4l2_list(),
        "palette-from-wallpaper" => cmd_palette_from_wallpaper(
            args.get(2).map(String::as_str).unwrap_or(""),
            args.get(3).map(String::as_str).unwrap_or("dark"),
            args.get(4).map(String::as_str).unwrap_or(""),
        ),
        "set-palette-token" => cmd_set_palette_token(
            args.get(2).map(String::as_str).unwrap_or("accent"),
            args.get(3).map(String::as_str).unwrap_or("#88c0d0"),
        ),
        "mounts" => cmd_mounts(),
        "get-starred" => {
            let items: Vec<String> = load_starred().into_iter().map(|s| json_escape(&s)).collect();
            println!("[{}]", items.join(","));
        }
        "toggle-star" => {
            let mut arr = load_starred();
            let target = &args[2];
            if let Some(pos) = arr.iter().position(|x| x == target) {
                arr.remove(pos);
            } else {
                arr.push(target.clone());
            }
            save_starred(&arr);
            let items: Vec<String> = arr.into_iter().map(|s| json_escape(&s)).collect();
            println!("[{}]", items.join(","));
        }
        "check-conflicts" => cmd_check_conflicts(&args[2], &args[3..]),
        "paste" => cmd_paste(&args[2], args[3] == "1", &args[4], &args[5..]),
        "props" => cmd_props(&args[2]),
        "apps" => cmd_apps(&args[2]),
        "open-with" => cmd_open_with(&args[2], &args[3], args.get(4).map(|s| s == "1").unwrap_or(false)),
        "open-default" => if args.len() >= 3 { cmd_open_default(&args[2]); },
        "default-apps" => cmd_default_apps(),
        "set-default-category" => if args.len() >= 4 { cmd_set_default_category(&args[2], &args[3]); },
        "compress" => cmd_compress(&args[2], &args[3], &args[4..]),
        "restore-trash" => cmd_restore_trash(&args[2]),
        _ => std::process::exit(1),
    }
}
