//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Files"
    showNavRail: true

    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"
    readonly property string startDir: {
        const d = Quickshell.env("KANSO_FILES_DIR") || "";
        return d.length > 0 ? d : homeDir;
    }

    // Navigation & Tabs
    property var tabs: [{ path: startDir, history: [], forward: [], title: folderLabel(startDir) }]
    property int activeTab: 0
    readonly property string currentPath: (tabs[activeTab] && tabs[activeTab].path) ? tabs[activeTab].path : homeDir
    readonly property bool inTrash: currentPath === "trash://"

    // Preferences (persisted to ~/.config/kanso/files-prefs.json)
    property string viewMode: "grid"          // "grid" | "list"
    property string sortBy: "name"            // "name" | "size" | "mtime" | "type"
    property bool sortAsc: true
    property bool foldersFirst: true
    property bool showHidden: false
    property bool singleClickToOpen: false
    property bool showThumbnails: false
    property string gridSize: "medium"        // "small" | "medium" | "large"
    property string execBehavior: "ask"       // "ask" | "run" | "view"
    property bool confirmPermanentDelete: true
    property bool trashArchiveAfterExtract: false

    // Directory state
    property string searchQuery: ""
    property bool editingPath: false
    property var items: []
    property var selectedPaths: []
    property int lastSelectedIdx: -1
    property var clipboard: null // { paths: [...], cut: bool }
    property string statusMsg: ""
    property var bookmarks: []
    readonly property bool isCurrentBookmarked: bookmarks.some(b => b.path === currentPath)

    // Smart Drawer & Storage state
    property bool showSmartDrawer: false
    property real storagePct: 0
    property string storageLabel: "..."
    property string trashSize: "0 B"
    property string cacheSize: "0 B"
    property int dupCount: 0
    property int looseCount: 0

    // Background Operations (Nautilus-style Operations pill + Toast)
    property bool opRunning: false
    property string opTitle: ""
    property real opProgress: 0.0
    property string toastText: ""
    property bool toastVisible: false

    // Overlays / Popovers / Dialogs
    property bool showHamburgerMenu: false
    property bool showSortMenu: false
    property bool showOpsPopover: false
    property bool showContextMenu: false
    property real ctxX: 0
    property real ctxY: 0
    property bool ctxOnEmpty: false

    property string modalType: "" // "" | "newFolder" | "newFile" | "rename" | "compress" | "confirmDelete" | "execAsk" | "openWith" | "properties" | "preferences" | "shortcuts" | "about"
    property var modalTargetItem: null
    property string modalInputText: ""
    property string compressFormat: "zip"

    // Open With state
    property var openWithData: ({ mime: "", typeLabel: "", recommended: [], others: [] })
    property bool openWithLoading: false
    property bool openWithSetDefault: false
    property bool openWithShowAll: false

    // Properties state
    property var propsData: null
    property bool propsLoading: false

    // Computed sorted & filtered items
    readonly property var filteredItems: {
        const q = searchQuery.trim().toLowerCase();
        let arr = items.filter(it => !q || it.name.toLowerCase().includes(q));
        const dir = sortAsc ? 1 : -1;
        arr.sort((a, b) => {
            if (foldersFirst && a.isDir !== b.isDir) return a.isDir ? -1 : 1;
            if (sortBy === "size") return ((a.size || 0) - (b.size || 0)) * dir;
            if (sortBy === "mtime") return ((a.mtime || 0) - (b.mtime || 0)) * dir;
            if (sortBy === "type") return (a.typeLabel || "").localeCompare(b.typeLabel || "") * dir;
            return a.name.toLowerCase().localeCompare(b.name.toLowerCase()) * dir;
        });
        return arr;
    }

    readonly property var selectedItems: filteredItems.filter(it => selectedPaths.indexOf(it.path) >= 0)
    readonly property var primarySelected: selectedItems.length > 0 ? selectedItems[0] : null

    // ---------- Timers & Processes ----------
    Timer {
        id: opAnimTimer
        interval: 150
        repeat: true
        running: root.opRunning
        onTriggered: {
            if (root.opProgress < 0.90) root.opProgress = Math.min(0.90, root.opProgress + 0.04);
        }
    }

    Timer {
        id: toastTimer
        interval: 3500
        onTriggered: root.toastVisible = false
    }

    function showToast(msg) {
        root.toastText = msg;
        root.toastVisible = true;
        toastTimer.restart();
    }

    Process {
        id: loadPrefsProc
        command: ["cat", homeDir + "/.config/kanso/files-prefs.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    if (p.viewMode) root.viewMode = p.viewMode;
                    if (p.sortBy) root.sortBy = p.sortBy;
                    if (p.sortAsc !== undefined) root.sortAsc = p.sortAsc;
                    if (p.foldersFirst !== undefined) root.foldersFirst = p.foldersFirst;
                    if (p.showHidden !== undefined) root.showHidden = p.showHidden;
                    if (p.singleClickToOpen !== undefined) root.singleClickToOpen = p.singleClickToOpen;
                    if (p.showThumbnails !== undefined) root.showThumbnails = p.showThumbnails;
                    if (p.gridSize) root.gridSize = p.gridSize;
                    if (p.execBehavior) root.execBehavior = p.execBehavior;
                    if (p.confirmPermanentDelete !== undefined) root.confirmPermanentDelete = p.confirmPermanentDelete;
                    if (p.trashArchiveAfterExtract !== undefined) root.trashArchiveAfterExtract = p.trashArchiveAfterExtract;
                } catch (e) {}
                root.loadDir();
            }
        }
    }

    Process {
        id: savePrefsProc
        property string payload: "{}"
        command: ["python3", "-c", "import os,sys; p=os.path.expanduser('~/.config/kanso/files-prefs.json'); os.makedirs(os.path.dirname(p), exist_ok=True); open(p,'w').write(sys.argv[1])", payload]
    }

    function savePrefs() {
        savePrefsProc.payload = JSON.stringify({
            viewMode: root.viewMode,
            sortBy: root.sortBy,
            sortAsc: root.sortAsc,
            foldersFirst: root.foldersFirst,
            showHidden: root.showHidden,
            singleClickToOpen: root.singleClickToOpen,
            showThumbnails: root.showThumbnails,
            gridSize: root.gridSize,
            execBehavior: root.execBehavior,
            confirmPermanentDelete: root.confirmPermanentDelete,
            trashArchiveAfterExtract: root.trashArchiveAfterExtract
        });
        savePrefsProc.running = false;
        savePrefsProc.running = true;
    }

    Process {
        id: loadBookmarksProc
        command: ["cat", homeDir + "/.config/kanso/bookmarks.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text);
                    if (Array.isArray(arr)) root.bookmarks = arr;
                } catch (e) { root.bookmarks = []; }
            }
        }
    }

    Process {
        id: saveBookmarksProc
        property string payload: "[]"
        command: ["python3", "-c", "import os,sys; p=os.path.expanduser('~/.config/kanso/bookmarks.json'); os.makedirs(os.path.dirname(p), exist_ok=True); open(p,'w').write(sys.argv[1])", payload]
    }

    function toggleBookmark() {
        const p = root.currentPath;
        if (!p || p === "trash://") return;
        let list = root.bookmarks.slice();
        const idx = list.findIndex(b => b.path === p);
        if (idx >= 0) {
            list.splice(idx, 1);
            root.showToast("Removed bookmark: " + folderLabel(p));
        } else {
            list.push({ name: folderLabel(p), icon: "bookmark", path: p });
            root.showToast("Bookmarked: " + folderLabel(p));
        }
        root.bookmarks = list;
        saveBookmarksProc.payload = JSON.stringify(list);
        saveBookmarksProc.running = false;
        saveBookmarksProc.running = true;
    }

    Process {
        id: listProc
        property string targetPath: root.homeDir
        property bool includeHidden: false
        command: ["/home/lex/.local/bin/kanso-files-helper", "list", targetPath, includeHidden ? "1" : "0"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim() || "[]");
                    if (parsed.length === 1 && parsed[0].error) {
                        root.statusMsg = "Error: " + parsed[0].error;
                        root.items = [];
                    } else {
                        root.items = parsed;
                        root.statusMsg = `${parsed.length} ${parsed.length === 1 ? "item" : "items"}`;
                    }
                } catch (e) {
                    root.statusMsg = "Unable to read folder";
                    root.items = [];
                }
            }
        }
    }

    Process {
        id: actionProc
        property var cmd: ["true"]
        command: cmd
        onExited: (code, status) => {
            root.loadDir();
            if (root.modalType === "properties" && root.modalTargetItem) {
                root.fetchProperties(root.modalTargetItem.path);
            }
        }
    }

    function runAction(cmdArr) {
        actionProc.cmd = cmdArr;
        actionProc.running = false;
        actionProc.running = true;
    }

    Process {
        id: extractProc
        property string mode: "--folder"
        property string targetPath: ""
        property string archiveName: ""
        command: ["/home/lex/.local/bin/kanso-extract", mode, targetPath]
        onExited: (code, status) => {
            root.opProgress = 1.0;
            root.opRunning = false;
            if (code === 0) {
                if (root.trashArchiveAfterExtract && targetPath.length > 0) {
                    root.runAction(["gio", "trash", targetPath]);
                    root.showToast("Extracted " + archiveName + " (archive moved to Trash)");
                } else {
                    root.loadDir();
                    root.showToast("Extracted " + archiveName);
                }
            } else {
                root.showToast("Failed to extract " + archiveName);
            }
        }
    }

    function startExtract(item, mode) {
        if (!item) return;
        root.opTitle = "Extracting " + item.name;
        root.opProgress = 0.08;
        root.opRunning = true;
        extractProc.mode = mode;
        extractProc.targetPath = item.path;
        extractProc.archiveName = item.name;
        extractProc.running = false;
        extractProc.running = true;
    }

    Process {
        id: compressProc
        property var cmd: ["true"]
        property string outName: ""
        command: cmd
        onExited: (code, status) => {
            root.opProgress = 1.0;
            root.opRunning = false;
            root.loadDir();
            root.showToast(code === 0 ? ("Created " + outName) : "Compression failed");
        }
    }

    function startCompress(archiveName, fmt, paths) {
        if (!paths || paths.length === 0) return;
        const cleanName = archiveName.trim();
        if (!cleanName) return;
        const ext = "." + fmt;
        const finalName = cleanName.toLowerCase().endsWith(ext) ? cleanName : (cleanName + ext);
        const outPath = (root.currentPath === "/" ? "" : root.currentPath) + "/" + finalName;
        root.opTitle = "Compressing " + finalName;
        root.opProgress = 0.12;
        root.opRunning = true;
        compressProc.outName = finalName;
        compressProc.cmd = ["/home/lex/.local/bin/kanso-files-helper", "compress", fmt, outPath].concat(paths);
        compressProc.running = false;
        compressProc.running = true;
    }

    Process {
        id: appsProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "apps", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                root.openWithLoading = false;
                try {
                    root.openWithData = JSON.parse(text.trim() || "{}");
                } catch (e) {
                    root.openWithData = { mime: "", typeLabel: "", recommended: [], others: [] };
                }
            }
        }
    }

    function openWithDialog(item) {
        if (!item || item.isDir) return;
        root.modalTargetItem = item;
        root.openWithSetDefault = false;
        root.openWithShowAll = false;
        root.openWithLoading = true;
        root.modalType = "openWith";
        appsProc.targetPath = item.path;
        appsProc.running = false;
        appsProc.running = true;
    }

    Process {
        id: propsProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "props", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                root.propsLoading = false;
                try {
                    root.propsData = JSON.parse(text.trim() || "null");
                } catch (e) {
                    root.propsData = null;
                }
            }
        }
    }

    function fetchProperties(path) {
        root.propsLoading = true;
        propsProc.targetPath = path;
        propsProc.running = false;
        propsProc.running = true;
    }

    function openProperties(item) {
        const target = item ? item : { name: folderLabel(root.currentPath), path: root.currentPath, isDir: true };
        if (target.path === "trash://") return;
        root.modalTargetItem = target;
        root.propsData = null;
        root.modalType = "properties";
        fetchProperties(target.path);
    }

    Process {
        id: storageScanProc
        property string targetDir: root.homeDir
        command: ["python3", "-c", `
import os, subprocess, sys, json
d = sys.argv[1]
home = os.path.expanduser("~")
df = subprocess.check_output(["df", "-BG", "--output=used,size,pcent", "/"], text=True).strip().splitlines()[-1].split()
def du_str(path):
    if not os.path.exists(path): return "0 MB"
    try:
        return subprocess.check_output(["du", "-sh", path], text=True, stderr=subprocess.DEVNULL).split()[0]
    except Exception: return "0 MB"
trash_sz = du_str(os.path.join(home, ".local/share/Trash/files"))
cache_sz = du_str(os.path.join(home, ".cache/thumbnails"))
loose = 0
dups = 0
seen_sizes = {}
if os.path.isdir(d):
    for f in os.listdir(d):
        fp = os.path.join(d, f)
        if os.path.isfile(fp) and not f.startswith("."):
            loose += 1
            try:
                sz = os.path.getsize(fp)
                if sz > 0 and sz in seen_sizes: dups += 1
                else: seen_sizes[sz] = fp
            except Exception: pass
print(json.dumps({
    "used": df[0].replace("G"," GB"),
    "total": df[1].replace("G"," GB"),
    "pct": float(df[2].rstrip("%")) / 100.0,
    "trash": trash_sz,
    "cache": cache_sz,
    "loose": loose,
    "dups": dups
}))
`, targetDir]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const info = JSON.parse(text);
                    root.storageLabel = info.used + " / " + info.total;
                    root.storagePct = info.pct || 0;
                    root.trashSize = info.trash;
                    root.cacheSize = info.cache;
                    root.looseCount = info.loose;
                    root.dupCount = info.dups;
                } catch (e) {}
            }
        }
    }

    Process {
        id: smartOrgProc
        property string targetDir: root.homeDir
        command: ["python3", "-c", `
import os, shutil, sys
d = sys.argv[1]
if not os.path.isdir(d): sys.exit(0)
cats = {
    "Documents": {"pdf","doc","docx","odt","txt","md","xlsx","csv","pptx"},
    "Images": {"png","jpg","jpeg","webp","gif","svg","bmp"},
    "Videos": {"mp4","mkv","avi","mov","webm"},
    "Audio": {"mp3","flac","wav","ogg","m4a"},
    "Archives": {"zip","tar","gz","xz","7z","rar"},
    "Code": {"py","rs","qml","js","ts","sh","json","c","cpp"}
}
moved = 0
for f in os.listdir(d):
    fp = os.path.join(d, f)
    if not os.path.isfile(fp) or f.startswith("."): continue
    ext = f.rsplit(".", 1)[-1].lower() if "." in f else ""
    for cat, exts in cats.items():
        if ext in exts:
            dest_dir = os.path.join(d, cat)
            os.makedirs(dest_dir, exist_ok=True)
            dest_fp = os.path.join(dest_dir, f)
            if not os.path.exists(dest_fp):
                shutil.move(fp, dest_fp)
                moved += 1
            break
print(moved)
`, targetDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = parseInt(text.trim()) || 0;
                root.showToast(n > 0 ? (`Organized ${n} files into folders`) : "Folder is already organized");
                root.loadDir();
                root.refreshStorage();
            }
        }
    }

    function refreshStorage() {
        storageScanProc.targetDir = root.currentPath;
        storageScanProc.running = false;
        storageScanProc.running = true;
    }

    // ---------- Helpers ----------
    function folderLabel(p) {
        if (p === "/") return "/";
        if (p === "trash://") return "Trash";
        const parts = p.split("/").filter(s => s.length > 0);
        return parts.length > 0 ? parts[parts.length - 1] : "/";
    }

    function fileExt(name) {
        if (!name || !name.includes(".")) return "";
        return name.split(".").pop().toLowerCase();
    }

    function isImageFile(name) {
        return ["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg"].includes(fileExt(name));
    }

    function isTextOrCode(name) {
        const ext = fileExt(name);
        return ["txt", "md", "log", "json", "qml", "rs", "py", "sh", "bash", "zsh", "sql", "html", "css", "js", "ts", "tsx", "jsx", "cfg", "conf", "ini", "yaml", "yml", "toml", "c", "cpp", "h", "xml"].includes(ext);
    }

    function isArchiveFile(name) {
        const lower = (name || "").toLowerCase();
        return [".zip", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tbz2", ".tar.zst", ".tar", ".7z", ".rar"]
            .some(ext => lower.endsWith(ext));
    }

    function fileTypeMeta(item) {
        if (item.isDir) return { icon: "folder", color: Appearance.colors.colPrimary };
        const ext = fileExt(item.name);
        if (item.isExec && !isImageFile(item.name) && !isArchiveFile(item.name)) {
            if (ext === "sh" || ext === "bash" || ext === "zsh" || ext === "py")
                return { icon: "terminal", color: "#a3be8c" };
            return { icon: "settings_applications", color: "#88c0d0" };
        }
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp"].includes(ext)) return { icon: "image", color: "#a3be8c" };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: "#d8dee9" };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: "#81a1c1" };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: "#bf616a" };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: "#a3be8c" };
        if (isArchiveFile(item.name)) return { icon: "folder_zip", color: "#ebcb8b" };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: "#b48ead" };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770" };
        if (isTextOrCode(item.name)) return { icon: "code", color: "#8fbcbb" };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: "#88c0d0" };
        return { icon: "draft", color: Appearance.colors.colSubtext };
    }

    function fileBadgeLabel(item) {
        if (item.isDir) return "";
        const lower = (item.name || "").toLowerCase();
        if (lower.endsWith(".tar.gz")) return "TAR.GZ";
        if (lower.endsWith(".tar.xz")) return "TAR.XZ";
        if (lower.endsWith(".tar.bz2")) return "TAR.BZ2";
        if (lower.endsWith(".tar.zst")) return "TAR.ZST";
        const ext = fileExt(item.name).toUpperCase();
        if (ext.length > 0 && ext.length <= 6) return ext;
        if (item.isExec) return "EXEC";
        return "";
    }

    function runExecutable(item, inTerminal) {
        if (!item) return;
        const ext = fileExt(item.name);
        if (ext === "desktop") {
            Quickshell.execDetached(["gio", "launch", item.path]);
            return;
        }
        if (inTerminal) {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `"${item.path.replace(/"/g, '\\"')}"; echo; read -p "Press Enter to close..."`]);
        } else {
            Quickshell.execDetached([item.path]);
        }
    }

    function openFileNative(item) {
        if (!item) return;
        if (item.isDir) { root.openPath(item.path, true); return; }
        const ext = fileExt(item.name);

        if (ext === "desktop") {
            Quickshell.execDetached(["gio", "launch", item.path]);
            return;
        }
        if (ext === "appimage") {
            Quickshell.execDetached([item.path]);
            return;
        }
        if (item.isExec) {
            if (isTextOrCode(item.name)) {
                if (root.execBehavior === "run") { runExecutable(item, true); return; }
                if (root.execBehavior === "view") { Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", item.path]); return; }
                root.modalTargetItem = item;
                root.modalType = "execAsk";
                return;
            } else {
                // Binary executable
                if (root.execBehavior === "run") { runExecutable(item, false); return; }
                root.modalTargetItem = item;
                root.modalType = "execAsk";
                return;
            }
        }
        if (isArchiveFile(item.name)) {
            root.startExtract(item, "--folder");
        } else if (isImageFile(item.name)) {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-viewer", item.path]);
        } else if (ext === "pdf") {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-docs", item.path]);
        } else if (isTextOrCode(item.name)) {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", item.path]);
        } else {
            Quickshell.execDetached(["xdg-open", item.path]);
        }
    }

    // ---------- Selection & Actions ----------
    function isSelected(p) { return selectedPaths.indexOf(p) >= 0; }
    function selectAll() { selectedPaths = filteredItems.map(it => it.path); }
    function clearSelection() { selectedPaths = []; lastSelectedIdx = -1; }

    function handleItemClick(item, idx, modifiers) {
        if (modifiers & Qt.ControlModifier) {
            let arr = selectedPaths.slice();
            const pos = arr.indexOf(item.path);
            if (pos >= 0) arr.splice(pos, 1);
            else arr.push(item.path);
            selectedPaths = arr;
            lastSelectedIdx = idx;
        } else if ((modifiers & Qt.ShiftModifier) && lastSelectedIdx >= 0) {
            const lo = Math.min(lastSelectedIdx, idx);
            const hi = Math.max(lastSelectedIdx, idx);
            let arr = [];
            for (let i = lo; i <= hi; i++) {
                if (filteredItems[i]) arr.push(filteredItems[i].path);
            }
            selectedPaths = arr;
        } else {
            selectedPaths = [item.path];
            lastSelectedIdx = idx;
            if (root.singleClickToOpen) openFileNative(item);
        }
    }

    function copySelected(cut) {
        if (selectedPaths.length === 0) return;
        clipboard = { paths: selectedPaths.slice(), cut: cut };
        showToast((cut ? "Cut " : "Copied ") + selectedPaths.length + (selectedPaths.length === 1 ? " item" : " items"));
    }

    function pasteClipboard() {
        if (!clipboard || !clipboard.paths || clipboard.paths.length === 0 || inTrash) return;
        const cmd = clipboard.cut ? ["mv"] : ["cp", "-r"];
        runAction(cmd.concat(clipboard.paths).concat([currentPath]));
        if (clipboard.cut) clipboard = null;
    }

    function trashSelected() {
        if (selectedPaths.length === 0) return;
        if (inTrash) {
            if (confirmPermanentDelete) {
                modalType = "confirmDelete";
            } else {
                runAction(["rm", "-rf"].concat(selectedPaths));
                clearSelection();
            }
            return;
        }
        runAction(["gio", "trash"].concat(selectedPaths));
        showToast(`Moved ${selectedPaths.length} ${selectedPaths.length === 1 ? "item" : "items"} to Trash`);
        clearSelection();
    }

    function deleteSelectedPermanently() {
        if (selectedPaths.length === 0) return;
        if (confirmPermanentDelete) {
            modalType = "confirmDelete";
        } else {
            runAction(["rm", "-rf"].concat(selectedPaths));
            clearSelection();
        }
    }

    function openRenameDialog() {
        if (!primarySelected) return;
        modalTargetItem = primarySelected;
        modalInputText = primarySelected.name;
        modalType = "rename";
    }

    function openNewFolderDialog() {
        if (inTrash) return;
        modalInputText = "New Folder";
        modalType = "newFolder";
    }

    function openNewFileDialog() {
        if (inTrash) return;
        modalInputText = "untitled.txt";
        modalType = "newFile";
    }

    function openCompressDialog() {
        if (selectedItems.length === 0 || inTrash) return;
        const base = selectedItems.length === 1 ? selectedItems[0].name.replace(/\.[^.]+$/, "") : folderLabel(currentPath);
        modalInputText = base || "archive";
        compressFormat = "zip";
        modalType = "compress";
    }

    function closeAllPopups() {
        showHamburgerMenu = false;
        showSortMenu = false;
        showOpsPopover = false;
        showContextMenu = false;
    }

    // ---------- Navigation ----------
    function openPath(newPath, pushHistory) {
        if (!newPath) return;
        closeAllPopups();
        let t = tabs.slice();
        let tab = Object.assign({}, t[activeTab]);
        if (pushHistory !== false && tab.path !== newPath) {
            tab.history = (tab.history || []).concat([tab.path]);
            tab.forward = [];
        }
        tab.path = newPath;
        tab.title = folderLabel(newPath);
        t[activeTab] = tab;
        tabs = t;
        clearSelection();
        loadDir();
    }

    function goUp() {
        if (currentPath === "/" || currentPath === "trash://") return;
        const parts = currentPath.split("/").filter(s => s.length > 0);
        if (parts.length <= 1) openPath("/", true);
        else openPath("/" + parts.slice(0, -1).join("/"), true);
    }

    function newTab(path) {
        const p = path || currentPath;
        let t = tabs.slice();
        t.push({ path: p, history: [], forward: [], title: folderLabel(p) });
        tabs = t;
        activeTab = tabs.length - 1;
        clearSelection();
        loadDir();
    }

    function closeTab(idx) {
        if (tabs.length <= 1) return;
        let t = tabs.slice();
        t.splice(idx, 1);
        tabs = t;
        if (activeTab >= tabs.length) activeTab = tabs.length - 1;
        else if (idx < activeTab) activeTab -= 1;
        clearSelection();
        loadDir();
    }

    function goBack() {
        let t = tabs.slice();
        let tab = Object.assign({}, t[activeTab]);
        if (!tab.history || tab.history.length === 0) return;
        const prev = tab.history[tab.history.length - 1];
        tab.history = tab.history.slice(0, -1);
        tab.forward = (tab.forward || []).concat([tab.path]);
        tab.path = prev;
        tab.title = folderLabel(prev);
        t[activeTab] = tab;
        tabs = t;
        clearSelection();
        loadDir();
    }

    function goForward() {
        let t = tabs.slice();
        let tab = Object.assign({}, t[activeTab]);
        if (!tab.forward || tab.forward.length === 0) return;
        const nxt = tab.forward[tab.forward.length - 1];
        tab.forward = tab.forward.slice(0, -1);
        tab.history = (tab.history || []).concat([tab.path]);
        tab.path = nxt;
        tab.title = folderLabel(nxt);
        t[activeTab] = tab;
        tabs = t;
        clearSelection();
        loadDir();
    }

    function loadDir() {
        listProc.running = false;
        listProc.targetPath = currentPath;
        listProc.includeHidden = showHidden;
        listProc.running = true;
    }

    Component.onCompleted: {
        loadBookmarksProc.running = true;
        loadPrefsProc.running = true;
    }

    pages: [
        { name: "Home", icon: "home", path: homeDir },
        { name: "Desktop", icon: "desktop_windows", path: homeDir + "/Desktop" },
        { name: "Documents", icon: "description", path: homeDir + "/Documents" },
        { name: "Downloads", icon: "download", path: homeDir + "/Downloads" },
        { name: "Pictures", icon: "image", path: homeDir + "/Pictures" },
        { name: "Music", icon: "music_note", path: homeDir + "/Music" },
        { name: "Trash", icon: "delete", path: "trash://" },
        { name: "Root", icon: "hard_drive", path: "/" }
    ].concat(root.bookmarks)

    onCurrentPageChanged: {
        if (pages[currentPage] && pages[currentPage].path) {
            openPath(pages[currentPage].path, true);
        }
    }

    customBody: Component {
        Item {
            id: bodyRoot
            anchors.fill: parent
            focus: true

            Keys.onPressed: (event) => {
                if (root.modalType !== "") {
                    if (event.key === Qt.Key_Escape) { root.modalType = ""; event.accepted = true; }
                    return;
                }
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                const alt = (event.modifiers & Qt.AltModifier) !== 0;

                if (ctrl && shift) {
                    if (event.key === Qt.Key_N) { root.openNewFolderDialog(); event.accepted = true; return; }
                }
                if (ctrl && alt) {
                    if (event.key === Qt.Key_N) { root.openNewFileDialog(); event.accepted = true; return; }
                }
                if (ctrl && !alt) {
                    if (event.key === Qt.Key_A) { root.selectAll(); event.accepted = true; }
                    else if (event.key === Qt.Key_C) { root.copySelected(false); event.accepted = true; }
                    else if (event.key === Qt.Key_X) { root.copySelected(true); event.accepted = true; }
                    else if (event.key === Qt.Key_V) { root.pasteClipboard(); event.accepted = true; }
                    else if (event.key === Qt.Key_T) { root.newTab(); event.accepted = true; }
                    else if (event.key === Qt.Key_W) { root.closeTab(root.activeTab); event.accepted = true; }
                    else if (event.key === Qt.Key_Tab) {
                        if (root.tabs.length > 1) {
                            root.activeTab = (root.activeTab + 1) % root.tabs.length;
                            root.clearSelection();
                            root.loadDir();
                        }
                        event.accepted = true;
                    }
                    else if (event.key === Qt.Key_H) { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(); event.accepted = true; }
                    else if (event.key === Qt.Key_L) { root.editingPath = true; pathInput.forceActiveFocus(); event.accepted = true; }
                    else if (event.key === Qt.Key_F) { searchField.forceActiveFocus(); event.accepted = true; }
                    else if (event.key === Qt.Key_R) { root.loadDir(); event.accepted = true; }
                    else if (event.key === Qt.Key_I) { root.openProperties(root.primarySelected); event.accepted = true; }
                    else if (event.key === Qt.Key_1) { root.viewMode = "grid"; root.savePrefs(); event.accepted = true; }
                    else if (event.key === Qt.Key_2) { root.viewMode = "list"; root.savePrefs(); event.accepted = true; }
                    else if (event.key === Qt.Key_Comma) { root.modalType = "preferences"; event.accepted = true; }
                } else if (alt && !ctrl) {
                    if (event.key === Qt.Key_Left) { root.goBack(); event.accepted = true; }
                    else if (event.key === Qt.Key_Right) { root.goForward(); event.accepted = true; }
                    else if (event.key === Qt.Key_Up) { root.goUp(); event.accepted = true; }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.openProperties(root.primarySelected); event.accepted = true; }
                } else if (!ctrl && !alt) {
                    if (event.key === Qt.Key_Delete) {
                        if (shift) root.deleteSelectedPermanently();
                        else root.trashSelected();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_F2) {
                        root.openRenameDialog();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_F5) {
                        root.loadDir();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Backspace) {
                        root.goUp();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.primarySelected) root.openFileNative(root.primarySelected);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        root.closeAllPopups();
                        root.clearSelection();
                        event.accepted = true;
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                // Tab Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledFlickable {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        contentWidth: tabRow.implicitWidth
                        contentHeight: 34
                        clip: true

                        RowLayout {
                            id: tabRow
                            spacing: 6
                            Repeater {
                                model: root.tabs
                                Rectangle {
                                    required property int index
                                    required property var modelData
                                    implicitHeight: 32
                                    implicitWidth: tabInner.implicitWidth + 16
                                    radius: Appearance.rounding.normal
                                    color: index === root.activeTab
                                        ? Appearance.m3colors.m3surfaceContainerHighest
                                        : Appearance.m3colors.m3surfaceContainerHigh
                                    border.width: index === root.activeTab ? 1 : 0
                                    border.color: Appearance.colors.colPrimary

                                    RowLayout {
                                        id: tabInner
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MouseArea {
                                            Layout.preferredWidth: tabTitleLbl.implicitWidth + 8
                                            Layout.preferredHeight: 28
                                            onClicked: { root.activeTab = index; root.clearSelection(); root.loadDir(); }
                                            StyledText {
                                                id: tabTitleLbl
                                                anchors.centerIn: parent
                                                text: modelData.title
                                                color: index === root.activeTab ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                                                font.weight: index === root.activeTab ? Font.Bold : Font.Medium
                                            }
                                        }
                                        RippleButton {
                                            visible: root.tabs.length > 1
                                            implicitWidth: 18; implicitHeight: 18
                                            buttonRadius: Appearance.rounding.full
                                            colBackground: "transparent"
                                            onClicked: root.closeTab(index)
                                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 13 }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 32; implicitHeight: 32
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.newTab()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "add"; iconSize: 17 }
                        StyledToolTip { text: "New Tab (Ctrl+T)" }
                    }
                }

                // Header Toolbar: Nav + Pathbar + Search + View/Sort/Ops/Menu
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.goBack()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_back"; iconSize: 18 }
                        StyledToolTip { text: "Back (Alt+Left)" }
                    }
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.goForward()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_forward"; iconSize: 18 }
                        StyledToolTip { text: "Forward (Alt+Right)" }
                    }
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.goUp()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_upward"; iconSize: 18 }
                        StyledToolTip { text: "Parent Folder (Backspace)" }
                    }

                    // Breadcrumb / Editable Location Bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            spacing: 4

                            RowLayout {
                                visible: !root.editingPath
                                Layout.fillWidth: true
                                spacing: 2
                                Repeater {
                                    model: {
                                        if (root.currentPath === "trash://") return [{ label: "Trash", path: "trash://" }];
                                        const segs = root.currentPath.split("/").filter(s => s.length > 0);
                                        let acc = "";
                                        let arr = [{ label: "/", path: "/" }];
                                        for (const s of segs) {
                                            acc += "/" + s;
                                            arr.push({ label: s, path: acc });
                                        }
                                        return arr;
                                    }
                                    RippleButton {
                                        required property var modelData
                                        implicitHeight: 26
                                        implicitWidth: crumbTxt.implicitWidth + 12
                                        buttonRadius: Appearance.rounding.small
                                        colBackground: "transparent"
                                        onClicked: root.openPath(modelData.path, true)
                                        contentItem: StyledText {
                                            id: crumbTxt
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            font.pixelSize: Appearance.font.pixelSize.small
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                            }

                            TextInput {
                                id: pathInput
                                visible: root.editingPath
                                Layout.fillWidth: true
                                text: root.currentPath
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.small
                                onAccepted: {
                                    root.editingPath = false;
                                    root.openPath(text.trim(), true);
                                    bodyRoot.forceActiveFocus();
                                }
                                Keys.onEscapePressed: { root.editingPath = false; bodyRoot.forceActiveFocus(); }
                            }

                            RippleButton {
                                implicitWidth: 26; implicitHeight: 26
                                buttonRadius: Appearance.rounding.small
                                colBackground: "transparent"
                                onClicked: {
                                    root.editingPath = !root.editingPath;
                                    if (root.editingPath) pathInput.forceActiveFocus();
                                }
                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "edit"; iconSize: 15 }
                                StyledToolTip { text: "Edit Path (Ctrl+L)" }
                            }
                        }
                    }

                    // Search Field
                    Rectangle {
                        Layout.preferredWidth: 185
                        implicitHeight: 36
                        radius: Appearance.rounding.full
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6
                            MaterialSymbol { text: "search"; iconSize: 16; color: Appearance.colors.colSubtext }
                            TextInput {
                                id: searchField
                                Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.small
                                onTextChanged: root.searchQuery = text
                                Keys.onEscapePressed: { text = ""; bodyRoot.forceActiveFocus(); }
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search files..."
                                    color: Appearance.colors.colSubtext
                                    font: parent.font
                                    visible: !parent.text
                                }
                            }
                            RippleButton {
                                visible: searchField.text.length > 0
                                implicitWidth: 20; implicitHeight: 20
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                onClicked: searchField.text = ""
                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 13 }
                            }
                        }
                    }

                    // Nautilus-style Operations Indicator Pill
                    RippleButton {
                        visible: root.opRunning
                        implicitHeight: 34
                        implicitWidth: opsPillRow.implicitWidth + 18
                        buttonRadius: Appearance.rounding.full
                        colBackground: Qt.alpha(Appearance.colors.colPrimary, 0.20)
                        onClicked: { root.closeAllPopups(); root.showOpsPopover = !root.showOpsPopover; }
                        contentItem: RowLayout {
                            id: opsPillRow
                            anchors.centerIn: parent
                            spacing: 6
                            MaterialSymbol { text: "downloading"; iconSize: 16; color: Appearance.colors.colPrimary }
                            StyledText { text: Math.round(root.opProgress * 100) + "%"; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colPrimary }
                        }
                        StyledToolTip { text: root.opTitle }
                    }

                    // View Mode Toggle (Grid / List)
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            root.viewMode = (root.viewMode === "grid") ? "list" : "grid";
                            root.savePrefs();
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.viewMode === "grid" ? "view_list" : "grid_view"; iconSize: 18 }
                        StyledToolTip { text: root.viewMode === "grid" ? "List View (Ctrl+2)" : "Grid View (Ctrl+1)" }
                    }

                    // Sort Menu Button
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.showSortMenu ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            const next = !root.showSortMenu;
                            root.closeAllPopups();
                            root.showSortMenu = next;
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "sort"; iconSize: 18 }
                        StyledToolTip { text: "Sort Options" }
                    }

                    // Bookmark Toggle
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.isCurrentBookmarked ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.toggleBookmark()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.isCurrentBookmarked ? "bookmark_added" : "bookmark_add"; iconSize: 18; color: root.isCurrentBookmarked ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0 }
                        StyledToolTip { text: root.isCurrentBookmarked ? "Remove Bookmark" : "Bookmark Folder" }
                    }

                    // Smart Storage Drawer Toggle
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.showSmartDrawer ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            root.showSmartDrawer = !root.showSmartDrawer;
                            if (root.showSmartDrawer) root.refreshStorage();
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "auto_awesome"; iconSize: 18; color: root.showSmartDrawer ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0 }
                        StyledToolTip { text: "Storage & Smart Organizer" }
                    }

                    // Hamburger Menu (Nautilus-style)
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.showHamburgerMenu ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            const next = !root.showHamburgerMenu;
                            root.closeAllPopups();
                            root.showHamburgerMenu = next;
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "menu"; iconSize: 18 }
                        StyledToolTip { text: "Main Menu" }
                    }
                }

                // Trash Banner (when in Trash)
                Rectangle {
                    visible: root.inTrash
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        spacing: 10
                        MaterialSymbol { text: "delete_outline"; iconSize: 18; color: Appearance.colors.colPrimary }
                        StyledText { text: "Trash — Deleted files can be restored or permanently removed."; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                        RippleButton {
                            visible: root.selectedItems.length > 0
                            implicitHeight: 28; implicitWidth: 96; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: {
                                for (const it of root.selectedItems) {
                                    root.runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", it.path]);
                                }
                                root.clearSelection();
                            }
                            contentItem: StyledText { anchors.centerIn: parent; text: "Restore"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            implicitHeight: 28; implicitWidth: 112; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3errorContainer
                            onClicked: {
                                root.runAction(["gio", "trash", "--empty"]);
                                root.showToast("Trash emptied");
                            }
                            contentItem: StyledText { anchors.centerIn: parent; text: "Empty Trash"; color: Appearance.m3colors.m3onErrorContainer; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                    }
                }

                // Contextual Selection Action Bar (compact, appears when items selected or clipboard active)
                Rectangle {
                    visible: (root.selectedItems.length > 0 || root.clipboard !== null) && !root.inTrash
                    Layout.fillWidth: true
                    implicitHeight: 38
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        spacing: 6
                        StyledText {
                            text: root.selectedItems.length > 0
                                ? (root.selectedItems.length === 1 ? root.selectedItems[0].name : `${root.selectedItems.length} items selected`)
                                : (root.clipboard ? `Ready to paste ${root.clipboard.paths.length} ${root.clipboard.paths.length === 1 ? "item" : "items"}` : "")
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colPrimary
                        }
                        RippleButton {
                            visible: root.selectedItems.length === 1 && root.primarySelected && root.primarySelected.isExec && !root.primarySelected.isDir
                            implicitWidth: 72; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: "#a3be8c"
                            onClicked: root.runExecutable(root.primarySelected, root.isTextOrCode(root.primarySelected.name))
                            contentItem: StyledText { anchors.centerIn: parent; text: "Run"; color: "#2e3440"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length === 1 && root.primarySelected && !root.primarySelected.isDir
                            implicitWidth: 92; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.openWithDialog(root.primarySelected)
                            contentItem: StyledText { anchors.centerIn: parent; text: "Open With"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length === 1 && root.primarySelected && !root.primarySelected.isDir && root.isArchiveFile(root.primarySelected.name)
                            implicitWidth: 100; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: root.startExtract(root.primarySelected, "--here")
                            contentItem: StyledText { anchors.centerIn: parent; text: "Extract Here"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length > 0
                            implicitWidth: 62; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.copySelected(false)
                            contentItem: StyledText { anchors.centerIn: parent; text: "Copy"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length > 0
                            implicitWidth: 52; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.copySelected(true)
                            contentItem: StyledText { anchors.centerIn: parent; text: "Cut"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.clipboard !== null
                            implicitWidth: 64; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: root.pasteClipboard()
                            contentItem: StyledText { anchors.centerIn: parent; text: "Paste"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length === 1
                            implicitWidth: 74; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.openRenameDialog()
                            contentItem: StyledText { anchors.centerIn: parent; text: "Rename"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItems.length > 0
                            implicitWidth: 64; implicitHeight: 26; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3errorContainer
                            onClicked: root.trashSelected()
                            contentItem: StyledText { anchors.centerIn: parent; text: "Trash"; color: Appearance.m3colors.m3onErrorContainer; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                    }
                }

                // Main Content: Grid/List View + Optional Smart Drawer
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // Empty-space background mouse area for clearing selection & empty-space context menu
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (mouse) => {
                                root.closeAllPopups();
                                root.clearSelection();
                                bodyRoot.forceActiveFocus();
                                if (mouse.button === Qt.RightButton) {
                                    const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                    root.ctxX = pt.x;
                                    root.ctxY = pt.y;
                                    root.ctxOnEmpty = true;
                                    root.showContextMenu = true;
                                }
                            }
                        }

                        // GRID VIEW
                        GridView {
                            id: gridView
                            visible: root.viewMode === "grid"
                            anchors.fill: parent
                            clip: true
                            cellWidth: root.gridSize === "small" ? 108 : (root.gridSize === "large" ? 156 : 130)
                            cellHeight: root.gridSize === "small" ? 94 : (root.gridSize === "large" ? 128 : 110)
                            model: root.filteredItems
                            delegate: Item {
                                id: gridTile
                                required property int index
                                required property var modelData
                                width: gridView.cellWidth
                                height: gridView.cellHeight
                                readonly property bool selected: root.isSelected(modelData.path)
                                readonly property var meta: root.fileTypeMeta(modelData)
                                readonly property bool isImg: root.showThumbnails && !modelData.isDir && root.isImageFile(modelData.name)

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: Appearance.rounding.normal
                                    color: gridTile.selected
                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.24)
                                        : (tileMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")
                                    border.width: gridTile.selected ? 1 : 0
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.65)

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 5

                                        Rectangle {
                                            visible: gridTile.isImg
                                            Layout.alignment: Qt.AlignHCenter
                                            width: root.gridSize === "small" ? 38 : (root.gridSize === "large" ? 58 : 48)
                                            height: width
                                            radius: Appearance.rounding.small
                                            color: Appearance.m3colors.m3surfaceContainerLowest
                                            clip: true
                                            Image {
                                                anchors.fill: parent
                                                source: gridTile.isImg ? ("file://" + modelData.path) : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                sourceSize.width: 96
                                                sourceSize.height: 96
                                            }
                                        }

                                        Item {
                                            visible: !gridTile.isImg
                                            Layout.alignment: Qt.AlignHCenter
                                            width: 50; height: root.gridSize === "small" ? 36 : (root.gridSize === "large" ? 54 : 44)

                                            MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: gridTile.meta.icon
                                                iconSize: root.gridSize === "small" ? 32 : (root.gridSize === "large" ? 44 : 38)
                                                color: gridTile.meta.color
                                            }

                                            Rectangle {
                                                visible: !modelData.isDir && root.fileBadgeLabel(modelData).length > 0
                                                anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                implicitWidth: extBadgeTxt.implicitWidth + 8
                                                implicitHeight: 15
                                                radius: 5
                                                color: Appearance.m3colors.m3surfaceContainerLowest
                                                border.width: 1
                                                border.color: gridTile.meta.color
                                                StyledText {
                                                    id: extBadgeTxt
                                                    anchors.centerIn: parent
                                                    text: root.fileBadgeLabel(modelData)
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: gridTile.meta.color
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: modelData.name
                                            elide: Text.ElideMiddle
                                            maximumLineCount: 2
                                            wrapMode: Text.WrapAnywhere
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                        }
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (mouse) => {
                                            root.closeAllPopups();
                                            bodyRoot.forceActiveFocus();
                                            if (mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) {
                                                    root.selectedPaths = [modelData.path];
                                                    root.lastSelectedIdx = gridTile.index;
                                                }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x;
                                                root.ctxY = pt.y;
                                                root.ctxOnEmpty = false;
                                                root.showContextMenu = true;
                                            } else {
                                                root.handleItemClick(modelData, gridTile.index, mouse.modifiers);
                                            }
                                        }
                                        onDoubleClicked: (mouse) => {
                                            if (mouse.button === Qt.LeftButton) root.openFileNative(modelData);
                                        }
                                    }
                                }
                            }
                        }

                        // LIST VIEW (Nautilus Details View)
                        ColumnLayout {
                            visible: root.viewMode === "list"
                            anchors.fill: parent
                            spacing: 4

                            // Column Headers
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: Appearance.rounding.small
                                color: Appearance.m3colors.m3surfaceContainerHigh
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 40; anchors.rightMargin: 12
                                    spacing: 12
                                    StyledText { text: "Name"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Size"; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Type"; Layout.preferredWidth: 130; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Modified"; Layout.preferredWidth: 120; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                }
                            }

                            ListView {
                                id: listView
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 2
                                model: root.filteredItems
                                delegate: Rectangle {
                                    id: listRow
                                    required property int index
                                    required property var modelData
                                    width: listView.width
                                    height: 38
                                    radius: Appearance.rounding.small
                                    readonly property bool selected: root.isSelected(modelData.path)
                                    readonly property var meta: root.fileTypeMeta(modelData)

                                    color: selected
                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                        : (rowMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")
                                    border.width: selected ? 1 : 0
                                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10; anchors.rightMargin: 12
                                        spacing: 12

                                        MaterialSymbol { text: listRow.meta.icon; iconSize: 20; color: listRow.meta.color }
                                        StyledText {
                                            text: modelData.name
                                            Layout.fillWidth: true
                                            elide: Text.ElideMiddle
                                            font.pixelSize: Appearance.font.pixelSize.small
                                        }
                                        StyledText {
                                            text: modelData.sizeHuman || "—"
                                            Layout.preferredWidth: 84
                                            horizontalAlignment: Text.AlignRight
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }
                                        StyledText {
                                            text: modelData.typeLabel || ""
                                            Layout.preferredWidth: 130
                                            elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }
                                        StyledText {
                                            text: modelData.mtimeHuman || ""
                                            Layout.preferredWidth: 120
                                            horizontalAlignment: Text.AlignRight
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (mouse) => {
                                            root.closeAllPopups();
                                            bodyRoot.forceActiveFocus();
                                            if (mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) {
                                                    root.selectedPaths = [modelData.path];
                                                    root.lastSelectedIdx = listRow.index;
                                                }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x;
                                                root.ctxY = pt.y;
                                                root.ctxOnEmpty = false;
                                                root.showContextMenu = true;
                                            } else {
                                                root.handleItemClick(modelData, listRow.index, mouse.modifiers);
                                            }
                                        }
                                        onDoubleClicked: (mouse) => {
                                            if (mouse.button === Qt.LeftButton) root.openFileNative(modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Collapsible Smart Organizer & Storage Drawer
                    Rectangle {
                        visible: root.showSmartDrawer
                        Layout.preferredWidth: root.showSmartDrawer ? 310 : 0
                        Layout.fillHeight: true
                        radius: 16
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    width: 30; height: 30; radius: 9
                                    color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                                    MaterialSymbol { anchors.centerIn: parent; text: "cleaning_services"; iconSize: 16; color: Appearance.colors.colPrimary }
                                }
                                StyledText { text: "Storage & Smart"; font.pixelSize: Appearance.font.pixelSize.normal; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton {
                                    implicitWidth: 26; implicitHeight: 26; buttonRadius: Appearance.rounding.full; colBackground: "transparent"
                                    onClicked: root.showSmartDrawer = false
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16 }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: storageCardCol.implicitHeight + 22
                                radius: 12
                                color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: storageCardCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11 }
                                    spacing: 7
                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText { text: "System Storage"; font.weight: Font.DemiBold; font.pixelSize: Appearance.font.pixelSize.small }
                                        Item { Layout.fillWidth: true }
                                        StyledText { text: Math.round(root.storagePct * 100) + "%"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; height: 9; radius: 5
                                        color: Appearance.m3colors.m3surfaceContainerLowest
                                        clip: true
                                        Rectangle {
                                            width: Math.max(8, parent.width * Math.min(1.0, root.storagePct))
                                            height: parent.height; radius: 5
                                            color: root.storagePct > 0.85 ? "#bf616a" : Appearance.colors.colPrimary
                                        }
                                    }
                                    StyledText { text: root.storageLabel + " used"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                }
                            }

                            Repeater {
                                model: [
                                    { title: "Trash", sub: root.trashSize, icon: "delete_outline", btnText: "Empty", btnBg: "#bf616a", btnFg: "#eceff4", act: "trash" },
                                    { title: "Thumbnail Cache", sub: root.cacheSize, icon: "cached", btnText: "Clean", btnBg: "#4c566a", btnFg: "#eceff4", act: "cache" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 52; radius: 12
                                    color: Appearance.m3colors.m3surfaceContainer
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        MaterialSymbol { text: modelData.icon; iconSize: 20; color: Appearance.colors.colSubtext }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            StyledText { text: modelData.title; font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.DemiBold }
                                            StyledText { text: modelData.sub; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                        }
                                        RippleButton {
                                            implicitWidth: 66; implicitHeight: 28; buttonRadius: 14
                                            colBackground: modelData.btnBg
                                            onClicked: {
                                                if (modelData.act === "trash") root.runAction(["gio", "trash", "--empty"]);
                                                else root.runAction(["sh", "-c", "rm -rf ~/.cache/thumbnails/*"]);
                                                root.refreshStorage();
                                            }
                                            contentItem: StyledText { anchors.centerIn: parent; text: modelData.btnText; color: modelData.btnFg; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 32; radius: 10
                                    color: Appearance.m3colors.m3surfaceContainer
                                    StyledText { anchors.centerIn: parent; text: "Duplicates: " + root.dupCount; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 32; radius: 10
                                    color: Appearance.m3colors.m3surfaceContainer
                                    StyledText { anchors.centerIn: parent; text: "Unorganized: " + root.looseCount; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: orgCardCol.implicitHeight + 22
                                radius: 12
                                color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: orgCardCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11 }
                                    spacing: 9
                                    RowLayout {
                                        spacing: 8
                                        MaterialSymbol { text: "auto_awesome"; iconSize: 17; color: Appearance.colors.colPrimary }
                                        StyledText { text: "Smart Organizer"; font.weight: Font.Bold; Layout.fillWidth: true }
                                    }
                                    StyledText {
                                        text: "Group files into Documents, Images, Videos, Audio, Archives, and Code."
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                    RippleButton {
                                        Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 17
                                        colBackground: Appearance.colors.colPrimary
                                        onClicked: {
                                            smartOrgProc.targetDir = root.currentPath;
                                            smartOrgProc.running = false;
                                            smartOrgProc.running = true;
                                        }
                                        contentItem: StyledText { anchors.centerIn: parent; text: "Organize Folder"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small }
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // Clean Status Bar
                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: root.selectedItems.length > 0
                            ? `${root.selectedItems.length} selected`
                            : root.statusMsg
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                    Item { Layout.fillWidth: true }
                    StyledText {
                        text: root.showHidden ? "Showing hidden files" : ""
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }

            // =========================================================================
            // FLOATING POPOVERS & CONTEXT MENU
            // =========================================================================

            // Click-catcher when any dropdown/context menu is open
            MouseArea {
                visible: root.showHamburgerMenu || root.showSortMenu || root.showOpsPopover || root.showContextMenu
                anchors.fill: parent
                onClicked: root.closeAllPopups()
            }

            // Hamburger Menu Popover
            Rectangle {
                visible: root.showHamburgerMenu
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 86
                anchors.rightMargin: 12
                width: 240
                implicitHeight: hamCol.implicitHeight + 12
                radius: 12
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                ColumnLayout {
                    id: hamCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                    spacing: 2

                    Repeater {
                        model: [
                            { label: "New Folder...", icon: "create_new_folder", shortcut: "Ctrl+Shift+N", act: "newFolder" },
                            { label: "New File...", icon: "note_add", shortcut: "Ctrl+Alt+N", act: "newFile" },
                            { label: "Open in Terminal", icon: "terminal", shortcut: "", act: "terminal" },
                            { label: "Select All", icon: "select_all", shortcut: "Ctrl+A", act: "selectAll" },
                            { label: "Show Hidden Files", icon: root.showHidden ? "check_box" : "check_box_outline_blank", shortcut: "Ctrl+H", act: "hidden" },
                            { label: "---" },
                            { label: "Preferences", icon: "tune", shortcut: "Ctrl+,", act: "prefs" },
                            { label: "Keyboard Shortcuts", icon: "keyboard", shortcut: "", act: "shortcuts" },
                            { label: "About Kanso Files", icon: "info", shortcut: "", act: "about" }
                        ]
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: modelData.label === "---" ? 9 : 34
                            Rectangle {
                                visible: modelData.label === "---"
                                anchors.centerIn: parent; width: parent.width - 12; height: 1
                                color: Appearance.colors.colLayer0Border
                            }
                            RippleButton {
                                visible: modelData.label !== "---"
                                anchors.fill: parent
                                buttonRadius: 8
                                colBackground: "transparent"
                                onClicked: {
                                    root.closeAllPopups();
                                    const a = modelData.act;
                                    if (a === "newFolder") root.openNewFolderDialog();
                                    else if (a === "newFile") root.openNewFileDialog();
                                    else if (a === "terminal") Quickshell.execDetached(["ghostty", `--working-directory=${root.currentPath}`]);
                                    else if (a === "selectAll") root.selectAll();
                                    else if (a === "hidden") { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(); }
                                    else if (a === "prefs") root.modalType = "preferences";
                                    else if (a === "shortcuts") root.modalType = "shortcuts";
                                    else if (a === "about") root.modalType = "about";
                                }
                                contentItem: RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                    MaterialSymbol { text: modelData.icon || ""; iconSize: 17; color: Appearance.colors.colOnLayer0 }
                                    StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                    StyledText { text: modelData.shortcut || ""; font.pixelSize: 10; color: Appearance.colors.colSubtext }
                                }
                            }
                        }
                    }
                }
            }

            // Sort Popover
            Rectangle {
                visible: root.showSortMenu
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 86
                anchors.rightMargin: 120
                width: 210
                implicitHeight: sortCol.implicitHeight + 12
                radius: 12
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                ColumnLayout {
                    id: sortCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                    spacing: 2
                    Repeater {
                        model: [
                            { label: "Name", key: "name" },
                            { label: "Size", key: "size" },
                            { label: "Modified", key: "mtime" },
                            { label: "Type", key: "type" }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8; colBackground: "transparent"
                            onClicked: {
                                if (root.sortBy === modelData.key) root.sortAsc = !root.sortAsc;
                                else { root.sortBy = modelData.key; root.sortAsc = true; }
                                root.savePrefs();
                                root.closeAllPopups();
                            }
                            contentItem: RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                MaterialSymbol {
                                    visible: root.sortBy === modelData.key
                                    text: root.sortAsc ? "arrow_upward" : "arrow_downward"
                                    iconSize: 15; color: Appearance.colors.colPrimary
                                }
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Appearance.colors.colLayer0Border }
                    RippleButton {
                        Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8; colBackground: "transparent"
                        onClicked: { root.foldersFirst = !root.foldersFirst; root.savePrefs(); root.closeAllPopups(); }
                        contentItem: RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            StyledText { text: "Folders Before Files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                            MaterialSymbol { text: root.foldersFirst ? "check" : ""; iconSize: 15; color: Appearance.colors.colPrimary }
                        }
                    }
                }
            }

            // Operations Popover (Nautilus-style)
            Rectangle {
                visible: root.showOpsPopover
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: 86
                anchors.rightMargin: 160
                width: 280
                implicitHeight: opsCol.implicitHeight + 20
                radius: 12
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                ColumnLayout {
                    id: opsCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8
                    StyledText { text: root.opTitle || "File Operation"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; elide: Text.ElideMiddle; Layout.fillWidth: true }
                    Rectangle {
                        Layout.fillWidth: true; height: 6; radius: 3
                        color: Appearance.m3colors.m3surfaceContainerLowest
                        Rectangle {
                            width: parent.width * root.opProgress; height: parent.height; radius: 3
                            color: Appearance.colors.colPrimary
                            Behavior on width { NumberAnimation { duration: 150 } }
                        }
                    }
                    StyledText { text: Math.round(root.opProgress * 100) + "% completed"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                }
            }

            // Right-Click Context Menu
            Rectangle {
                id: ctxMenu
                visible: root.showContextMenu
                x: Math.min(root.ctxX, Math.max(8, bodyRoot.width - width - 10))
                y: Math.min(root.ctxY, Math.max(8, bodyRoot.height - height - 10))
                width: 230
                implicitHeight: ctxCol.implicitHeight + 12
                radius: 12
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Appearance.colors.colLayer0Border

                ColumnLayout {
                    id: ctxCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                    spacing: 2

                    Repeater {
                        model: {
                            if (root.ctxOnEmpty) {
                                return [
                                    { label: "New Folder...", icon: "create_new_folder", act: "newFolder", enabled: !root.inTrash },
                                    { label: "New File...", icon: "note_add", act: "newFile", enabled: !root.inTrash },
                                    { label: "Paste", icon: "content_paste", act: "paste", enabled: root.clipboard !== null && !root.inTrash },
                                    { label: "---" },
                                    { label: "Select All", icon: "select_all", act: "selectAll", enabled: true },
                                    { label: "Open in Terminal", icon: "terminal", act: "terminal", enabled: !root.inTrash },
                                    { label: "Refresh", icon: "refresh", act: "refresh", enabled: true },
                                    { label: "---" },
                                    { label: "Properties", icon: "info", act: "propsFolder", enabled: !root.inTrash }
                                ];
                            }
                            const single = root.selectedItems.length === 1;
                            const it = root.primarySelected;
                            let arr = [];
                            if (single && it) {
                                arr.push({ label: "Open", icon: "open_in_new", act: "open", enabled: true });
                                if (it.isDir) arr.push({ label: "Open in New Tab", icon: "tab", act: "openTab", enabled: true });
                                if (!it.isDir && it.isExec) {
                                    arr.push({ label: "Run", icon: "play_arrow", act: "run", enabled: true });
                                    arr.push({ label: "Run in Terminal", icon: "terminal", act: "runTerm", enabled: true });
                                }
                                if (!it.isDir) arr.push({ label: "Open With...", icon: "apps", act: "openWith", enabled: true });
                                arr.push({ label: "---" });
                            }
                            if (!root.inTrash) {
                                arr.push({ label: "Cut", icon: "content_cut", act: "cut", enabled: true });
                                arr.push({ label: "Copy", icon: "content_copy", act: "copy", enabled: true });
                                if (single) arr.push({ label: "Rename...", icon: "drive_file_rename_outline", act: "rename", enabled: true });
                                arr.push({ label: "---" });
                                if (single && it && !it.isDir && root.isArchiveFile(it.name)) {
                                    arr.push({ label: "Extract Here", icon: "unarchive", act: "extractHere", enabled: true });
                                    arr.push({ label: "Extract into Folder", icon: "folder_zip", act: "extractFolder", enabled: true });
                                }
                                arr.push({ label: "Compress...", icon: "archive", act: "compress", enabled: true });
                                arr.push({ label: "---" });
                                if (single) arr.push({ label: "Copy Path", icon: "link", act: "copyPath", enabled: true });
                                arr.push({ label: "Move to Trash", icon: "delete", act: "trash", enabled: true });
                                arr.push({ label: "Delete Permanently", icon: "delete_forever", act: "deletePerm", enabled: true });
                            } else {
                                arr.push({ label: "Restore from Trash", icon: "restore_from_trash", act: "restore", enabled: true });
                                arr.push({ label: "Delete Permanently", icon: "delete_forever", act: "deletePerm", enabled: true });
                            }
                            if (single && !root.inTrash) {
                                arr.push({ label: "---" });
                                arr.push({ label: "Properties", icon: "info", act: "propsItem", enabled: true });
                            }
                            return arr;
                        }
                        delegate: Item {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: modelData.label === "---" ? 8 : 32
                            Rectangle {
                                visible: modelData.label === "---"
                                anchors.centerIn: parent; width: parent.width - 10; height: 1
                                color: Appearance.colors.colLayer0Border
                            }
                            RippleButton {
                                visible: modelData.label !== "---"
                                enabled: modelData.enabled !== false
                                opacity: enabled ? 1.0 : 0.45
                                anchors.fill: parent
                                buttonRadius: 7
                                colBackground: "transparent"
                                onClicked: {
                                    root.closeAllPopups();
                                    const a = modelData.act;
                                    const it = root.primarySelected;
                                    if (a === "newFolder") root.openNewFolderDialog();
                                    else if (a === "newFile") root.openNewFileDialog();
                                    else if (a === "paste") root.pasteClipboard();
                                    else if (a === "selectAll") root.selectAll();
                                    else if (a === "terminal") Quickshell.execDetached(["ghostty", `--working-directory=${root.currentPath}`]);
                                    else if (a === "refresh") root.loadDir();
                                    else if (a === "propsFolder") root.openProperties(null);
                                    else if (a === "open" && it) root.openFileNative(it);
                                    else if (a === "openTab" && it) root.newTab(it.path);
                                    else if (a === "run" && it) root.runExecutable(it, false);
                                    else if (a === "runTerm" && it) root.runExecutable(it, true);
                                    else if (a === "openWith" && it) root.openWithDialog(it);
                                    else if (a === "cut") root.copySelected(true);
                                    else if (a === "copy") root.copySelected(false);
                                    else if (a === "rename") root.openRenameDialog();
                                    else if (a === "extractHere" && it) root.startExtract(it, "--here");
                                    else if (a === "extractFolder" && it) root.startExtract(it, "--folder");
                                    else if (a === "compress") root.openCompressDialog();
                                    else if (a === "copyPath" && it) { Quickshell.execDetached(["wl-copy", it.path]); root.showToast("Copied path to clipboard"); }
                                    else if (a === "trash") root.trashSelected();
                                    else if (a === "deletePerm") root.deleteSelectedPermanently();
                                    else if (a === "restore") {
                                        for (const s of root.selectedItems) root.runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", s.path]);
                                        root.clearSelection();
                                    }
                                    else if (a === "propsItem" && it) root.openProperties(it);
                                }
                                contentItem: RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                    MaterialSymbol { text: modelData.icon || ""; iconSize: 16; color: modelData.act === "deletePerm" ? "#bf616a" : Appearance.colors.colOnLayer0 }
                                    StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small; color: modelData.act === "deletePerm" ? "#bf616a" : Appearance.colors.colOnLayer0 }
                                }
                            }
                        }
                    }
                }
            }

            // Bottom-right Toast Notification
            Rectangle {
                visible: root.toastVisible
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 16
                anchors.bottomMargin: 36
                implicitWidth: toastRow.implicitWidth + 24
                implicitHeight: 38
                radius: 19
                color: Appearance.m3colors.m3surfaceContainerHighest
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colPrimary, 0.5)
                RowLayout {
                    id: toastRow
                    anchors.centerIn: parent
                    spacing: 8
                    MaterialSymbol { text: "check_circle"; iconSize: 16; color: Appearance.colors.colPrimary }
                    StyledText { text: root.toastText; font.pixelSize: Appearance.font.pixelSize.small }
                }
            }

            // =========================================================================
            // MODAL DIALOGS (Input, Exec Ask, Open With, Properties, Prefs, Shortcuts, About)
            // =========================================================================
            Rectangle {
                visible: root.modalType !== ""
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.52)

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.modalType = ""
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: root.modalType === "preferences" || root.modalType === "openWith" || root.modalType === "shortcuts" ? 480 : 400
                    implicitHeight: modalContentCol.implicitHeight + 36
                    radius: 18
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border

                    // Absorb clicks inside card
                    MouseArea { anchors.fill: parent }

                    ColumnLayout {
                        id: modalContentCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                        spacing: 14

                        // --- 1. TEXT INPUT MODALS (New Folder / New File / Rename / Compress) ---
                        ColumnLayout {
                            visible: ["newFolder", "newFile", "rename", "compress"].includes(root.modalType)
                            Layout.fillWidth: true
                            spacing: 12

                            StyledText {
                                text: root.modalType === "newFolder" ? "New Folder"
                                    : (root.modalType === "newFile" ? "New File"
                                    : (root.modalType === "rename" ? "Rename Item" : "Compress Files"))
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                            }

                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 40; radius: 10
                                color: Appearance.m3colors.m3surfaceContainerLowest
                                border.width: 1; border.color: Appearance.colors.colPrimary
                                TextInput {
                                    id: modalNameInput
                                    anchors.fill: parent; anchors.margins: 10
                                    verticalAlignment: Text.AlignVCenter
                                    text: root.modalInputText
                                    onTextChanged: root.modalInputText = text
                                    color: Appearance.colors.colOnLayer0
                                    font.family: Appearance.font.family.main
                                    onVisibleChanged: if (visible) { forceActiveFocus(); selectAll(); }
                                    onAccepted: modalConfirmBtn.clicked()
                                }
                            }

                            // Format selector for Compress
                            RowLayout {
                                visible: root.modalType === "compress"
                                Layout.fillWidth: true; spacing: 6
                                StyledText { text: "Format:"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colSubtext }
                                Repeater {
                                    model: ["zip", "tar.xz", "tar.gz", "7z"]
                                    delegate: RippleButton {
                                        required property string modelData
                                        implicitHeight: 28; implicitWidth: 64; buttonRadius: 8
                                        colBackground: root.compressFormat === modelData ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainer
                                        onClicked: root.compressFormat = modelData
                                        contentItem: StyledText {
                                            anchors.centerIn: parent
                                            text: "." + modelData
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: root.compressFormat === modelData ? Font.Bold : Font.Normal
                                            color: root.compressFormat === modelData ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Item { Layout.fillWidth: true }
                                RippleButton {
                                    implicitHeight: 34; implicitWidth: 84; buttonRadius: 10
                                    colBackground: Appearance.m3colors.m3surfaceContainer
                                    onClicked: root.modalType = ""
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" }
                                }
                                RippleButton {
                                    id: modalConfirmBtn
                                    implicitHeight: 34; implicitWidth: 96; buttonRadius: 10
                                    colBackground: Appearance.colors.colPrimary
                                    onClicked: {
                                        const val = root.modalInputText.trim();
                                        if (!val) return;
                                        if (root.modalType === "newFolder") {
                                            root.runAction(["mkdir", "-p", `${root.currentPath}/${val}`]);
                                        } else if (root.modalType === "newFile") {
                                            root.runAction(["touch", `${root.currentPath}/${val}`]);
                                        } else if (root.modalType === "rename" && root.modalTargetItem) {
                                            const parentDir = root.modalTargetItem.path.substring(0, root.modalTargetItem.path.lastIndexOf("/"));
                                            root.runAction(["mv", root.modalTargetItem.path, `${parentDir}/${val}`]);
                                        } else if (root.modalType === "compress") {
                                            root.startCompress(val, root.compressFormat, root.selectedPaths);
                                        }
                                        root.modalType = "";
                                    }
                                    contentItem: StyledText {
                                        anchors.centerIn: parent
                                        text: root.modalType === "rename" ? "Rename" : (root.modalType === "compress" ? "Compress" : "Create")
                                        color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold
                                    }
                                }
                            }
                        }

                        // --- 2. CONFIRM PERMANENT DELETE ---
                        ColumnLayout {
                            visible: root.modalType === "confirmDelete"
                            Layout.fillWidth: true; spacing: 12
                            StyledText { text: "Delete Permanently?"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold }
                            StyledText {
                                text: `Are you sure you want to permanently delete ${root.selectedPaths.length} ${root.selectedPaths.length === 1 ? "item" : "items"}? This cannot be undone.`
                                wrapMode: Text.WordWrap; Layout.fillWidth: true; color: Appearance.colors.colSubtext
                            }
                            RowLayout {
                                Layout.fillWidth: true; Item { Layout.fillWidth: true }
                                RippleButton {
                                    implicitHeight: 34; implicitWidth: 84; buttonRadius: 10; colBackground: Appearance.m3colors.m3surfaceContainer
                                    onClicked: root.modalType = ""
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" }
                                }
                                RippleButton {
                                    implicitHeight: 34; implicitWidth: 96; buttonRadius: 10; colBackground: "#bf616a"
                                    onClicked: {
                                        root.runAction(["rm", "-rf"].concat(root.selectedPaths));
                                        root.clearSelection();
                                        root.modalType = "";
                                    }
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Delete"; color: "#eceff4"; font.weight: Font.Bold }
                                }
                            }
                        }

                        // --- 3. EXECUTABLE FILE DIALOG (Nautilus-style) ---
                        ColumnLayout {
                            visible: root.modalType === "execAsk"
                            Layout.fillWidth: true; spacing: 12
                            StyledText {
                                text: root.modalTargetItem ? `Do you want to run "${root.modalTargetItem.name}"?` : "Run Executable"
                                font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; wrapMode: Text.WordWrap; Layout.fillWidth: true
                            }
                            StyledText {
                                text: "This file has executable permissions."
                                color: Appearance.colors.colSubtext; Layout.fillWidth: true
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                RippleButton {
                                    Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 10; colBackground: Appearance.m3colors.m3surfaceContainer
                                    visible: root.modalTargetItem && root.isTextOrCode(root.modalTargetItem.name)
                                    onClicked: { Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", root.modalTargetItem.path]); root.modalType = ""; }
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Display" }
                                }
                                RippleButton {
                                    Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 10; colBackground: Appearance.m3colors.m3surfaceContainer
                                    onClicked: { root.runExecutable(root.modalTargetItem, true); root.modalType = ""; }
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Run in Terminal" }
                                }
                                RippleButton {
                                    Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 10; colBackground: Appearance.colors.colPrimary
                                    onClicked: { root.runExecutable(root.modalTargetItem, false); root.modalType = ""; }
                                    contentItem: StyledText { anchors.centerIn: parent; text: "Run"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                                }
                            }
                        }

                        // --- 4. OPEN WITH DIALOG ---
                        ColumnLayout {
                            visible: root.modalType === "openWith"
                            Layout.fillWidth: true; spacing: 10
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Open With"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"
                                    onClicked: root.modalType = ""
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 }
                                }
                            }
                            StyledText {
                                text: root.modalTargetItem ? `${root.modalTargetItem.name} (${root.openWithData.typeLabel || root.openWithData.mime || "File"})` : ""
                                font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext; elide: Text.ElideMiddle; Layout.fillWidth: true
                            }
                            ConfigSwitch {
                                buttonIcon: "star"
                                text: "Always use for this file type"
                                checked: root.openWithSetDefault
                                onClicked: root.openWithSetDefault = !root.openWithSetDefault
                            }
                            StyledFlickable {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 240
                                contentHeight: appsListCol.implicitHeight
                                clip: true
                                ColumnLayout {
                                    id: appsListCol
                                    width: parent.width
                                    spacing: 4
                                    StyledText { visible: root.openWithLoading; text: "Loading applications..."; color: Appearance.colors.colSubtext }
                                    Repeater {
                                        model: root.openWithShowAll
                                            ? (root.openWithData.recommended || []).concat(root.openWithData.others || [])
                                            : (root.openWithData.recommended && root.openWithData.recommended.length > 0 ? root.openWithData.recommended : (root.openWithData.others || []))
                                        delegate: RippleButton {
                                            required property var modelData
                                            Layout.fillWidth: true; implicitHeight: 36; buttonRadius: 8
                                            colBackground: Appearance.m3colors.m3surfaceContainer
                                            onClicked: {
                                                Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "open-with", modelData.id, root.modalTargetItem.path, root.openWithSetDefault ? "1" : "0"]);
                                                root.modalType = "";
                                            }
                                            contentItem: RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                                MaterialSymbol { text: "apps"; iconSize: 17; color: Appearance.colors.colPrimary }
                                                StyledText { text: modelData.name; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                                StyledText { visible: modelData.isDefault; text: "Default"; font.pixelSize: 10; color: Appearance.colors.colPrimary; font.weight: Font.Bold }
                                            }
                                        }
                                    }
                                }
                            }
                            RippleButton {
                                Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8
                                colBackground: Appearance.m3colors.m3surfaceContainer
                                onClicked: root.openWithShowAll = !root.openWithShowAll
                                contentItem: StyledText { anchors.centerIn: parent; text: root.openWithShowAll ? "Show Recommended Only" : "View All Applications"; font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                        }

                        // --- 5. PROPERTIES DIALOG ---
                        ColumnLayout {
                            visible: root.modalType === "properties"
                            Layout.fillWidth: true; spacing: 10
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Properties"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"
                                    onClicked: root.modalType = ""
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 }
                                }
                            }
                            StyledText { visible: root.propsLoading; text: "Reading properties..."; color: Appearance.colors.colSubtext }
                            ColumnLayout {
                                visible: !root.propsLoading && root.propsData !== null
                                Layout.fillWidth: true; spacing: 8
                                Repeater {
                                    model: root.propsData ? [
                                        { k: "Name", v: root.propsData.name },
                                        { k: "Type", v: `${root.propsData.typeLabel} (${root.propsData.mime})` },
                                        { k: "Size", v: root.propsData.sizeHuman },
                                        { k: "Location", v: root.propsData.parent },
                                        { k: "Modified", v: root.propsData.mtimeFull },
                                        { k: "Permissions", v: root.propsData.modeStr }
                                    ] : []
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true; spacing: 10
                                        StyledText { text: modelData.k + ":"; Layout.preferredWidth: 86; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colSubtext }
                                        StyledText { text: modelData.v; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small; elide: Text.ElideMiddle }
                                    }
                                }
                                ConfigSwitch {
                                    visible: root.propsData && !root.propsData.isDir
                                    buttonIcon: "terminal"
                                    text: "Executable as Program"
                                    checked: root.propsData ? root.propsData.isExec : false
                                    onClicked: {
                                        if (!root.propsData) return;
                                        root.runAction(["chmod", root.propsData.isExec ? "-x" : "+x", root.propsData.path]);
                                    }
                                }
                            }
                        }

                        // --- 6. PREFERENCES DIALOG (Nautilus-style) ---
                        ColumnLayout {
                            visible: root.modalType === "preferences"
                            Layout.fillWidth: true; spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Preferences"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"
                                    onClicked: root.modalType = ""
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 }
                                }
                            }

                            StyledText { text: "General"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                            ConfigSwitch {
                                buttonIcon: "mouse"
                                text: "Single-click to open items"
                                checked: root.singleClickToOpen
                                onClicked: { root.singleClickToOpen = !root.singleClickToOpen; root.savePrefs(); }
                            }
                            ConfigSwitch {
                                buttonIcon: "folder"
                                text: "Sort folders before files"
                                checked: root.foldersFirst
                                onClicked: { root.foldersFirst = !root.foldersFirst; root.savePrefs(); }
                            }
                            ConfigSwitch {
                                buttonIcon: "visibility"
                                text: "Show hidden files by default"
                                checked: root.showHidden
                                onClicked: { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(); }
                            }

                            StyledText { text: "Views & Performance"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                            ConfigSwitch {
                                buttonIcon: "image"
                                text: "Show image thumbnails (may slow large folders)"
                                checked: root.showThumbnails
                                onClicked: { root.showThumbnails = !root.showThumbnails; root.savePrefs(); }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                StyledText { text: "Grid icon size:"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                Repeater {
                                    model: ["small", "medium", "large"]
                                    delegate: RippleButton {
                                        required property string modelData
                                        implicitHeight: 28; implicitWidth: 66; buttonRadius: 8
                                        colBackground: root.gridSize === modelData ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainer
                                        onClicked: { root.gridSize = modelData; root.savePrefs(); }
                                        contentItem: StyledText {
                                            anchors.centerIn: parent
                                            text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: root.gridSize === modelData ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }

                            StyledText { text: "Behavior"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                StyledText { text: "Executable files:"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                Repeater {
                                    model: [{ id: "ask", label: "Ask" }, { id: "run", label: "Run" }, { id: "view", label: "Display" }]
                                    delegate: RippleButton {
                                        required property var modelData
                                        implicitHeight: 28; implicitWidth: 62; buttonRadius: 8
                                        colBackground: root.execBehavior === modelData.id ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainer
                                        onClicked: { root.execBehavior = modelData.id; root.savePrefs(); }
                                        contentItem: StyledText {
                                            anchors.centerIn: parent; text: modelData.label; font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: root.execBehavior === modelData.id ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }
                            ConfigSwitch {
                                buttonIcon: "delete"
                                text: "Trash archive after extraction"
                                checked: root.trashArchiveAfterExtract
                                onClicked: { root.trashArchiveAfterExtract = !root.trashArchiveAfterExtract; root.savePrefs(); }
                            }
                            ConfigSwitch {
                                buttonIcon: "warning"
                                text: "Ask before deleting permanently"
                                checked: root.confirmPermanentDelete
                                onClicked: { root.confirmPermanentDelete = !root.confirmPermanentDelete; root.savePrefs(); }
                            }
                        }

                        // --- 7. KEYBOARD SHORTCUTS DIALOG ---
                        ColumnLayout {
                            visible: root.modalType === "shortcuts"
                            Layout.fillWidth: true; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Keyboard Shortcuts"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton {
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"
                                    onClicked: root.modalType = ""
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 }
                                }
                            }
                            Repeater {
                                model: [
                                    { k: "Ctrl + A", d: "Select all items" },
                                    { k: "Ctrl + C / X / V", d: "Copy / Cut / Paste" },
                                    { k: "F2", d: "Rename selected item" },
                                    { k: "Delete / Shift + Delete", d: "Move to Trash / Delete permanently" },
                                    { k: "Ctrl + Shift + N", d: "New Folder" },
                                    { k: "Ctrl + Alt + N", d: "New File" },
                                    { k: "Alt + Enter / Ctrl + I", d: "Properties" },
                                    { k: "Ctrl + L / Ctrl + F", d: "Edit location / Search" },
                                    { k: "Ctrl + H", d: "Toggle hidden files" },
                                    { k: "Ctrl + 1 / Ctrl + 2", d: "Grid view / List view" },
                                    { k: "Ctrl + T / Ctrl + W", d: "New tab / Close tab" },
                                    { k: "Ctrl + ,", d: "Preferences" }
                                ]
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    StyledText { text: modelData.d; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                    StyledText { text: modelData.k; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colPrimary }
                                }
                            }
                        }

                        // --- 8. ABOUT DIALOG ---
                        ColumnLayout {
                            visible: root.modalType === "about"
                            Layout.fillWidth: true; spacing: 10
                            MaterialSymbol { Layout.alignment: Qt.AlignHCenter; text: "folder_open"; iconSize: 48; color: Appearance.colors.colPrimary }
                            StyledText { Layout.alignment: Qt.AlignHCenter; text: "Kanso Files"; font.pixelSize: Appearance.font.pixelSize.title; font.weight: Font.Bold }
                            StyledText { Layout.alignment: Qt.AlignHCenter; text: "Version 2.0"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                            StyledText {
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                                text: "Fast, keyboard-driven file manager for Kanso with tabs, archive management, Open With integration, and Smart Storage tools."
                                font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colSubtext
                            }
                            RippleButton {
                                Layout.alignment: Qt.AlignHCenter; implicitHeight: 34; implicitWidth: 100; buttonRadius: 10
                                colBackground: Appearance.colors.colPrimary
                                onClicked: root.modalType = ""
                                contentItem: StyledText { anchors.centerIn: parent; text: "Close"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                            }
                        }
                    }
                }
            }
        }
    }
}
