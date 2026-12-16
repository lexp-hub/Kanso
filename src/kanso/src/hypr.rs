//! Shared sub-millisecond Hyprland UNIX socket IPC helpers.

use serde::de::DeserializeOwned;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

pub fn socket_path(name: &str) -> Option<PathBuf> {
    let runtime = std::env::var("XDG_RUNTIME_DIR").ok()?;
    let sig = std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if runtime.is_empty() || sig.is_empty() {
        return None;
    }
    let p = PathBuf::from(runtime).join("hypr").join(sig).join(name);
    p.exists().then_some(p)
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
