use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::ptr;
use std::sync::OnceLock;

const RTLD_NEXT: *mut c_void = (-1isize) as *mut c_void;
const RTLD_DEFAULT: *mut c_void = ptr::null_mut();

extern "C" {
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
}

unsafe fn sym(handle: *mut c_void, name: &[u8]) -> Option<*mut c_void> {
    let p = dlsym(handle, name.as_ptr() as *const c_char);
    if p.is_null() {
        None
    } else {
        Some(p)
    }
}

struct BrandInfo {
    name: CString,
    icon: CString,
}

fn is_supported_brand_target(exe: &str) -> bool {
    let lower = exe.to_lowercase();
    lower.contains("nautilus")
        || lower.contains("texteditor")
        || lower.contains("text-editor")
        || lower.contains("calculator")
        || lower.contains("loupe")
        || lower.contains("papers")
        || lower.contains("snapshot")
}

fn resolve_brand() -> Option<&'static BrandInfo> {
    static BRAND: OnceLock<Option<BrandInfo>> = OnceLock::new();
    BRAND
        .get_or_init(|| {
            let exe = std::env::current_exe()
                .ok()
                .and_then(|p| p.file_name().map(|s| s.to_string_lossy().into_owned()))
                .unwrap_or_default();

            // Never override application name/dialogs for child processes (bwrap, thumbnailers, etc.)
            if !is_supported_brand_target(&exe) {
                return None;
            }

            if let (Ok(n), Ok(i)) = (std::env::var("KANSO_APP_NAME"), std::env::var("KANSO_APP_ICON"))
            {
                if !n.is_empty() && !i.is_empty() {
                    return Some(BrandInfo {
                        name: CString::new(n).ok()?,
                        icon: CString::new(i).ok()?,
                    });
                }
            }

            // Fallback: detect by executable/prgname
            let prg = unsafe {
                type GetPrg = unsafe extern "C" fn() -> *const c_char;
                if let Some(f) = sym(RTLD_DEFAULT, b"g_get_prgname\0") {
                    let f: GetPrg = std::mem::transmute(f);
                    let p = f();
                    if !p.is_null() {
                        CStr::from_ptr(p).to_string_lossy().into_owned()
                    } else {
                        String::new()
                    }
                } else {
                    String::new()
                }
            };

            let exe = std::env::current_exe()
                .ok()
                .and_then(|p| p.file_name().map(|s| s.to_string_lossy().into_owned()))
                .unwrap_or_default();

            let key = if !prg.is_empty() { &prg } else { &exe };
            let lower = key.to_lowercase();

            let mapped = if lower.contains("nautilus") {
                Some(("Kanso Files", "kanso-files"))
            } else if lower.contains("texteditor") || lower.contains("text-editor") {
                Some(("Kanso Editor", "kanso-editor"))
            } else if lower.contains("calculator") {
                Some(("Kanso Calculator", "kanso-calculator"))
            } else if lower.contains("loupe") {
                Some(("Kanso Image Viewer", "kanso-image-viewer"))
            } else if lower.contains("papers") {
                Some(("Kanso Document Viewer", "kanso-document-viewer"))
            } else if lower.contains("snapshot") {
                Some(("Kanso Camera", "kanso-camera"))
            } else {
                None
            };

            mapped.and_then(|(n, i)| {
                Some(BrandInfo {
                    name: CString::new(n).ok()?,
                    icon: CString::new(i).ok()?,
                })
            })
        })
        .as_ref()
}

fn rewrite_title(orig: &str, kanso_name: &str) -> Option<CString> {
    const ORIG_NAMES: &[&str] = &[
        "Text Editor",
        "GNOME Text Editor",
        "Calculator",
        "Image Viewer",
        "Loupe",
        "Document Viewer",
        "Papers",
        "Camera",
        "Snapshot",
        "Files",
        "Nautilus",
    ];

    for &target in ORIG_NAMES {
        if orig == target {
            return CString::new(kanso_name).ok();
        }
        for sep in [" - ", " — ", " – "] {
            let suffix = format!("{sep}{target}");
            if let Some(prefix) = orig.strip_suffix(&suffix) {
                return CString::new(format!("{prefix}{sep}{kanso_name}")).ok();
            }
        }
    }
    None
}

unsafe fn is_gtype(obj: *mut c_void, type_fn: &[u8]) -> bool {
    if obj.is_null() {
        return false;
    }
    type GetTypeFn = unsafe extern "C" fn() -> usize;
    type IsAFn = unsafe extern "C" fn(*mut c_void, usize) -> c_int;
    let Some(tf) = sym(RTLD_DEFAULT, type_fn) else {
        return false;
    };
    let Some(is_a) = sym(RTLD_DEFAULT, b"g_type_check_instance_is_a\0") else {
        return false;
    };
    let tf: GetTypeFn = std::mem::transmute(tf);
    let is_a: IsAFn = std::mem::transmute(is_a);
    is_a(obj, tf()) != 0
}

unsafe fn brand_about_dialog(dialog: *mut c_void, brand: &BrandInfo) {
    type SetStr = unsafe extern "C" fn(*mut c_void, *const c_char);
    type SetStrV = unsafe extern "C" fn(*mut c_void, *const *const c_char);

    let call_str = |sym_name: &[u8], val: *const c_char| {
        if let Some(f) = sym(RTLD_DEFAULT, sym_name) {
            let f: SetStr = std::mem::transmute(f);
            f(dialog, val);
        }
    };
    let call_strv = |sym_name: &[u8], val: *const *const c_char| {
        if let Some(f) = sym(RTLD_DEFAULT, sym_name) {
            let f: SetStrV = std::mem::transmute(f);
            f(dialog, val);
        }
    };

    let dev_name = c"Kanso DE";
    let devs: [*const c_char; 2] = [c"Kanso Desktop Team".as_ptr(), ptr::null()];
    let designers: [*const c_char; 2] = [c"Kanso Material You".as_ptr(), ptr::null()];
    let copyright = c"© 2026 Kanso DE";
    let website = c"https://github.com/kansode";
    let empty = c"";

    call_str(
        b"adw_about_dialog_set_application_name\0",
        brand.name.as_ptr(),
    );
    call_str(
        b"adw_about_dialog_set_application_icon\0",
        brand.icon.as_ptr(),
    );
    call_str(b"adw_about_dialog_set_developer_name\0", dev_name.as_ptr());
    call_strv(b"adw_about_dialog_set_developers\0", devs.as_ptr());
    call_strv(b"adw_about_dialog_set_designers\0", designers.as_ptr());
    call_str(b"adw_about_dialog_set_copyright\0", copyright.as_ptr());
    call_str(b"adw_about_dialog_set_website\0", website.as_ptr());
    call_str(b"adw_about_dialog_set_issue_url\0", empty.as_ptr());
    call_str(b"adw_about_dialog_set_support_url\0", empty.as_ptr());
}

unsafe fn brand_about_window(win: *mut c_void, brand: &BrandInfo) {
    type SetStr = unsafe extern "C" fn(*mut c_void, *const c_char);
    type SetStrV = unsafe extern "C" fn(*mut c_void, *const *const c_char);

    let call_str = |sym_name: &[u8], val: *const c_char| {
        if let Some(f) = sym(RTLD_DEFAULT, sym_name) {
            let f: SetStr = std::mem::transmute(f);
            f(win, val);
        }
    };
    let call_strv = |sym_name: &[u8], val: *const *const c_char| {
        if let Some(f) = sym(RTLD_DEFAULT, sym_name) {
            let f: SetStrV = std::mem::transmute(f);
            f(win, val);
        }
    };

    let dev_name = c"Kanso DE";
    let devs: [*const c_char; 2] = [c"Kanso Desktop Team".as_ptr(), ptr::null()];
    let copyright = c"© 2026 Kanso DE";
    let website = c"https://github.com/kansode";
    let empty = c"";

    call_str(
        b"adw_about_window_set_application_name\0",
        brand.name.as_ptr(),
    );
    call_str(
        b"adw_about_window_set_application_icon\0",
        brand.icon.as_ptr(),
    );
    call_str(b"adw_about_window_set_developer_name\0", dev_name.as_ptr());
    call_strv(b"adw_about_window_set_developers\0", devs.as_ptr());
    call_str(b"adw_about_window_set_copyright\0", copyright.as_ptr());
    call_str(b"adw_about_window_set_website\0", website.as_ptr());
    call_str(b"adw_about_window_set_issue_url\0", empty.as_ptr());
    call_str(b"adw_about_window_set_support_url\0", empty.as_ptr());
}

#[no_mangle]
pub unsafe extern "C" fn g_set_application_name(application_name: *const c_char) {
    type OrigFn = unsafe extern "C" fn(*const c_char);
    let Some(f) = sym(RTLD_NEXT, b"g_set_application_name\0") else {
        return;
    };
    let orig: OrigFn = std::mem::transmute(f);
    if let Some(brand) = resolve_brand() {
        orig(brand.name.as_ptr());
    } else {
        orig(application_name);
    }
}

#[no_mangle]
pub unsafe extern "C" fn g_get_application_name() -> *const c_char {
    if let Some(brand) = resolve_brand() {
        return brand.name.as_ptr();
    }
    type OrigFn = unsafe extern "C" fn() -> *const c_char;
    if let Some(f) = sym(RTLD_NEXT, b"g_get_application_name\0") {
        let orig: OrigFn = std::mem::transmute(f);
        orig()
    } else {
        ptr::null()
    }
}

#[no_mangle]
pub unsafe extern "C" fn gtk_window_set_title(window: *mut c_void, title: *const c_char) {
    type OrigFn = unsafe extern "C" fn(*mut c_void, *const c_char);
    let Some(f) = sym(RTLD_NEXT, b"gtk_window_set_title\0") else {
        return;
    };
    let orig: OrigFn = std::mem::transmute(f);
    if !title.is_null() {
        if let Some(brand) = resolve_brand() {
            let s = CStr::from_ptr(title).to_string_lossy();
            let kname = brand.name.to_string_lossy();
            if let Some(rewritten) = rewrite_title(&s, &kname) {
                orig(window, rewritten.as_ptr());
                return;
            }
        }
    }
    orig(window, title);
}

#[no_mangle]
pub unsafe extern "C" fn gtk_window_present(window: *mut c_void) {
    if let Some(brand) = resolve_brand() {
        if is_gtype(window, b"adw_about_window_get_type\0") {
            brand_about_window(window, brand);
        }
    }
    type OrigFn = unsafe extern "C" fn(*mut c_void);
    if let Some(f) = sym(RTLD_NEXT, b"gtk_window_present\0") {
        let orig: OrigFn = std::mem::transmute(f);
        orig(window);
    }
}

#[no_mangle]
pub unsafe extern "C" fn adw_dialog_present(dialog: *mut c_void, parent: *mut c_void) {
    if let Some(brand) = resolve_brand() {
        if is_gtype(dialog, b"adw_about_dialog_get_type\0") {
            brand_about_dialog(dialog, brand);
        }
    }
    type OrigFn = unsafe extern "C" fn(*mut c_void, *mut c_void);
    if let Some(f) = sym(RTLD_NEXT, b"adw_dialog_present\0") {
        let orig: OrigFn = std::mem::transmute(f);
        orig(dialog, parent);
    }
}
