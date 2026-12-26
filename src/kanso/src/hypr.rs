//! Shared sub-millisecond Hyprland UNIX socket IPC helpers.

use serde::de::DeserializeOwned;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

pub fn socket_path(name: &str) -> Option<PathBuf> {
    let runtime = std::env::var("XDG_RUNTIME_DIR").ok()?;
    if runtime.is_empty() {
        return None;
    }
    let hypr_dir = PathBuf::from(&runtime).join("hypr");
    if let Ok(sig) = std::env::var("HYPRLAND_INSTANCE_SIGNATURE") {
        if !sig.is_empty() {
            let p = hypr_dir.join(sig).join(name);
            if p.exists() {
                return Some(p);
            }
        }
    }
    // Fallback for systemd --user services started before HYPRLAND_INSTANCE_SIGNATURE is imported
    let mut best: Option<(std::time::SystemTime, PathBuf)> = None;
    for entry in std::fs::read_dir(&hypr_dir).ok()?.flatten() {
        let candidate = entry.path().join(name);
        if !candidate.exists() {
            continue;
        }
        let mtime = entry
            .metadata()
            .and_then(|m| m.modified())
            .unwrap_or(std::time::SystemTime::UNIX_EPOCH);
        if best.as_ref().map(|(t, _)| mtime > *t).unwrap_or(true) {
            best = Some((mtime, candidate));
        }
    }
    best.map(|(_, p)| p)
}

/// Send a raw command/query over Hyprland's `.socket.sock` without spawning `hyprctl`.
pub fn ipc_raw(payload: &str) -> Option<String> {
    let path = socket_path(".socket.sock")?;
    let mut stream = UnixStream::connect(path).ok()?;
    let timeout = Some(Duration::from_millis(800));
    let _ = stream.set_read_timeout(timeout);
    let _ = stream.set_write_timeout(timeout);
    stream.write_all(payload.as_bytes()).ok()?;
    let mut out = String::new();
    stream.read_to_string(&mut out).ok()?;
    Some(out)
}

pub fn ipc_json<T: DeserializeOwned>(cmd: &str) -> Option<T> {
    let raw = ipc_raw(&format!("j/{cmd}"))?;
    serde_json::from_str(&raw).ok()
}

/// Execute a Hyprland 0.57+ Lua dispatcher expression (`hl.dsp.*`).
pub fn dispatch(lua_expr: &str) -> bool {
    ipc_raw(&format!("dispatch {lua_expr}")).is_some()
}
