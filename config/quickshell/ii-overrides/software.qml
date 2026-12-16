//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Software"
    currentPage: 0

    property string sourceFilter: "ALL" // ALL | RPM | FLATPAK | SNAP | APPIMAGE | WEBAPP | STEAM | LOCAL
    property bool showCliPackages: false
    property string installedQuery: ""
    property string searchQuery: ""

    property bool loadingInstalled: true
    property bool searching: false
    property bool checkingUpdates: true
    property var installedApps: []
    property var searchResults: []
    property var updateItems: []
    property string discoverHeader: "Trending on Flathub"
    property string statusBanner: ""
    property var pendingLocalDelete: null

    Component.onCompleted: {
        installedProc.running = true;
        loadCollection("trending", "Trending on Flathub");
        deferredUpdatesTimer.start();
    }

    Timer {
        id: deferredUpdatesTimer
        interval: 650
        repeat: false
        onTriggered: updatesProc.running = true
    }

    function loadCollection(kind, label) {
        root.discoverHeader = label;
        root.searching = true;
        trendingProc.collection = kind;
        trendingProc.running = false;
        trendingProc.running = true;
    }

    Process {
        id: installedProc
        command: ["python3", "-c", `
import subprocess, json, os, glob, configparser, shlex
from concurrent.futures import ThreadPoolExecutor

home_dir = os.path.expanduser("~")

def clean_icon(ic):
    ic = (ic or "").strip()
    if ic.lower().endswith(".webp"):
        return "applications-other"
    return ic

def parse_desktop(dp):
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read(dp, encoding="utf-8")
    except Exception:
        return None
    if "Desktop Entry" not in cp:
        return None
    de = cp["Desktop Entry"]
    if de.get("Hidden", "").lower() == "true" or de.get("NoDisplay", "").lower() == "true":
        return None
    if de.get("Type", "Application").strip() not in ("Application", ""):
        return None
    name = de.get("Name", "").strip()
    exec_cmd = de.get("Exec", "").strip()
    if not name or name.lower() == "hidden" or not exec_cmd:
        return None
    return {
        "file": dp,
        "base": os.path.basename(dp),
        "real": os.path.realpath(dp),
        "name": name,
        "exec": exec_cmd,
        "icon": clean_icon(de.get("Icon", "")),
        "summary": (de.get("Comment", "") or de.get("GenericName", "")).strip(),
        "cats": de.get("Categories", "").strip(),
    }

def extract_bin(exec_cmd):
    try:
        toks = shlex.split(exec_cmd)
    except Exception:
        toks = exec_cmd.split()
    i = 0
    while i < len(toks):
        t = toks[i]
        b = os.path.basename(t)
        if b in ("env", "bash", "sh", "zsh") or ("=" in t and not t.startswith("/")):
            i += 1
            continue
        if t.startswith("-"):
            i += 1
            continue
        if t.startswith("%"):
            i += 1
            continue
        return os.path.expanduser(t)
    return ""

def scan_flatpak():
    desktop_meta = {}
    for root_d in ["/var/lib/flatpak/exports/share/applications", os.path.expanduser("~/.local/share/flatpak/exports/share/applications")]:
        for dp in glob.glob(os.path.join(root_d, "*.desktop")):
            parsed = parse_desktop(dp)
            if parsed:
                app_id = parsed["base"][:-8]
                desktop_meta[app_id] = parsed
    res = []
    try:
        out = subprocess.check_output(["flatpak", "list", "--app", "--columns=name,application,version,origin"], text=True, stderr=subprocess.DEVNULL)
        for line in out.strip().splitlines():
            parts = line.split("\\t")
            if len(parts) >= 2:
                app_id = parts[1]
                dm = desktop_meta.get(app_id, {})
                res.append({
                    "name": dm.get("name") or parts[0],
                    "id": app_id,
                    "version": parts[2] if len(parts) > 2 else "",
                    "summary": dm.get("summary") or ("Flatpak (" + (parts[3] if len(parts) > 3 else "flathub") + ")"),
                    "icon": dm.get("icon") or app_id,
                    "source": "FLATPAK",
                    "kindLabel": "Flatpak App",
                    "isApp": True,
                })
    except Exception:
        pass
    return res

def scan_snap():
    desktop_meta = {}
    for dp in glob.glob("/var/lib/snapd/desktop/applications/*.desktop"):
        parsed = parse_desktop(dp)
        if parsed:
            snap_key = parsed["base"].split("_")[0]
            desktop_meta[snap_key] = parsed
    res = []
    try:
        out = subprocess.check_output(["snap", "list"], text=True, stderr=subprocess.DEVNULL)
        for line in out.strip().splitlines()[1:]:
            parts = line.split()
            if len(parts) >= 2 and parts[0] not in ("bare", "core", "core18", "core20", "core22", "core24", "snapd", "gnome-42-2204", "gtk-common-themes"):
                dm = desktop_meta.get(parts[0], {})
                res.append({
                    "name": dm.get("name") or parts[0],
                    "id": parts[0],
                    "version": parts[1],
                    "summary": dm.get("summary") or "Snap Package",
                    "icon": dm.get("icon") or parts[0],
                    "source": "SNAP",
                    "kindLabel": "Snap App",
                    "isApp": True,
                })
    except Exception:
        pass
    return res

def scan_rpm_and_local():
    sys_des = [d for d in (parse_desktop(p) for p in glob.glob("/usr/share/applications/*.desktop")) if d]
    loc_des = [d for d in (parse_desktop(p) for p in glob.glob(os.path.join(home_dir, ".local/share/applications/*.desktop"))) if d]
    sys_by_base = {d["base"]: d for d in sys_des}

    # Resolve owning RPM packages in ONE batched rpm -qf call (~70ms)
    qpaths = [d["file"] for d in sys_des]
    loc_bins = {}
    for d in loc_des:
        b = extract_bin(d["exec"])
        if b.startswith("/") and os.path.exists(b):
            loc_bins[d["file"]] = b
            qpaths.append(b)

    rpm_of_path = {}
    if qpaths:
        res = subprocess.run(["rpm", "-qf", "--qf", "%{NAME}\\t%{VERSION}\\t%{SUMMARY}\\n"] + qpaths, text=True, capture_output=True)
        lines = res.stdout.splitlines()
        if len(lines) == len(qpaths):
            for p, ln in zip(qpaths, lines):
                if "\\t" in ln and "not owned" not in ln:
                    pts = ln.split("\\t", 2)
                    rpm_of_path[p] = (pts[0], pts[1], pts[2] if len(pts) > 2 else "")

    gui_rpm_pkgs = {}
    for d in sys_des:
        info = rpm_of_path.get(d["file"])
        if not info:
            continue
        pkg, ver, summ = info
        if pkg not in gui_rpm_pkgs:
            gui_rpm_pkgs[pkg] = {
                "name": d["name"],
                "id": pkg,
                "version": ver,
                "summary": d["summary"] or summ,
                "icon": d["icon"] or pkg,
                "source": "RPM",
                "kindLabel": "System App",
                "isApp": True,
            }

    local_items = []
    for d in loc_des:
        fn = d["base"]
        if fn.startswith("org.kansode."):
            continue
        low_exec = d["exec"].lower()
        real_p = d["real"]
        # Skip Flatpak & Snap entries (handled cleanly by scan_flatpak / scan_snap)
        if "flatpak run" in low_exec or "/.var/app/" in real_p or "/flatpak/" in real_p or "/snap/" in low_exec or "/snap/" in real_p:
            continue

        # Check Web App (--app-id= from Chrome/Brave/Chromium) BEFORE binary RPM check
        if "--app-id=" in low_exec:
            local_items.append({
                "name": d["name"],
                "id": fn,
                "version": "Web App",
                "summary": "Browser Web Application",
                "icon": d["icon"] or "web",
                "source": "WEBAPP",
                "kindLabel": "Web App",
                "desktopPath": d["file"],
                "appImagePath": "",
                "isApp": True,
            })
            continue

        # Check Steam game shortcut
        if "steam://rungameid" in low_exec or low_exec.startswith("steam "):
            local_items.append({
                "name": d["name"],
                "id": fn,
                "version": "Steam",
                "summary": "Steam Game / Application",
                "icon": d["icon"] or "sports_esports",
                "source": "STEAM",
                "kindLabel": "Steam Game",
                "desktopPath": d["file"],
                "appImagePath": "",
                "isApp": True,
            })
            continue

        # Check AppImage
        appimage_path = ""
        for tok in d["exec"].replace('"', ' ').split():
            exp = os.path.expanduser(tok)
            if tok.lower().endswith(".appimage") and os.path.exists(exp):
                appimage_path = exp
                break
        if appimage_path:
            local_items.append({
                "name": d["name"],
                "id": fn,
                "version": "AppImage",
                "summary": os.path.basename(appimage_path),
                "icon": d["icon"] or "deployed_code",
                "source": "APPIMAGE",
                "kindLabel": "AppImage",
                "desktopPath": d["file"],
                "appImagePath": appimage_path if appimage_path.startswith(home_dir) else "",
                "isApp": True,
            })
            continue

        # If this local .desktop file overrides a /usr/share/applications file or points to an RPM binary -> tag as RPM!
        bin_p = loc_bins.get(d["file"], "")
        bin_rpm = rpm_of_path.get(bin_p) if bin_p else None
        if fn in sys_by_base:
            sys_info = rpm_of_path.get(sys_by_base[fn]["file"])
            if sys_info:
                bin_rpm = sys_info
        if bin_rpm and bin_rpm[0] not in ("bash", "coreutils", "sh", "flatpak", "xdg-utils"):
            pkg, ver, summ = bin_rpm
            if pkg not in gui_rpm_pkgs:
                gui_rpm_pkgs[pkg] = {
                    "name": d["name"],
                    "id": pkg,
                    "version": ver,
                    "summary": d["summary"] or summ,
                    "icon": d["icon"] or pkg,
                    "source": "RPM",
                    "kindLabel": "System App",
                    "isApp": True,
                }
            elif d["icon"]:
                gui_rpm_pkgs[pkg]["icon"] = d["icon"]
            continue

        # Genuine standalone local app (Antigravity, Affinity Suite, Packet Tracer, etc.)
        local_items.append({
            "name": d["name"],
            "id": fn,
            "version": "Standalone",
            "summary": d["summary"] or os.path.basename(bin_p or d["exec"]),
            "icon": d["icon"] or "apps",
            "source": "LOCAL",
            "kindLabel": "Local App",
            "desktopPath": d["file"],
            "appImagePath": "",
            "isApp": True,
        })

    # Fast RPM CLI / user-installed packages (~50ms via rpm -qa instead of slow dnf repoquery)
    cli_rpm_items = []
    try:
        out = subprocess.check_output(["rpm", "-qa", "--qf", "%{NAME}\\t%{VERSION}\\t%{SUMMARY}\\n"], text=True, stderr=subprocess.DEVNULL)
        for line in out.strip().splitlines():
            pts = line.split("\\t", 2)
            if len(pts) >= 2 and pts[0] not in gui_rpm_pkgs:
                cli_rpm_items.append({
                    "name": pts[0],
                    "id": pts[0],
                    "version": pts[1],
                    "summary": pts[2] if len(pts) > 2 else "",
                    "icon": "",
                    "source": "RPM",
                    "kindLabel": "System Package",
                    "isApp": False,
                })
    except Exception:
        pass

    return list(gui_rpm_pkgs.values()) + local_items + cli_rpm_items

with ThreadPoolExecutor(max_workers=3) as ex:
    f_fp = ex.submit(scan_flatpak)
    f_sn = ex.submit(scan_snap)
    f_rp = ex.submit(scan_rpm_and_local)
    items = f_fp.result() + f_sn.result() + f_rp.result()

items.sort(key=lambda x: (not x.get("isApp", False), x["name"].lower()))
print(json.dumps(items))
` ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingInstalled = false;
                try { root.installedApps = JSON.parse(text); } catch (e) { root.installedApps = []; }
            }
        }
    }

    Process {
        id: trendingProc
        property string collection: "trending"
        command: ["python3", "-c", `
import urllib.request, json, sys, os, time
col = sys.argv[1] if len(sys.argv) > 1 else "trending"
cache_dir = os.path.expanduser("~/.cache/kanso")
os.makedirs(cache_dir, exist_ok=True)
cache_file = os.path.join(cache_dir, f"flathub_{col}.json")

if os.path.isfile(cache_file) and (time.time() - os.path.getmtime(cache_file)) < 900:
    try:
        with open(cache_file, "r") as f:
            data = json.load(f)
            if isinstance(data, list) and len(data) > 0:
                print(json.dumps(data))
                sys.exit(0)
    except Exception:
        pass

url = f"https://flathub.org/api/v2/collection/{col}?page=1&per_page=24"
out = []
try:
    req = urllib.request.Request(url, headers={"User-Agent": "KansoSoftware/1.0"})
    with urllib.request.urlopen(req, timeout=5) as r:
        data = json.loads(r.read().decode("utf-8", "ignore"))
        for h in data.get("hits", []):
            app_id = h.get("app_id", "")
            if not app_id:
                continue
            out.append({
                "name": h.get("name") or app_id,
                "id": app_id,
                "version": "Flathub",
                "summary": h.get("summary") or "",
                "icon": h.get("icon") or "",
                "source": "FLATPAK"
            })
    if out:
        with open(cache_file, "w") as f:
            json.dump(out, f)
except Exception:
    pass
print(json.dumps(out))
`, collection]
        stdout: StdioCollector {
            onStreamFinished: {
                root.searching = false;
                try { root.searchResults = JSON.parse(text); } catch (e) { root.searchResults = []; }
            }
        }
    }

    Process {
        id: searchProc
        property string query: ""
        command: ["python3", "-c", `
import subprocess, urllib.request, json, sys
from concurrent.futures import ThreadPoolExecutor

q = sys.argv[1].strip()
if not q:
    print("[]")
    sys.exit(0)

def search_flathub():
    items = []
    seen = set()
    try:
        req = urllib.request.Request(
            "https://flathub.org/api/v2/search",
            data=json.dumps({"query": q, "hits_per_page": 20}).encode("utf-8"),
            headers={"Content-Type": "application/json", "User-Agent": "KansoSoftware/1.0"},
            method="POST"
        )
        with urllib.request.urlopen(req, timeout=5) as r:
            data = json.loads(r.read().decode("utf-8", "ignore"))
            for h in data.get("hits", []):
                app_id = h.get("app_id", "")
                if app_id and app_id not in seen:
                    seen.add(app_id)
                    items.append({
                        "name": h.get("name") or app_id,
                        "id": app_id,
                        "version": "Flathub",
                        "summary": h.get("summary") or "",
                        "icon": h.get("icon") or "",
                        "source": "FLATPAK"
                    })
    except Exception:
        pass
    if not seen:
        try:
            out = subprocess.check_output(["flatpak", "search", "--columns=name,application,version,description", q], text=True, stderr=subprocess.DEVNULL, timeout=5)
            for line in out.strip().splitlines()[:18]:
                parts = line.split("\\t")
                if len(parts) >= 2 and parts[1] != "Application ID":
                    seen.add(parts[1])
                    items.append({"name": parts[0], "id": parts[1], "version": parts[2] if len(parts)>2 else "", "summary": parts[3] if len(parts)>3 else "", "icon": "", "source": "FLATPAK"})
        except Exception:
            pass
    return items

def search_snap():
    items = []
    try:
        out = subprocess.check_output(["snap", "find", q], text=True, stderr=subprocess.DEVNULL, timeout=5)
        for line in out.strip().splitlines()[1:14]:
            parts = line.split(None, 4)
            if len(parts) >= 2:
                items.append({"name": parts[0], "id": parts[0], "version": parts[1], "summary": parts[4] if len(parts)>4 else "", "icon": "", "source": "SNAP"})
    except Exception:
        pass
    return items

def search_rpm():
    items = []
    try:
        out = subprocess.check_output(["dnf", "-q", "-C", "search", q], text=True, stderr=subprocess.DEVNULL, timeout=6)
        for line in out.strip().splitlines()[:16]:
            if ":" in line and not line.startswith("="):
                pkg, desc = line.split(":", 1)
                pkg_name = pkg.strip().split(".")[0]
                items.append({"name": pkg_name, "id": pkg_name, "version": "Fedora RPM", "summary": desc.strip(), "icon": "", "source": "RPM"})
    except Exception:
        pass
    return items

with ThreadPoolExecutor(max_workers=3) as ex:
    f1 = ex.submit(search_flathub)
    f2 = ex.submit(search_snap)
    f3 = ex.submit(search_rpm)
    res = f1.result() + f2.result() + f3.result()

print(json.dumps(res))
`, query]
        stdout: StdioCollector {
            onStreamFinished: {
                root.searching = false;
                try { root.searchResults = JSON.parse(text); } catch (e) { root.searchResults = []; }
            }
        }
    }

    Process {
        id: updatesProc
        command: ["python3", "-c", `
import subprocess, json
from concurrent.futures import ThreadPoolExecutor

def chk_fp():
    out_items = []
    try:
        out = subprocess.check_output(["flatpak", "remote-ls", "--updates", "--columns=name,application,version"], text=True, stderr=subprocess.DEVNULL, timeout=10)
        for line in out.strip().splitlines():
            parts = line.split("\\t")
            if len(parts) >= 2:
                out_items.append({"name": parts[0], "id": parts[1], "version": parts[2] if len(parts)>2 else "", "source": "FLATPAK"})
    except Exception:
        pass
    return out_items

def chk_dnf():
    out_items = []
    try:
        out = subprocess.check_output(["dnf", "-q", "-C", "check-update"], text=True, stderr=subprocess.DEVNULL, timeout=10)
        for line in out.strip().splitlines():
            parts = line.split()
            if len(parts) >= 2 and not parts[0].startswith(("Last", "Obsoleting")):
                out_items.append({"name": parts[0].split(".")[0], "id": parts[0], "version": parts[1], "source": "RPM"})
    except subprocess.CalledProcessError as e:
        if e.returncode == 100 and e.output:
            for line in e.output.strip().splitlines():
                parts = line.split()
                if len(parts) >= 2 and not parts[0].startswith(("Last", "Obsoleting")):
                    out_items.append({"name": parts[0].split(".")[0], "id": parts[0], "version": parts[1], "source": "RPM"})
    except Exception:
        pass
    return out_items

def chk_snap():
    out_items = []
    try:
        out = subprocess.check_output(["snap", "refresh", "--list"], text=True, stderr=subprocess.DEVNULL, timeout=8)
        for line in out.strip().splitlines()[1:]:
            parts = line.split()
            if len(parts) >= 2:
                out_items.append({"name": parts[0], "id": parts[0], "version": parts[1], "source": "SNAP"})
    except Exception:
        pass
    return out_items

with ThreadPoolExecutor(max_workers=3) as ex:
    f1 = ex.submit(chk_fp)
    f2 = ex.submit(chk_dnf)
    f3 = ex.submit(chk_snap)
    items = f1.result() + f2.result() + f3.result()

print(json.dumps(items))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                root.checkingUpdates = false;
                try { root.updateItems = JSON.parse(text); } catch (e) { root.updateItems = []; }
            }
        }
    }

    Process {
        id: removeLocalProc
        property string desktopPath: ""
        property string appImagePath: ""
        property bool deleteBinary: false
        command: ["python3", "-c", `
import os, sys
dp, ai, del_bin = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
if dp and (os.path.isfile(dp) or os.path.islink(dp)):
    os.remove(dp)
if del_bin and ai and os.path.isfile(ai):
    os.remove(ai)
`, desktopPath, appImagePath, deleteBinary ? "1" : "0"]
        onExited: {
            root.pendingLocalDelete = null;
            root.statusBanner = "Removed application entry.";
            root.loadingInstalled = true;
            installedProc.running = false;
            installedProc.running = true;
        }
    }

    function runSearch(q) {
        root.searchQuery = q;
        root.discoverHeader = q ? `Search results for "${q}"` : "Trending on Flathub";
        if (!q || !q.trim()) {
            loadCollection("trending", "Trending on Flathub");
            return;
        }
        root.searching = true;
        searchProc.query = q;
        searchProc.running = false;
        searchProc.running = true;
    }

    function installApp(item) {
        if (item.source === "FLATPAK") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `flatpak install -y flathub "${item.id}" || flatpak install -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else if (item.source === "SNAP") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo snap install "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo dnf install -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        }
        root.statusBanner = "Opened installer for " + item.name + " (" + item.source + ")";
    }

    function isLocalShortcutSource(src) {
        return src === "LOCAL" || src === "APPIMAGE" || src === "WEBAPP" || src === "STEAM";
    }

    function removeApp(item) {
        if (isLocalShortcutSource(item.source)) {
            root.pendingLocalDelete = item;
            return;
        }
        if (item.source === "FLATPAK") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `flatpak uninstall -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else if (item.source === "SNAP") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo snap remove "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo dnf remove -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        }
        root.statusBanner = "Opened uninstaller for " + item.name + " (" + item.source + ")";
    }

    function sourceColor(src) {
        if (src === "FLATPAK") return Theme.primary;
        if (src === "SNAP") return "#ebcb8b";
        if (src === "APPIMAGE") return "#a3be8c";
        if (src === "WEBAPP") return "#b48ead";
        if (src === "STEAM") return "#81a1c1";
        if (src === "LOCAL") return "#d08770";
        return Theme.success;
    }

    function resolveIconSource(ic) {
        if (!ic) return "";
        if (ic.startsWith("http://") || ic.startsWith("https://")) return ic;
        return Quickshell.iconPath(ic, "application-x-executable");
    }

    pages: [
        { name: "Installed", icon: "apps", component: installedComp },
        { name: "Discover", icon: "explore", component: discoverComp },
        { name: "Updates (" + root.updateItems.length + ")", icon: "system_update", component: updatesComp }
    ]

    component SourceFilterBar: Flow {
        property bool includeLocal: false
        Layout.fillWidth: true
        spacing: 8
        Repeater {
            model: includeLocal ? [
                { label: "All Apps", val: "ALL" },
                { label: "RPM (Fedora)", val: "RPM" },
                { label: "Flatpak", val: "FLATPAK" },
                { label: "Snap", val: "SNAP" },
                { label: "AppImage", val: "APPIMAGE" },
                { label: "Web Apps", val: "WEBAPP" },
                { label: "Steam", val: "STEAM" },
                { label: "Local", val: "LOCAL" }
            ] : [
                { label: "All Sources", val: "ALL" },
                { label: "RPM (DNF)", val: "RPM" },
                { label: "Flatpak", val: "FLATPAK" },
                { label: "Snap", val: "SNAP" }
            ]
            delegate: KansoPillButton {
                required property var modelData
                text: modelData.label
                implicitHeight: 32
                variant: root.sourceFilter === modelData.val ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                onClicked: root.sourceFilter = modelData.val
            }
        }
    }

    Component {
        id: installedComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 18; color: Theme.onSurfaceVariant }
                        TextInput {
                            Layout.fillWidth: true
                            color: Theme.onSurface
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                            text: root.installedQuery
                            onTextChanged: root.installedQuery = text
                            clip: true
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Filter installed applications..."
                                color: Theme.onSurfaceVariant; font: parent.font
                                visible: !parent.text
                            }
                        }
                    }
                }
                KansoPillButton {
                    text: root.showCliPackages ? "Hide CLI" : "Show CLI"
                    materialIcon: "terminal"
                    variant: root.showCliPackages ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                    onClicked: root.showCliPackages = !root.showCliPackages
                }
                KansoPillButton {
                    text: root.loadingInstalled ? "Loading..." : "Refresh"
                    materialIcon: "refresh"
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: { root.loadingInstalled = true; installedProc.running = false; installedProc.running = true; }
                }
            }

            SourceFilterBar { includeLocal: true }

            // Inline confirmation banner for Local / AppImage / WebApp / Steam shortcut removal
            Rectangle {
                visible: Boolean(root.pendingLocalDelete)
                Layout.fillWidth: true
                implicitHeight: 62
                radius: 16
                color: Theme.errorContainer

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16; anchors.rightMargin: 12
                    spacing: 10
                    MaterialSymbol { text: "delete_outline"; iconSize: 20; color: Theme.onErrorContainer }
                    Text {
                        Layout.fillWidth: true
                        text: root.pendingLocalDelete
                            ? `Remove "${root.pendingLocalDelete.name}" (${root.pendingLocalDelete.kindLabel || root.pendingLocalDelete.source})?`
                            : ""
                        font.family: Theme.fontFamily; font.weight: Font.DemiBold; font.pixelSize: 13
                        color: Theme.onErrorContainer; elide: Text.ElideRight
                    }
                    KansoPillButton {
                        text: "Cancel"
                        implicitHeight: 34
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: root.pendingLocalDelete = null
                    }
                    KansoPillButton {
                        text: "Remove Shortcut"
                        implicitHeight: 34
                        variant: KansoPillButton.Variant.Danger
                        onClicked: {
                            removeLocalProc.desktopPath = root.pendingLocalDelete.desktopPath || "";
                            removeLocalProc.appImagePath = "";
                            removeLocalProc.deleteBinary = false;
                            removeLocalProc.running = false;
                            removeLocalProc.running = true;
                        }
                    }
                    KansoPillButton {
                        visible: Boolean(root.pendingLocalDelete && root.pendingLocalDelete.appImagePath)
                        text: "+ AppImage"
                        implicitHeight: 34
                        variant: KansoPillButton.Variant.Danger
                        onClicked: {
                            removeLocalProc.desktopPath = root.pendingLocalDelete.desktopPath || "";
                            removeLocalProc.appImagePath = root.pendingLocalDelete.appImagePath || "";
                            removeLocalProc.deleteBinary = true;
                            removeLocalProc.running = false;
                            removeLocalProc.running = true;
                        }
                    }
                }
            }

            Text {
                visible: root.statusBanner.length > 0
                text: root.statusBanner
                font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall
                color: Theme.primary
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                model: root.installedApps.filter(a => {
                    const q = root.installedQuery.trim().toLowerCase();
                    if (!root.showCliPackages && !a.isApp && !q) return false;
                    if (root.sourceFilter !== "ALL" && a.source !== root.sourceFilter) return false;
                    return !q || a.name.toLowerCase().includes(q) || a.id.toLowerCase().includes(q) || (a.summary || "").toLowerCase().includes(q);
                })
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 68
                    radius: 16
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12

                        // Real Application Icon Tile
                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            width: 42
                            height: 42
                            radius: 12
                            color: Theme.surface

                            IconImage {
                                anchors.centerIn: parent
                                implicitSize: 30
                                visible: Boolean(modelData.icon)
                                source: modelData.icon ? root.resolveIconSource(modelData.icon) : ""
                            }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: !modelData.icon
                                text: modelData.isApp ? "apps" : "terminal"
                                iconSize: 20
                                color: Theme.onSurfaceVariant
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2
                            Text {
                                text: modelData.name
                                font.family: Theme.fontFamily; font.pixelSize: Theme.bodyLarge - 1; font.weight: Font.DemiBold
                                color: Theme.onSurface; elide: Text.ElideRight; Layout.fillWidth: true
                            }
                            Text {
                                text: (modelData.summary ? modelData.summary + " • " : "") + modelData.id + (modelData.version ? (" (" + modelData.version + ")") : "")
                                color: Theme.onSurfaceVariant; font.family: Theme.fontFamily; font.pixelSize: 12
                                elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: srcTxt.implicitWidth + 16
                            implicitHeight: 24
                            radius: 12
                            color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                            Text {
                                id: srcTxt
                                anchors.centerIn: parent
                                text: modelData.source
                                font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                color: root.sourceColor(modelData.source)
                            }
                        }

                        KansoPillButton {
                            Layout.alignment: Qt.AlignVCenter
                            text: root.isLocalShortcutSource(modelData.source) ? "Remove" : "Uninstall"
                            variant: KansoPillButton.Variant.Danger
                            onClicked: root.removeApp(modelData)
                        }
                    }
                }
            }
        }
    }

    Component {
        id: discoverComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 18; color: Theme.onSurfaceVariant }
                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                            text: root.searchQuery
                            onTextChanged: root.searchQuery = text
                            clip: true
                            Keys.onReturnPressed: root.runSearch(root.searchQuery)
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Search Flathub, RPM & Snap packages (press Enter)..."
                                color: Theme.onSurfaceVariant; font: parent.font
                                visible: !parent.text
                            }
                        }
                    }
                }
                KansoPillButton {
                    variant: KansoPillButton.Variant.Filled
                    text: root.searching ? "Loading..." : "Search"
                    materialIcon: "search"
                    onClicked: root.runSearch(root.searchQuery)
                }
            }

            // Quick Category Chips (Flathub Collections + Search Presets)
            Flow {
                Layout.fillWidth: true
                spacing: 8
                KansoPillButton {
                    text: "Trending"
                    implicitHeight: 34
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: root.loadCollection("trending", "Trending on Flathub")
                }
                KansoPillButton {
                    text: "Popular"
                    implicitHeight: 34
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: root.loadCollection("popular", "Popular on Flathub")
                }
                Repeater {
                    model: [
                        { label: "Browsers", query: "browser" },
                        { label: "Development", query: "code" },
                        { label: "Graphics", query: "krita" },
                        { label: "Media", query: "vlc" },
                        { label: "Gaming", query: "steam" },
                        { label: "Utilities", query: "terminal" }
                    ]
                    KansoPillButton {
                        required property var modelData
                        text: modelData.label
                        implicitHeight: 34
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: root.runSearch(modelData.query)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                SourceFilterBar {
                    Layout.fillWidth: true
                }
                Text {
                    text: root.discoverHeader
                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                    color: Theme.onSurfaceVariant
                }
            }

            KansoStatusPage {
                visible: !root.searching && root.searchResults.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                iconName: "explore"
                title: "Discover Software"
                description: "Search or pick a category above to browse Flathub, RPM, and Snap packages."
            }

            GridView {
                id: discoverGrid
                visible: root.searchResults.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                readonly property int cols: Math.max(1, Math.floor(width / 320))
                cellWidth: Math.floor(width / cols)
                cellHeight: 146
                model: root.searchResults.filter(a => root.sourceFilter === "ALL" || a.source === root.sourceFilter)
                delegate: Item {
                    required property var modelData
                    width: discoverGrid.cellWidth
                    height: discoverGrid.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 6; radius: 20; color: Theme.surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                Rectangle {
                                    width: 36; height: 36; radius: 10
                                    color: Theme.surface
                                    Image {
                                        anchors.fill: parent; anchors.margins: 4
                                        source: modelData.icon || ""
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        visible: status === Image.Ready
                                    }
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "deployed_code"
                                        iconSize: 20
                                        color: Theme.primary
                                        visible: !modelData.icon
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text {
                                        text: modelData.name
                                        font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: 14
                                        color: Theme.onSurface; elide: Text.ElideRight; Layout.fillWidth: true
                                    }
                                    Text {
                                        text: modelData.summary || modelData.id
                                        color: Theme.onSurfaceVariant; font.family: Theme.fontFamily; font.pixelSize: 12
                                        elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                    }
                                }
                            }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                Layout.fillWidth: true
                                Rectangle {
                                    implicitWidth: dSrcTxt.implicitWidth + 16; implicitHeight: 24; radius: 12
                                    color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                                    Text {
                                        id: dSrcTxt; anchors.centerIn: parent; text: modelData.source
                                        font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                        color: root.sourceColor(modelData.source)
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                KansoPillButton {
                                    variant: KansoPillButton.Variant.Filled
                                    text: "Install"
                                    materialIcon: "download"
                                    implicitHeight: 34
                                    onClicked: root.installApp(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: updatesComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    font.family: Theme.fontFamily; font.weight: Font.DemiBold; font.pixelSize: Theme.bodyLarge - 1
                    color: Theme.onSurface
                    text: root.checkingUpdates ? "Checking RPM, Flatpak & Snap..." : (root.updateItems.length === 0 ? "All packages are up to date!" : (root.updateItems.length + " update(s) available"))
                }
                KansoPillButton {
                    variant: KansoPillButton.Variant.Tonal
                    text: "Check Again"
                    materialIcon: "refresh"
                    onClicked: { root.checkingUpdates = true; updatesProc.running = false; updatesProc.running = true; }
                }
                KansoPillButton {
                    variant: KansoPillButton.Variant.Filled
                    text: "Update All"
                    materialIcon: "download"
                    onClicked: Quickshell.execDetached(["ghostty", "-e", "bash", "-c", "sudo dnf upgrade --refresh && flatpak update && sudo snap refresh; echo; read -p 'Done! Press Enter to close...'"])
                }
            }

            KansoStatusPage {
                visible: !root.checkingUpdates && root.updateItems.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                iconName: "verified"
                title: "System Up to Date"
                description: "All RPM, Flatpak, and Snap packages are on their latest versions."
                actionText: "Check Again"
                actionIcon: "refresh"
                onActionTriggered: { root.checkingUpdates = true; updatesProc.running = false; updatesProc.running = true; }
            }

            ListView {
                visible: root.updateItems.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                model: root.updateItems
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 54
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 12
                        Text { text: modelData.name; font.family: Theme.fontFamily; font.weight: Font.DemiBold; color: Theme.onSurface; Layout.fillWidth: true }
                        Text { text: modelData.version; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant }
                        Rectangle {
                            implicitWidth: uSrcTxt.implicitWidth + 16; implicitHeight: 24; radius: 12
                            color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                            Text { id: uSrcTxt; anchors.centerIn: parent; text: modelData.source; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: root.sourceColor(modelData.source) }
                        }
                    }
                }
            }
        }
    }
}
