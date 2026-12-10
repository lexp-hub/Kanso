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
        let xbel = format!("{}/.local/share/recently-used.xbel", home_dir());
        let mut entries: Vec<(String, String)> = Vec::new();
        if let Ok(f) = fs::File::open(xbel) {
            for line in BufReader::new(f).lines().flatten() {
                if let Some(pos) = line.find("href=\"file://") {
                    let rest = &line[pos + 13..];
                    if let Some(end) = rest.find('"') {
                        let decoded = url_decode(&rest[..end]);
                        if Path::new(&decoded).exists() {
                            let mod_ts = line
                                .find("modified=\"")
                                .and_then(|mp| {
                                    let mr = &line[mp + 10..];
                                    mr.find('"').map(|me| mr[..me].to_string())
                                })
                                .unwrap_or_default();
                            entries.push((mod_ts, decoded));
                        }
                    }
                }
            }
        }
        entries.sort_by(|a, b| b.0.cmp(&a.0));
        let mut seen = HashSet::new();
        let mut items = Vec::new();
        for (_, fp) in entries {
            if seen.insert(fp.clone()) {
                items.push(item_to_json(Path::new(&fp), None));
                if items.len() >= 60 {
                    break;
                }
            }
        }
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

struct DesktopApp {
    id: String,
    name: String,
    mimes: Vec<String>,
}

fn parse_desktop(path: &Path) -> Option<DesktopApp> {
    let f = fs::File::open(path).ok()?;
    let mut in_entry = false;
    let mut name: Option<String> = None;
    let mut has_exec = false;
    let mut nodisplay = false;
    let mut mimes = Vec::new();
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
                "Name" if name.is_none() => name = Some(v.to_string()),
                "Exec" => has_exec = true,
                "NoDisplay" | "Hidden" if v.eq_ignore_ascii_case("true") => nodisplay = true,
                "MimeType" => {
                    mimes = v.split(';').map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect();
                }
                _ => {}
            }
        }
    }
    if nodisplay || !has_exec {
        return None;
    }
    Some(DesktopApp {
        id: path.file_name()?.to_string_lossy().to_string(),
        name: name?,
        mimes,
    })
}

fn cmd_apps(file_path: &str) {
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
    let default_app = Command::new("gio")
        .args(["mime", &mime])
        .stderr(Stdio::null())
        .output()
        .ok()
        .and_then(|o| {
            String::from_utf8_lossy(&o.stdout)
                .lines()
                .find(|l| l.starts_with("Default application for"))
                .and_then(|l| l.split_once(':').map(|(_, r)| r.trim().to_string()))
        })
        .unwrap_or_default();

    let dirs = [
        format!("{}/.local/share/applications", home_dir()),
        "/usr/local/share/applications".into(),
        "/usr/share/applications".into(),
    ];
    let mut seen: HashMap<String, DesktopApp> = HashMap::new();
    for d in dirs {
        if let Ok(rd) = fs::read_dir(&d) {
            for e in rd.flatten() {
                let ep = e.path();
                if ep.extension().and_then(|x| x.to_str()) != Some("desktop") {
                    continue;
                }
                let id = e.file_name().to_string_lossy().to_string();
                if id == "kanso-files.desktop" || id.to_lowercase().contains("nautilus") || seen.contains_key(&id) {
                    continue;
                }
                if let Some(app) = parse_desktop(&ep) {
                    seen.insert(id, app);
                }
            }
        }
    }

    let major = mime.split_once('/').map(|(a, _)| format!("{}/*", a)).unwrap_or_default();
    let mut rec = Vec::new();
    let mut oth = Vec::new();
    for app in seen.into_values() {
        let is_def = app.id == default_app;
        let matches = is_def
            || app.mimes.iter().any(|mm| mm == &mime || mm == &major || (mime.starts_with("text/") && mm == "text/plain"));
        let entry = format!(
            "{{\"id\":{},\"name\":{},\"isDefault\":{}}}",
            json_escape(&app.id),
            json_escape(&app.name),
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
        json_escape(&mime),
        json_escape(type_label),
        rec_json.join(","),
        oth_json.join(",")
    );
}

fn cmd_open_with(desktop_id: &str, file_path: &str, set_default: bool) {
    if set_default {
        let p = Path::new(file_path);
        let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
        let (mime, _) = detect_mime_and_label(name, p.is_dir(), false);
        let _ = Command::new("gio").args(["mime", mime, desktop_id]).status();
    }
    let dirs = [
        format!("{}/.local/share/applications", home_dir()),
        "/usr/local/share/applications".into(),
        "/usr/share/applications".into(),
    ];
    for d in dirs {
        let cand = Path::new(&d).join(desktop_id);
        if cand.exists() {
            if Command::new("gio").args(["launch", &cand.to_string_lossy(), file_path]).status().map(|s| s.success()).unwrap_or(false) {
                return;
            }
        }
    }
    let _ = Command::new("xdg-open").arg(file_path).spawn();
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

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        std::process::exit(1);
    }
    match args[1].as_str() {
        "list" => cmd_list(&args[2], args.get(3).map(|s| s == "1").unwrap_or(false)),
        "dir-stamp" => cmd_dir_stamp(&args[2]),
        "eject" => cmd_eject(&args[2]),
        "kra-thumb" => cmd_kra_thumb(&args[2]),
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
        "compress" => cmd_compress(&args[2], &args[3], &args[4..]),
        "restore-trash" => cmd_restore_trash(&args[2]),
        _ => std::process::exit(1),
    }
}
