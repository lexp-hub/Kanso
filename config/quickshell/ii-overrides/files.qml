//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ApplicationWindow {
    id: root
    visible: true
    onClosing: Qt.quit()
    minimumWidth: 820
    minimumHeight: 540
    width: 1120
    height: 740
    title: "Files"
    color: Appearance.m3colors.m3surface

    Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"
    readonly property string startDir: {
        const d = Quickshell.env("KANSO_FILES_DIR") || "";
        return d.length > 0 ? d : homeDir;
    }

    // Navigation & Tabs
    property var tabs: [{ path: startDir, history: [], forward: [], title: folderLabel(startDir) }]
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || tabs[0]
    readonly property string currentPath: currentTab ? currentTab.path : homeDir
    readonly property bool canGoBack: currentTab && currentTab.history && currentTab.history.length > 0
    readonly property bool canGoForward: currentTab && currentTab.forward && currentTab.forward.length > 0
    readonly property bool inTrash: currentPath === "trash://"
    readonly property bool isVirtualDir: currentPath === "trash://" || currentPath === "recent://" || currentPath === "starred://"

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

    // UI & Directory state
    property bool sidebarVisible: true
    property bool searchActive: false
    property string searchQuery: ""
    property bool editingPath: false
    property var items: []
    property var selectedPaths: []
    property int lastSelectedIdx: -1
    property var clipboard: null // { paths: [...], cut: bool }
    property var undoStack: []   // [{ type: "rename"|"trash", ... }]
    property string statusMsg: ""
    property var bookmarks: []
    property var starredPaths: []
    property var mountedDrives: []
    readonly property bool isCurrentBookmarked: bookmarks.some(b => b.path === currentPath)
    property string lastDirStamp: ""

    // Motion & Micro-Blur state (Phase 2)
    property real dirBlur: 0.0
    property real dirScale: 1.0
    property real dirOpacity: 1.0

    // Background Operations
    property bool opRunning: false
    property string opTitle: ""
    property real opProgress: 0.0

    // Adwaita/M3 Toast with optional Undo
    property string toastText: ""
    property bool toastVisible: false
    property bool toastHasUndo: false

    // Popovers & Context Menu
    property bool showHamburgerMenu: false
    property bool showViewMenu: false
    property bool showFabMenu: false
    property bool showContextMenu: false
    property real ctxX: 0
    property real ctxY: 0
    property bool ctxOnEmpty: false

    // Modals
    property string modalType: "" // "" | "newFolder" | "newFile" | "rename" | "compress" | "confirmDelete" | "execAsk" | "openWith" | "properties" | "preferences" | "shortcuts" | "about" | "conflict"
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

    // Conflict resolution state
    property var pendingConflicts: []
    property var pendingPaste: null

    // Filtered & Sorted Items
    readonly property var filteredItems: {
        const q = searchQuery.trim().toLowerCase();
        let arr = items.filter(it => !q || it.name.toLowerCase().includes(q));
        if (currentPath === "recent://" && !q) return arr;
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

    // ---------- Phase 2: Material Motion Transitions ----------
    ParallelAnimation {
        id: dirTransitionAnim
        NumberAnimation {
            target: root; property: "dirScale"
            from: 0.94; to: 1.0; duration: 300
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0]
        }
        NumberAnimation {
            target: root; property: "dirOpacity"
            from: 0.0; to: 1.0; duration: 240
            easing.type: Easing.OutCubic
        }
        SequentialAnimation {
            NumberAnimation { target: root; property: "dirBlur"; from: 0.0; to: 0.35; duration: 80; easing.type: Easing.OutQuad }
            NumberAnimation {
                target: root; property: "dirBlur"; to: 0.0; duration: 220
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0]
            }
        }
    }

    // ---------- Timers & Processes ----------
    Timer {
        id: opAnimTimer
        interval: 150; repeat: true; running: root.opRunning
        onTriggered: { if (root.opProgress < 0.90) root.opProgress = Math.min(0.90, root.opProgress + 0.04); }
    }

    Timer {
        id: toastTimer
        interval: 4200
        onTriggered: root.toastVisible = false
    }

    // Real-time filesystem watcher (Phase 4)
    Timer {
        id: watchTimer
        interval: 950; repeat: true
        running: root.active && !root.isVirtualDir && root.modalType === ""
        onTriggered: {
            watchProc.targetPath = root.currentPath;
            watchProc.running = false;
            watchProc.running = true;
        }
    }

    Process {
        id: watchProc
        property string targetPath: root.homeDir
        command: ["/home/lex/.local/bin/kanso-files-helper", "dir-stamp", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const st = text.trim();
                if (!st || st === "virtual") return;
                if (root.lastDirStamp.length > 0 && st !== root.lastDirStamp) {
                    root.lastDirStamp = st;
                    root.loadDir(false);
                } else {
                    root.lastDirStamp = st;
                }
            }
        }
    }

    function showToast(msg, canUndo) {
        root.toastText = msg;
        root.toastHasUndo = canUndo === true;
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
                root.loadDir(false);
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
            viewMode: root.viewMode, sortBy: root.sortBy, sortAsc: root.sortAsc,
            foldersFirst: root.foldersFirst, showHidden: root.showHidden,
            singleClickToOpen: root.singleClickToOpen, showThumbnails: root.showThumbnails,
            gridSize: root.gridSize, execBehavior: root.execBehavior,
            confirmPermanentDelete: root.confirmPermanentDelete,
            trashArchiveAfterExtract: root.trashArchiveAfterExtract
        });
        savePrefsProc.running = false; savePrefsProc.running = true;
    }

    Process {
        id: loadBookmarksProc
        command: ["cat", homeDir + "/.config/kanso/bookmarks.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const arr = JSON.parse(text); if (Array.isArray(arr)) root.bookmarks = arr; }
                catch (e) { root.bookmarks = []; }
            }
        }
    }

    Process {
        id: saveBookmarksProc
        property string payload: "[]"
        command: ["python3", "-c", "import os,sys; p=os.path.expanduser('~/.config/kanso/bookmarks.json'); os.makedirs(os.path.dirname(p), exist_ok=True); open(p,'w').write(sys.argv[1])", payload]
    }

    function toggleBookmark(pathOverride) {
        const p = pathOverride || root.currentPath;
        if (!p || p === "trash://" || p === "recent://" || p === "starred://") return;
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
        saveBookmarksProc.running = false; saveBookmarksProc.running = true;
    }

    Process {
        id: loadStarredProc
        command: ["/home/lex/.local/bin/kanso-files-helper", "get-starred"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const arr = JSON.parse(text.trim() || "[]"); if (Array.isArray(arr)) root.starredPaths = arr; }
                catch (e) { root.starredPaths = []; }
            }
        }
    }

    Process {
        id: toggleStarProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "toggle-star", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const arr = JSON.parse(text.trim() || "[]"); if (Array.isArray(arr)) root.starredPaths = arr; }
                catch (e) {}
                if (root.currentPath === "starred://") root.loadDir(false);
            }
        }
    }

    function isStarred(p) { return starredPaths.indexOf(p) >= 0; }
    function toggleStar(p) { toggleStarProc.targetPath = p; toggleStarProc.running = false; toggleStarProc.running = true; }

    Process {
        id: mountsProc
        command: ["/home/lex/.local/bin/kanso-files-helper", "mounts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const arr = JSON.parse(text.trim() || "[]"); if (Array.isArray(arr)) root.mountedDrives = arr; }
                catch (e) { root.mountedDrives = []; }
            }
        }
    }

    Process {
        id: ejectProc
        property string mountPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "eject", mountPath]
        onExited: { mountsProc.running = false; mountsProc.running = true; root.showToast("Ejected volume"); }
    }

    Process {
        id: listProc
        property string targetPath: root.homeDir
        property bool includeHidden: false
        property bool animateNext: false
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
                if (listProc.animateNext) {
                    listProc.animateNext = false;
                    dirTransitionAnim.restart();
                }
            }
        }
    }

    Process {
        id: actionProc
        property var cmd: ["true"]
        command: cmd
        onExited: (code, status) => {
            root.loadDir(false);
            if (root.modalType === "properties" && root.modalTargetItem) {
                root.fetchProperties(root.modalTargetItem.path, true);
            }
        }
    }

    function runAction(cmdArr) { actionProc.cmd = cmdArr; actionProc.running = false; actionProc.running = true; }

    Process {
        id: extractProc
        property string mode: "--folder"
        property string targetPath: ""
        property string archiveName: ""
        command: ["/home/lex/.local/bin/kanso-extract", mode, targetPath]
        onExited: (code, status) => {
            root.opProgress = 1.0; root.opRunning = false;
            if (code === 0) {
                if (root.trashArchiveAfterExtract && targetPath.length > 0) {
                    root.runAction(["gio", "trash", targetPath]);
                } else {
                    root.loadDir(false);
                }
                root.showToast("Extracted " + archiveName);
            } else {
                root.showToast("Failed to extract " + archiveName);
            }
        }
    }

    function startExtract(item, mode) {
        if (!item) return;
        root.opTitle = "Extracting " + item.name;
        root.opProgress = 0.08; root.opRunning = true;
        extractProc.mode = mode; extractProc.targetPath = item.path; extractProc.archiveName = item.name;
        extractProc.running = false; extractProc.running = true;
    }

    Process {
        id: compressProc
        property var cmd: ["true"]
        property string outName: ""
        command: cmd
        onExited: (code, status) => {
            root.opProgress = 1.0; root.opRunning = false;
            root.loadDir(false);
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
        root.opProgress = 0.12; root.opRunning = true;
        compressProc.outName = finalName;
        compressProc.cmd = ["/home/lex/.local/bin/kanso-files-helper", "compress", fmt, outPath].concat(paths);
        compressProc.running = false; compressProc.running = true;
    }

    Process {
        id: appsProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "apps", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                root.openWithLoading = false;
                try { root.openWithData = JSON.parse(text.trim() || "{}"); }
                catch (e) { root.openWithData = { mime: "", typeLabel: "", recommended: [], others: [] }; }
            }
        }
    }

    function openWithDialog(item) {
        if (!item || item.isDir) return;
        root.modalTargetItem = item;
        root.openWithSetDefault = false; root.openWithShowAll = false; root.openWithLoading = true;
        root.modalType = "openWith";
        appsProc.targetPath = item.path; appsProc.running = false; appsProc.running = true;
    }

    Process {
        id: propsProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "props", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                root.propsLoading = false;
                try { root.propsData = JSON.parse(text.trim() || "null"); }
                catch (e) { root.propsData = null; }
            }
        }
    }

    function fetchProperties(path, silent) {
        if (!silent) root.propsLoading = true;
        propsProc.targetPath = path; propsProc.running = false; propsProc.running = true;
    }

    function openProperties(item) {
        const target = item ? item : { name: folderLabel(root.currentPath), path: root.currentPath, isDir: true };
        if (root.isVirtualDir && !item) return;
        root.modalTargetItem = target; root.propsData = null; root.modalType = "properties";
        fetchProperties(target.path, false);
    }

    // ---------- Helpers ----------
    function folderLabel(p) {
        if (p === "/") return "File System";
        if (p === "trash://") return "Trash";
        if (p === "recent://") return "Recent";
        if (p === "starred://") return "Starred";
        const parts = p.split("/").filter(s => s.length > 0);
        return parts.length > 0 ? parts[parts.length - 1] : "/";
    }

    function fileExt(name) {
        if (!name || !name.includes(".")) return "";
        return name.split(".").pop().toLowerCase();
    }

    function isImageFile(name) { return ["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg"].includes(fileExt(name)); }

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
        if (item.isDir) return { icon: "folder", color: Appearance.colors.colPrimary, filled: true };
        const ext = fileExt(item.name);
        if (item.isExec && !isImageFile(item.name) && !isArchiveFile(item.name)) {
            if (ext === "sh" || ext === "bash" || ext === "zsh" || ext === "py")
                return { icon: "terminal", color: "#a3be8c", filled: false };
            return { icon: "settings_applications", color: "#88c0d0", filled: true };
        }
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp", "kra"].includes(ext)) return { icon: "image", color: "#a3be8c", filled: true };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: "#d8dee9", filled: true };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: "#81a1c1", filled: true };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: "#bf616a", filled: true };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: "#a3be8c", filled: true };
        if (isArchiveFile(item.name)) return { icon: "folder_zip", color: "#ebcb8b", filled: true };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: "#b48ead", filled: true };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770", filled: true };
        if (isTextOrCode(item.name)) return { icon: "code", color: "#8fbcbb", filled: false };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: "#88c0d0", filled: false };
        return { icon: "draft", color: Appearance.colors.colSubtext, filled: true };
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
        if (ext === "desktop") { Quickshell.execDetached(["gio", "launch", item.path]); return; }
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
        if (ext === "desktop") { Quickshell.execDetached(["gio", "launch", item.path]); return; }
        if (ext === "appimage") { Quickshell.execDetached([item.path]); return; }
        if (item.isExec) {
            if (isTextOrCode(item.name)) {
                if (root.execBehavior === "run") { runExecutable(item, true); return; }
                if (root.execBehavior === "view") { Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", item.path]); return; }
                root.modalTargetItem = item; root.modalType = "execAsk"; return;
            } else {
                if (root.execBehavior === "run") { runExecutable(item, false); return; }
                root.modalTargetItem = item; root.modalType = "execAsk"; return;
            }
        }
        if (isArchiveFile(item.name)) root.startExtract(item, "--folder");
        else if (isImageFile(item.name)) Quickshell.execDetached(["/home/lex/.local/bin/kanso-viewer", item.path]);
        else if (ext === "pdf") Quickshell.execDetached(["/home/lex/.local/bin/kanso-docs", item.path]);
        else if (isTextOrCode(item.name)) Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", item.path]);
        else Quickshell.execDetached(["xdg-open", item.path]);
    }

    // ---------- Selection, Clipboard, Conflicts & Undo ----------
    function isSelected(p) { return selectedPaths.indexOf(p) >= 0; }
    function selectAll() { selectedPaths = filteredItems.map(it => it.path); }
    function clearSelection() { selectedPaths = []; lastSelectedIdx = -1; }

    function handleItemClick(item, idx, modifiers) {
        if (modifiers & Qt.ControlModifier) {
            let arr = selectedPaths.slice();
            const pos = arr.indexOf(item.path);
            if (pos >= 0) arr.splice(pos, 1); else arr.push(item.path);
            selectedPaths = arr; lastSelectedIdx = idx;
        } else if ((modifiers & Qt.ShiftModifier) && lastSelectedIdx >= 0) {
            const lo = Math.min(lastSelectedIdx, idx);
            const hi = Math.max(lastSelectedIdx, idx);
            let arr = [];
            for (let i = lo; i <= hi; i++) if (filteredItems[i]) arr.push(filteredItems[i].path);
            selectedPaths = arr;
        } else {
            selectedPaths = [item.path]; lastSelectedIdx = idx;
            if (root.singleClickToOpen) openFileNative(item);
        }
    }

    function copySelected(cut) {
        if (selectedPaths.length === 0) return;
        clipboard = { paths: selectedPaths.slice(), cut: cut };
        showToast((cut ? "Cut " : "Copied ") + selectedPaths.length + (selectedPaths.length === 1 ? " item" : " items"));
    }

    Process {
        id: checkConflictsProc
        property var cmd: ["true"]
        command: cmd
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text.trim() || "[]");
                    if (Array.isArray(arr) && arr.length > 0) {
                        root.pendingConflicts = arr; root.modalType = "conflict"; return;
                    }
                } catch (e) {}
                root.executePaste("rename");
            }
        }
    }

    function executePaste(conflictMode) {
        if (!pendingPaste) return;
        const p = pendingPaste;
        runAction(["/home/lex/.local/bin/kanso-files-helper", "paste", p.destDir, p.cut ? "1" : "0", conflictMode].concat(p.paths));
        if (p.cut && clipboard) clipboard = null;
        pendingPaste = null; pendingConflicts = [];
    }

    function pasteClipboard() {
        if (!clipboard || !clipboard.paths || clipboard.paths.length === 0 || isVirtualDir) return;
        pendingPaste = { destDir: currentPath, cut: clipboard.cut, paths: clipboard.paths.slice() };
        checkConflictsProc.cmd = ["/home/lex/.local/bin/kanso-files-helper", "check-conflicts", currentPath].concat(clipboard.paths);
        checkConflictsProc.running = false; checkConflictsProc.running = true;
    }

    function trashSelected() {
        if (selectedPaths.length === 0) return;
        if (inTrash) { deleteSelectedPermanently(); return; }
        const names = selectedItems.map(it => it.name);
        let st = undoStack.slice(); st.push({ type: "trash", names: names }); undoStack = st;
        runAction(["gio", "trash"].concat(selectedPaths));
        showToast(selectedPaths.length === 1 ? `Moved "${names[0]}" to Trash` : `Moved ${selectedPaths.length} items to Trash`, true);
        clearSelection();
    }

    function deleteSelectedPermanently() {
        if (selectedPaths.length === 0) return;
        if (confirmPermanentDelete) modalType = "confirmDelete";
        else { runAction(["rm", "-rf"].concat(selectedPaths)); clearSelection(); }
    }

    function performUndo() {
        if (undoStack.length === 0) return;
        let st = undoStack.slice(); const act = st.pop(); undoStack = st;
        if (act.type === "rename") {
            runAction(["mv", act.toPath, act.fromPath]);
            showToast(`Renamed back to "${folderLabel(act.fromPath)}"`);
        } else if (act.type === "trash") {
            for (const n of act.names) runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", `${homeDir}/.local/share/Trash/files/${n}`]);
            showToast("Restored from Trash");
        }
        toastVisible = false;
    }

    function openRenameDialog() { if (!primarySelected || isVirtualDir) return; modalTargetItem = primarySelected; modalInputText = primarySelected.name; modalType = "rename"; }
    function openNewFolderDialog() { if (isVirtualDir) return; modalInputText = "New Folder"; modalType = "newFolder"; }
    function openNewFileDialog() { if (isVirtualDir) return; modalInputText = "untitled.txt"; modalType = "newFile"; }
    function openCompressDialog() {
        if (selectedItems.length === 0 || isVirtualDir) return;
        const base = selectedItems.length === 1 ? selectedItems[0].name.replace(/\.[^.]+$/, "") : folderLabel(currentPath);
        modalInputText = base || "archive"; compressFormat = "zip"; modalType = "compress";
    }

    function closeAllPopups() { showHamburgerMenu = false; showViewMenu = false; showFabMenu = false; showContextMenu = false; }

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
        tab.path = newPath; tab.title = folderLabel(newPath);
        t[activeTab] = tab; tabs = t;
        lastDirStamp = "";
        clearSelection();
        if (searchActive) { searchActive = false; searchQuery = ""; }
        loadDir(true);
    }

    function goUp() {
        if (currentPath === "/" || isVirtualDir) return;
        const parts = currentPath.split("/").filter(s => s.length > 0);
        if (parts.length <= 1) openPath("/", true);
        else openPath("/" + parts.slice(0, -1).join("/"), true);
    }

    function newTab(path) {
        const p = path || currentPath;
        let t = tabs.slice(); t.push({ path: p, history: [], forward: [], title: folderLabel(p) });
        tabs = t; activeTab = tabs.length - 1;
        clearSelection(); loadDir(true);
    }

    function closeTab(idx) {
        if (tabs.length <= 1) return;
        let t = tabs.slice(); t.splice(idx, 1); tabs = t;
        if (activeTab >= tabs.length) activeTab = tabs.length - 1;
        else if (idx < activeTab) activeTab -= 1;
        clearSelection(); loadDir(true);
    }

    function goBack() {
        if (!canGoBack) return;
        let t = tabs.slice(); let tab = Object.assign({}, t[activeTab]);
        const prev = tab.history[tab.history.length - 1];
        tab.history = tab.history.slice(0, -1);
        tab.forward = (tab.forward || []).concat([tab.path]);
        tab.path = prev; tab.title = folderLabel(prev);
        t[activeTab] = tab; tabs = t;
        clearSelection(); loadDir(true);
    }

    function goForward() {
        if (!canGoForward) return;
        let t = tabs.slice(); let tab = Object.assign({}, t[activeTab]);
        const nxt = tab.forward[tab.forward.length - 1];
        tab.forward = tab.forward.slice(0, -1);
        tab.history = (tab.history || []).concat([tab.path]);
        tab.path = nxt; tab.title = folderLabel(nxt);
        t[activeTab] = tab; tabs = t;
        clearSelection(); loadDir(true);
    }

    function loadDir(animate) {
        listProc.running = false;
        listProc.targetPath = currentPath;
        listProc.includeHidden = showHidden;
        listProc.animateNext = animate === true;
        listProc.running = true;
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        loadBookmarksProc.running = true;
        loadStarredProc.running = true;
        mountsProc.running = true;
        loadPrefsProc.running = true;
    }

    // =========================================================================
    // MAIN MATERIAL 3 WINDOW BODY (No duplicate titlebar, Tonal Elevation)
    // =========================================================================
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

            if (ctrl && shift && event.key === Qt.Key_N) { root.openNewFolderDialog(); event.accepted = true; return; }
            if (ctrl && alt && event.key === Qt.Key_N) { root.openNewFileDialog(); event.accepted = true; return; }

            if (ctrl && !alt) {
                if (event.key === Qt.Key_A) { root.selectAll(); event.accepted = true; }
                else if (event.key === Qt.Key_C) { root.copySelected(false); event.accepted = true; }
                else if (event.key === Qt.Key_X) { root.copySelected(true); event.accepted = true; }
                else if (event.key === Qt.Key_V) { root.pasteClipboard(); event.accepted = true; }
                else if (event.key === Qt.Key_Z) { root.performUndo(); event.accepted = true; }
                else if (event.key === Qt.Key_T) { root.newTab(); event.accepted = true; }
                else if (event.key === Qt.Key_W) { root.closeTab(root.activeTab); event.accepted = true; }
                else if (event.key === Qt.Key_Tab) {
                    if (root.tabs.length > 1) { root.activeTab = (root.activeTab + 1) % root.tabs.length; root.clearSelection(); root.loadDir(true); }
                    event.accepted = true;
                }
                else if (event.key === Qt.Key_H) { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(false); event.accepted = true; }
                else if (event.key === Qt.Key_L) { root.editingPath = true; pathInput.forceActiveFocus(); pathInput.selectAll(); event.accepted = true; }
                else if (event.key === Qt.Key_F) { root.searchActive = true; searchField.forceActiveFocus(); event.accepted = true; }
                else if (event.key === Qt.Key_R) { root.loadDir(true); event.accepted = true; }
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
                if (event.key === Qt.Key_Delete) { if (shift) root.deleteSelectedPermanently(); else root.trashSelected(); event.accepted = true; }
                else if (event.key === Qt.Key_F2) { root.openRenameDialog(); event.accepted = true; }
                else if (event.key === Qt.Key_F5) { root.loadDir(true); event.accepted = true; }
                else if (event.key === Qt.Key_Backspace) { root.goUp(); event.accepted = true; }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { if (root.primarySelected) root.openFileNative(root.primarySelected); event.accepted = true; }
                else if (event.key === Qt.Key_Escape) {
                    root.closeAllPopups();
                    if (root.searchActive) { root.searchActive = false; root.searchQuery = ""; searchField.text = ""; }
                    else root.clearSelection();
                    event.accepted = true;
                } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && !root.editingPath) {
                    root.searchActive = true;
                    searchField.text = searchField.text + event.text;
                    searchField.forceActiveFocus();
                    event.accepted = true;
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // =========================================================================
            // LEFT MATERIAL YOU SIDEBAR (Tonal surface, full-pill secondaryContainer)
            // =========================================================================
            Item {
                visible: root.sidebarVisible
                Layout.preferredWidth: 232
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 8; anchors.topMargin: 10; anchors.bottomMargin: 10
                    spacing: 6

                    StyledFlickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentHeight: sidebarListCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: sidebarListCol
                            width: parent.width
                            spacing: 2

                            Repeater {
                                model: [
                                    { name: "Recent", icon: "schedule", path: "recent://" },
                                    { name: "Starred", icon: "star", path: "starred://" },
                                    { name: "Home", icon: "home", path: root.homeDir },
                                    { name: "Desktop", icon: "desktop_windows", path: root.homeDir + "/Desktop" },
                                    { name: "Documents", icon: "description", path: root.homeDir + "/Documents" },
                                    { name: "Downloads", icon: "download", path: root.homeDir + "/Downloads" },
                                    { name: "Music", icon: "music_note", path: root.homeDir + "/Music" },
                                    { name: "Pictures", icon: "image", path: root.homeDir + "/Pictures" },
                                    { name: "Videos", icon: "movie", path: root.homeDir + "/Videos" },
                                    { name: "Trash", icon: "delete", path: "trash://" }
                                ]
                                delegate: RippleButton {
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true
                                    implicitHeight: 40
                                    buttonRadius: 20
                                    colBackground: active ? Appearance.m3colors.m3secondaryContainer : "transparent"
                                    colBackgroundHover: active ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                    onClicked: root.openPath(modelData.path, true)
                                    contentItem: RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                                        MaterialSymbol {
                                            text: modelData.icon; iconSize: 20
                                            fill: active ? 1 : 0
                                            color: active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                                        }
                                        StyledText {
                                            text: modelData.name; Layout.fillWidth: true
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: active ? Font.Bold : Font.Medium
                                            color: active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                        }
                                    }
                                }
                            }

                            Item { visible: root.bookmarks.length > 0; Layout.fillWidth: true; height: 10 }

                            // Bookmarks (× appears only on hover!)
                            Repeater {
                                model: root.bookmarks
                                delegate: Item {
                                    id: bmWrap
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true; implicitHeight: 38

                                    RippleButton {
                                        anchors.fill: parent; buttonRadius: 19
                                        colBackground: bmWrap.active ? Appearance.m3colors.m3secondaryContainer : "transparent"
                                        colBackgroundHover: bmWrap.active ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                        onClicked: root.openPath(modelData.path, true)
                                        contentItem: RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 8; spacing: 12
                                            MaterialSymbol {
                                                text: "bookmark"; iconSize: 18; fill: bmWrap.active ? 1 : 0
                                                color: bmWrap.active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                                            }
                                            StyledText {
                                                text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: bmWrap.active ? Font.Bold : Font.Medium
                                                color: bmWrap.active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                            }
                                            RippleButton {
                                                id: bmRemoveBtn
                                                opacity: (bmHover.containsMouse || hovered) ? 1.0 : 0.0
                                                Behavior on opacity { NumberAnimation { duration: 130 } }
                                                implicitWidth: 24; implicitHeight: 24; buttonRadius: 12; colBackground: "transparent"
                                                onClicked: root.toggleBookmark(modelData.path)
                                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 14; color: Appearance.m3colors.m3onSurfaceVariant }
                                                StyledToolTip { text: "Remove Bookmark" }
                                            }
                                        }
                                    }
                                    MouseArea { id: bmHover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                }
                            }

                            Item { Layout.fillWidth: true; height: 10 }

                            // Mounted Volumes (with disc icon for ISO + hover Eject button!)
                            Repeater {
                                model: root.mountedDrives
                                delegate: Item {
                                    id: mntWrap
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true; implicitHeight: 38

                                    RippleButton {
                                        anchors.fill: parent; buttonRadius: 19
                                        colBackground: mntWrap.active ? Appearance.m3colors.m3secondaryContainer : "transparent"
                                        colBackgroundHover: mntWrap.active ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                        onClicked: root.openPath(modelData.path, true)
                                        contentItem: RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 8; spacing: 12
                                            MaterialSymbol {
                                                text: modelData.icon || "usb"; iconSize: 18; fill: 1
                                                color: mntWrap.active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant
                                            }
                                            StyledText {
                                                text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                color: mntWrap.active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                            }
                                            RippleButton {
                                                opacity: (mntHover.containsMouse || hovered) ? 1.0 : 0.0
                                                Behavior on opacity { NumberAnimation { duration: 130 } }
                                                implicitWidth: 24; implicitHeight: 24; buttonRadius: 12; colBackground: "transparent"
                                                onClicked: { ejectProc.mountPath = modelData.path; ejectProc.running = false; ejectProc.running = true; }
                                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "eject"; iconSize: 14; color: Appearance.m3colors.m3onSurfaceVariant }
                                                StyledToolTip { text: "Eject Volume" }
                                            }
                                        }
                                    }
                                    MouseArea { id: mntHover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                }
                            }

                            RippleButton {
                                readonly property bool active: root.currentPath === "/"
                                Layout.fillWidth: true; implicitHeight: 40; buttonRadius: 20
                                colBackground: active ? Appearance.m3colors.m3secondaryContainer : "transparent"
                                colBackgroundHover: active ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                onClicked: root.openPath("/", true)
                                contentItem: RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 12
                                    MaterialSymbol { text: "hard_drive"; iconSize: 20; fill: active ? 1 : 0; color: active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurfaceVariant }
                                    StyledText {
                                        text: "File System"; Layout.fillWidth: true
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: active ? Font.Bold : Font.Medium
                                        color: active ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                    }
                                }
                            }
                        }
                    }

                    // Bottom Operations Progress Card
                    Rectangle {
                        visible: root.opRunning
                        Layout.fillWidth: true
                        implicitHeight: sideOpsCol.implicitHeight + 16
                        radius: 16
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        ColumnLayout {
                            id: sideOpsCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                MaterialSymbol { text: "downloading"; iconSize: 15; color: Appearance.colors.colPrimary }
                                StyledText { text: root.opTitle; Layout.fillWidth: true; elide: Text.ElideMiddle; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.DemiBold }
                                StyledText { text: Math.round(root.opProgress * 100) + "%"; font.pixelSize: 10; font.weight: Font.Bold; color: Appearance.colors.colPrimary }
                            }
                            Rectangle {
                                Layout.fillWidth: true; height: 5; radius: 3; color: Appearance.m3colors.m3surfaceContainerLowest
                                Rectangle {
                                    width: parent.width * root.opProgress; height: parent.height; radius: 3; color: Appearance.colors.colPrimary
                                    Behavior on width { NumberAnimation { duration: 150 } }
                                }
                            }
                        }
                    }
                }
            }

            // =========================================================================
            // RIGHT MAIN COLUMN (Topbar + Raised Material 3 File Card)
            // =========================================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 10
                Layout.rightMargin: 10
                Layout.bottomMargin: 10
                Layout.leftMargin: root.sidebarVisible ? 0 : 10
                spacing: 8

                // Topbar (Nav + Pill-Chip Pathbar + Search + View + Window Controls)
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 42

                    // Draggable empty space
                    MouseArea { anchors.fill: parent; onPressed: root.startSystemMove() }

                    RowLayout {
                        anchors.fill: parent
                        spacing: 6

                        RippleButton {
                            implicitWidth: 36; implicitHeight: 36; buttonRadius: 18; padding: 0
                            colBackground: Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: root.sidebarVisible = !root.sidebarVisible
                            contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "dock_to_left"; iconSize: 18 } }
                            StyledToolTip { text: "Toggle Sidebar" }
                        }

                        // Back / Forward pills
                        Rectangle {
                            implicitHeight: 36; implicitWidth: 72; radius: 18
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent; spacing: 0
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 18; padding: 0; colBackground: "transparent"
                                    enabled: root.canGoBack; opacity: enabled ? 1.0 : 0.35
                                    onClicked: root.goBack()
                                    contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 20 } }
                                }
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 18; padding: 0; colBackground: "transparent"
                                    enabled: root.canGoForward; opacity: enabled ? 1.0 : 0.35
                                    onClicked: root.goForward()
                                    contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 20 } }
                                }
                            }
                        }

                        // Material You Pill-Chip Pathbar / Search Bar
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40; radius: 20
                            color: Appearance.m3colors.m3surfaceContainerHigh

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 4

                                RowLayout {
                                    visible: root.searchActive; Layout.fillWidth: true; spacing: 6
                                    MaterialSymbol { text: "search"; iconSize: 18; color: Appearance.colors.colPrimary; Layout.leftMargin: 6 }
                                    TextInput {
                                        id: searchField; Layout.fillWidth: true
                                        color: Appearance.m3colors.m3onSurface; font.family: Appearance.font.family.main; font.pixelSize: Appearance.font.pixelSize.small
                                        onTextChanged: root.searchQuery = text
                                        Keys.onEscapePressed: { text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                        Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Search in " + root.folderLabel(root.currentPath) + "..."; color: Appearance.m3colors.m3onSurfaceVariant; font: parent.font; visible: !parent.text }
                                    }
                                    RippleButton {
                                        implicitWidth: 26; implicitHeight: 26; buttonRadius: 13; colBackground: "transparent"
                                        onClicked: { searchField.text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16 }
                                    }
                                }

                                RowLayout {
                                    visible: !root.searchActive && !root.editingPath
                                    Layout.fillWidth: true; spacing: 4
                                    Repeater {
                                        model: {
                                            if (root.currentPath === "trash://") return [{ label: "Trash", path: "trash://" }];
                                            if (root.currentPath === "recent://") return [{ label: "Recent", path: "recent://" }];
                                            if (root.currentPath === "starred://") return [{ label: "Starred", path: "starred://" }];
                                            const segs = root.currentPath.split("/").filter(Boolean);
                                            let acc = ""; let arr = [{ label: "/", path: "/" }];
                                            for (const s of segs) { acc += "/" + s; arr.push({ label: s, path: acc }); }
                                            return arr;
                                        }
                                        delegate: RippleButton {
                                            required property int index
                                            required property var modelData
                                            implicitHeight: 28; implicitWidth: chipLbl.implicitWidth + 18; buttonRadius: 14
                                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                                            colBackgroundHover: Appearance.m3colors.m3secondaryContainer
                                            onClicked: root.openPath(modelData.path, true)
                                            contentItem: StyledText {
                                                id: chipLbl; anchors.centerIn: parent
                                                text: modelData.label
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.weight: Font.Medium
                                                color: Appearance.m3colors.m3onSurface
                                            }
                                        }
                                    }
                                    MouseArea {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        onClicked: { if (!root.isVirtualDir) { root.editingPath = true; pathInput.forceActiveFocus(); pathInput.selectAll(); } }
                                    }
                                }

                                TextInput {
                                    id: pathInput
                                    visible: !root.searchActive && root.editingPath
                                    Layout.fillWidth: true; Layout.leftMargin: 8; text: root.currentPath
                                    color: Appearance.m3colors.m3onSurface; font.family: Appearance.font.family.main; font.pixelSize: Appearance.font.pixelSize.small
                                    onAccepted: { root.editingPath = false; root.openPath(text.trim(), true); bodyRoot.forceActiveFocus(); }
                                    Keys.onEscapePressed: { root.editingPath = false; bodyRoot.forceActiveFocus(); }
                                }

                                RippleButton {
                                    visible: !root.isVirtualDir && !root.searchActive
                                    implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"
                                    onClicked: root.toggleBookmark()
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent; fill: root.isCurrentBookmarked ? 1 : 0
                                        text: root.isCurrentBookmarked ? "bookmark" : "bookmark_add"
                                        iconSize: 17; color: root.isCurrentBookmarked ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurfaceVariant
                                    }
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 36; implicitHeight: 36; buttonRadius: 18; padding: 0
                            colBackground: root.searchActive ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: {
                                root.searchActive = !root.searchActive;
                                if (root.searchActive) searchField.forceActiveFocus();
                                else { searchField.text = ""; bodyRoot.forceActiveFocus(); }
                            }
                            contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "search"; iconSize: 18 } }
                            StyledToolTip { text: "Search (Ctrl+F)" }
                        }

                        Rectangle {
                            implicitHeight: 36; implicitWidth: 68; radius: 18
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent; spacing: 0
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 18; padding: 0; colBackground: "transparent"
                                    onClicked: { root.viewMode = (root.viewMode === "grid") ? "list" : "grid"; root.savePrefs(); }
                                    contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: root.viewMode === "grid" ? "view_list" : "grid_view"; iconSize: 18 } }
                                }
                                RippleButton {
                                    implicitWidth: 26; Layout.fillHeight: true; buttonRadius: 18; padding: 0
                                    colBackground: root.showViewMenu ? Appearance.m3colors.m3secondaryContainer : "transparent"
                                    onClicked: { const n = !root.showViewMenu; root.closeAllPopups(); root.showViewMenu = n; }
                                    contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "arrow_drop_down"; iconSize: 18 } }
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 36; implicitHeight: 36; buttonRadius: 18; padding: 0
                            colBackground: root.showHamburgerMenu ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: { const n = !root.showHamburgerMenu; root.closeAllPopups(); root.showHamburgerMenu = n; }
                            contentItem: Item { anchors.fill: parent; MaterialSymbol { anchors.centerIn: parent; text: "menu"; iconSize: 18 } }
                            StyledToolTip { text: "Menu" }
                        }
                    }
                }

                // Tab Bar (only when multiple tabs are open)
                StyledFlickable {
                    visible: root.tabs.length > 1
                    Layout.fillWidth: true; implicitHeight: 34; contentWidth: tabRow.implicitWidth; contentHeight: 34; clip: true
                    RowLayout {
                        id: tabRow; spacing: 6
                        Repeater {
                            model: root.tabs
                            Rectangle {
                                required property int index
                                required property var modelData
                                implicitHeight: 32; implicitWidth: tabInner.implicitWidth + 18; radius: 16
                                color: index === root.activeTab ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                RowLayout {
                                    id: tabInner; anchors.centerIn: parent; spacing: 6
                                    MouseArea {
                                        Layout.preferredWidth: tabTitleLbl.implicitWidth + 8; Layout.preferredHeight: 28
                                        onClicked: { root.activeTab = index; root.clearSelection(); root.loadDir(true); }
                                        StyledText {
                                            id: tabTitleLbl; anchors.centerIn: parent; text: modelData.title
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: index === root.activeTab ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                            font.weight: index === root.activeTab ? Font.Bold : Font.Medium
                                        }
                                    }
                                    RippleButton {
                                        implicitWidth: 18; implicitHeight: 18; buttonRadius: 9; colBackground: "transparent"
                                        onClicked: root.closeTab(index)
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 12 }
                                    }
                                }
                            }
                        }
                    }
                }

                // =========================================================================
                // RAISED MATERIAL 3 FILE PANEL (surfaceContainerLow, radius: 28, no borders)
                // =========================================================================
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 28
                    color: Appearance.m3colors.m3surfaceContainerLow
                    clip: true

                    Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

                    // Trash Banner inside raised panel
                    Rectangle {
                        id: trashBanner
                        visible: root.inTrash
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                        height: 44; radius: 16
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 10; spacing: 10
                            MaterialSymbol { text: "delete_outline"; iconSize: 18; color: Appearance.colors.colPrimary }
                            StyledText { text: "Trash"; font.weight: Font.Bold; Layout.fillWidth: true }
                            RippleButton {
                                visible: root.selectedItems.length > 0
                                implicitHeight: 30; implicitWidth: 92; buttonRadius: 15; colBackground: Appearance.colors.colPrimary
                                onClicked: { for (const it of root.selectedItems) root.runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", it.path]); root.clearSelection(); }
                                contentItem: StyledText { anchors.centerIn: parent; text: "Restore"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                            RippleButton {
                                implicitHeight: 30; implicitWidth: 108; buttonRadius: 15; colBackground: Appearance.m3colors.m3errorContainer
                                onClicked: { root.runAction(["gio", "trash", "--empty"]); root.showToast("Trash emptied"); }
                                contentItem: StyledText { anchors.centerIn: parent; text: "Empty Trash"; color: Appearance.m3colors.m3onErrorContainer; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                        }
                    }

                    // File View Container (animated with MultiEffect GPU Micro-Blur!)
                    Item {
                        id: fileViewContainer
                        anchors.fill: parent
                        anchors.topMargin: root.inTrash ? 66 : 12
                        anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.bottomMargin: 30
                        scale: root.dirScale
                        opacity: root.dirOpacity

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: (mouse) => {
                                root.closeAllPopups();
                                root.clearSelection();
                                bodyRoot.forceActiveFocus();
                                if (mouse.button === Qt.RightButton) {
                                    const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                    root.ctxX = pt.x; root.ctxY = pt.y;
                                    root.ctxOnEmpty = true; root.showContextMenu = true;
                                }
                            }
                        }

                        // Empty state
                        ColumnLayout {
                            visible: root.filteredItems.length === 0
                            anchors.centerIn: parent; spacing: 8
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.inTrash ? "delete_outline" : (root.currentPath === "starred://" ? "star_outline" : "folder_open")
                                iconSize: 54; color: Appearance.m3colors.m3onSurfaceVariant; opacity: 0.5
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.searchQuery ? "No matching files" : (root.inTrash ? "Trash is empty" : "Folder is empty")
                                color: Appearance.m3colors.m3onSurfaceVariant
                            }
                        }

                        // GRID VIEW with Elastic Displaced Transition & Coordinate Ripple
                        GridView {
                            id: gridView
                            visible: root.viewMode === "grid" && root.filteredItems.length > 0
                            anchors.fill: parent; clip: true; cacheBuffer: 600
                            readonly property int targetCellW: root.gridSize === "small" ? 112 : (root.gridSize === "large" ? 156 : 132)
                            readonly property int cols: Math.max(1, Math.floor(width / targetCellW))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: root.gridSize === "small" ? 96 : (root.gridSize === "large" ? 128 : 112)

                            displaced: Transition {
                                NumberAnimation { properties: "x,y"; duration: 250; easing.type: Easing.OutCubic }
                            }

                            model: root.filteredItems
                            delegate: Item {
                                id: gridTile
                                required property int index
                                required property var modelData
                                width: gridView.cellWidth; height: gridView.cellHeight
                                readonly property bool selected: root.isSelected(modelData.path)
                                readonly property var meta: root.fileTypeMeta(modelData)
                                readonly property bool isImg: root.showThumbnails && !modelData.isDir && root.isImageFile(modelData.name)
                                readonly property bool starred: root.isStarred(modelData.path)

                                Rectangle {
                                    id: tileCard
                                    anchors.fill: parent; anchors.margins: 4; radius: 16; clip: true
                                    color: gridTile.selected
                                        ? Appearance.m3colors.m3secondaryContainer
                                        : (tileMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")

                                    // Coordinate-based Material Ripple
                                    Rectangle {
                                        id: clickRipple
                                        property real rx: 0; property real ry: 0
                                        x: rx - width / 2; y: ry - height / 2
                                        width: 0; height: width; radius: width / 2
                                        color: Qt.alpha(Appearance.colors.colPrimary, 0.28)
                                        opacity: 0
                                        ParallelAnimation {
                                            id: rippleAnim
                                            NumberAnimation { target: clickRipple; property: "width"; from: 0; to: tileCard.width * 2.2; duration: 320; easing.type: Easing.OutCubic }
                                            SequentialAnimation {
                                                NumberAnimation { target: clickRipple; property: "opacity"; from: 0.9; to: 0.0; duration: 320; easing.type: Easing.OutQuad }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent; anchors.margins: 8; spacing: 6

                                        Rectangle {
                                            visible: gridTile.isImg
                                            Layout.alignment: Qt.AlignHCenter
                                            width: root.gridSize === "small" ? 38 : (root.gridSize === "large" ? 58 : 48)
                                            height: width; radius: 10
                                            color: Appearance.m3colors.m3surfaceContainerLowest; clip: true
                                            Image {
                                                anchors.fill: parent; source: gridTile.isImg ? ("file://" + modelData.path) : ""
                                                fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 96; sourceSize.height: 96
                                            }
                                        }

                                        Item {
                                            visible: !gridTile.isImg
                                            Layout.alignment: Qt.AlignHCenter
                                            width: 52; height: root.gridSize === "small" ? 38 : (root.gridSize === "large" ? 54 : 46)
                                            MaterialSymbol {
                                                anchors.centerIn: parent; text: gridTile.meta.icon
                                                fill: gridTile.meta.filled ? 1 : 0
                                                iconSize: root.gridSize === "small" ? 34 : (root.gridSize === "large" ? 46 : 40)
                                                color: gridTile.meta.color
                                            }
                                            Rectangle {
                                                visible: !modelData.isDir && root.fileBadgeLabel(modelData).length > 0
                                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                                implicitWidth: extBadgeTxt.implicitWidth + 8; implicitHeight: 15; radius: 6
                                                color: Appearance.m3colors.m3surfaceContainerLowest
                                                StyledText {
                                                    id: extBadgeTxt; anchors.centerIn: parent
                                                    text: root.fileBadgeLabel(modelData)
                                                    font.pixelSize: 9; font.weight: Font.Bold; color: gridTile.meta.color
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter
                                            text: modelData.name; elide: Text.ElideMiddle; maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: gridTile.selected ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                        }
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onPressed: (mouse) => {
                                            clickRipple.rx = mouse.x; clickRipple.ry = mouse.y;
                                            rippleAnim.restart();
                                        }
                                        onClicked: (mouse) => {
                                            root.closeAllPopups(); bodyRoot.forceActiveFocus();
                                            if (mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) { root.selectedPaths = [modelData.path]; root.lastSelectedIdx = gridTile.index; }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x; root.ctxY = pt.y; root.ctxOnEmpty = false; root.showContextMenu = true;
                                            } else {
                                                root.handleItemClick(modelData, gridTile.index, mouse.modifiers);
                                            }
                                        }
                                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root.openFileNative(modelData); }
                                    }

                                    RippleButton {
                                        visible: !root.inTrash && (gridTile.starred || tileMouse.containsMouse)
                                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 4
                                        implicitWidth: 22; implicitHeight: 22; buttonRadius: 11; colBackground: "transparent"
                                        onClicked: root.toggleStar(modelData.path)
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "star"; fill: gridTile.starred ? 1 : 0; iconSize: 15; color: gridTile.starred ? "#ebcb8b" : Appearance.m3colors.m3onSurfaceVariant }
                                    }
                                }
                            }
                        }

                        // LIST VIEW
                        ColumnLayout {
                            visible: root.viewMode === "list" && root.filteredItems.length > 0
                            anchors.fill: parent; spacing: 4
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 30; radius: 10; color: Appearance.m3colors.m3surfaceContainer
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 42; anchors.rightMargin: 36; spacing: 12
                                    StyledText { text: "Name"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.m3colors.m3onSurfaceVariant }
                                    StyledText { text: "Size"; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.m3colors.m3onSurfaceVariant }
                                    StyledText { text: "Type"; Layout.preferredWidth: 130; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.m3colors.m3onSurfaceVariant }
                                    StyledText { text: "Modified"; Layout.preferredWidth: 120; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.m3colors.m3onSurfaceVariant }
                                }
                            }
                            ListView {
                                id: listView
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 2; cacheBuffer: 600
                                model: root.filteredItems
                                delegate: Rectangle {
                                    id: listRow
                                    required property int index
                                    required property var modelData
                                    width: listView.width; height: 40; radius: 12
                                    readonly property bool selected: root.isSelected(modelData.path)
                                    readonly property var meta: root.fileTypeMeta(modelData)
                                    readonly property bool starred: root.isStarred(modelData.path)
                                    color: selected ? Appearance.m3colors.m3secondaryContainer : (rowMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 12
                                        MaterialSymbol { text: listRow.meta.icon; fill: listRow.meta.filled ? 1 : 0; iconSize: 20; color: listRow.meta.color }
                                        StyledText { text: modelData.name; Layout.fillWidth: true; elide: Text.ElideMiddle; font.pixelSize: Appearance.font.pixelSize.small; color: listRow.selected ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface }
                                        StyledText { text: modelData.sizeHuman || "—"; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant }
                                        StyledText { text: modelData.typeLabel || ""; Layout.preferredWidth: 130; elide: Text.ElideRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant }
                                        StyledText { text: modelData.mtimeHuman || ""; Layout.preferredWidth: 120; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant }
                                        RippleButton {
                                            visible: !root.inTrash
                                            opacity: (listRow.starred || rowMouse.containsMouse) ? 1.0 : 0.0
                                            implicitWidth: 24; implicitHeight: 24; buttonRadius: 12; colBackground: "transparent"
                                            onClicked: root.toggleStar(modelData.path)
                                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "star"; fill: listRow.starred ? 1 : 0; iconSize: 16; color: listRow.starred ? "#ebcb8b" : Appearance.m3colors.m3onSurfaceVariant }
                                        }
                                    }
                                    MouseArea {
                                        id: rowMouse; anchors.fill: parent; anchors.rightMargin: 32; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: (mouse) => {
                                            root.closeAllPopups(); bodyRoot.forceActiveFocus();
                                            if (mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) { root.selectedPaths = [modelData.path]; root.lastSelectedIdx = listRow.index; }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x; root.ctxY = pt.y; root.ctxOnEmpty = false; root.showContextMenu = true;
                                            } else {
                                                root.handleItemClick(modelData, listRow.index, mouse.modifiers);
                                            }
                                        }
                                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root.openFileNative(modelData); }
                                    }
                                }
                            }
                        }
                    }

                    // GPU Micro-Blur Effect (zero GPU cost at rest: blurEnabled: blur > 0.01)
                    MultiEffect {
                        anchors.fill: fileViewContainer
                        source: fileViewContainer
                        blurEnabled: blur > 0.01
                        blur: root.dirBlur
                        blurMax: 32
                        visible: root.dirBlur > 0.01
                    }

                    // Footer Status inside bottom-left of raised panel
                    StyledText {
                        anchors.left: parent.left; anchors.bottom: parent.bottom
                        anchors.leftMargin: 20; anchors.bottomMargin: 10
                        text: root.selectedItems.length > 0
                            ? `${root.selectedItems.length} selected` + (root.selectedItems.length === 1 && root.selectedItems[0].sizeHuman ? ` (${root.selectedItems[0].sizeHuman})` : "")
                            : root.statusMsg
                        color: Appearance.m3colors.m3onSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }

                    // Material 3 Floating Action Button (FAB)
                    Item {
                        visible: !root.isVirtualDir
                        anchors.right: parent.right; anchors.bottom: parent.bottom
                        anchors.rightMargin: 20; anchors.bottomMargin: 18
                        width: 56; height: 56

                        Rectangle {
                            anchors.fill: parent; anchors.topMargin: 3; anchors.bottomMargin: -3
                            radius: 16; color: Qt.rgba(0, 0, 0, 0.28)
                        }

                        RippleButton {
                            id: fabBtn
                            anchors.fill: parent
                            padding: 0
                            buttonRadius: 16
                            colBackground: Appearance.m3colors.m3primaryContainer
                            colBackgroundHover: Qt.lighter(Appearance.m3colors.m3primaryContainer, 1.12)
                            onClicked: { const n = !root.showFabMenu; root.closeAllPopups(); root.showFabMenu = n; }
                            contentItem: Item {
                                anchors.fill: parent
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: root.showFabMenu ? "close" : "add"
                                    iconSize: 24
                                    color: Appearance.m3colors.m3onPrimaryContainer
                                }
                            }
                            StyledToolTip { text: "Create New..." }
                        }
                    }
                }
            }
        }

        // =========================================================================
        // FLOATING POPOVERS & CONTEXT MENU
        // =========================================================================
        MouseArea {
            visible: root.showHamburgerMenu || root.showViewMenu || root.showFabMenu || root.showContextMenu
            enabled: visible
            anchors.fill: parent; hoverEnabled: true; preventStealing: true
            onPressed: (m) => { m.accepted = true; root.closeAllPopups(); }
            onWheel: (w) => w.accepted = true
        }

        // FAB Quick Action Menu
        Rectangle {
            visible: opacity > 0
            opacity: root.showFabMenu ? 1.0 : 0.0
            scale: root.showFabMenu ? 1.0 : 0.92
            transformOrigin: Item.BottomRight
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.rightMargin: 30; anchors.bottomMargin: 94
            width: 196; implicitHeight: fabMenuCol.implicitHeight + 12
            radius: 16; color: Appearance.m3colors.m3surfaceContainerHigh
            ColumnLayout {
                id: fabMenuCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                RippleButton {
                    Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 10; colBackground: "transparent"
                    onClicked: { root.closeAllPopups(); root.openNewFolderDialog(); }
                    contentItem: RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        MaterialSymbol { text: "create_new_folder"; iconSize: 18; color: Appearance.colors.colPrimary }
                        StyledText { text: "New Folder..."; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                    }
                }
                RippleButton {
                    Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 10; colBackground: "transparent"
                    onClicked: { root.closeAllPopups(); root.openNewFileDialog(); }
                    contentItem: RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        MaterialSymbol { text: "note_add"; iconSize: 18; color: Appearance.colors.colPrimary }
                        StyledText { text: "New File..."; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                    }
                }
            }
        }

        // View & Sort Popover
        Rectangle {
            visible: opacity > 0
            opacity: root.showViewMenu ? 1.0 : 0.0
            scale: root.showViewMenu ? 1.0 : 0.94
            transformOrigin: Item.TopRight
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
            anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 56; anchors.rightMargin: 54
            width: 224; implicitHeight: viewMenuCol.implicitHeight + 12
            radius: 16; color: Appearance.m3colors.m3surfaceContainerHigh
            ColumnLayout {
                id: viewMenuCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                StyledText { text: "Sort"; font.pixelSize: 11; font.weight: Font.Bold; color: Appearance.m3colors.m3onSurfaceVariant; leftPadding: 10; topPadding: 4 }
                Repeater {
                    model: [
                        { label: "A–Z", key: "name", asc: true },
                        { label: "Z–A", key: "name", asc: false },
                        { label: "Last Modified", key: "mtime", asc: false },
                        { label: "Size", key: "size", asc: false },
                        { label: "Type", key: "type", asc: true }
                    ]
                    delegate: RippleButton {
                        required property var modelData
                        readonly property bool chosen: root.sortBy === modelData.key && root.sortAsc === modelData.asc
                        Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 10; colBackground: "transparent"
                        onClicked: { root.sortBy = modelData.key; root.sortAsc = modelData.asc; root.savePrefs(); root.closeAllPopups(); }
                        contentItem: RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                            MaterialSymbol { visible: chosen; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                        }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25) }
                RippleButton {
                    Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 10; colBackground: "transparent"
                    onClicked: { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(false); root.closeAllPopups(); }
                    contentItem: RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        StyledText { text: "Show Hidden Files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                        MaterialSymbol { visible: root.showHidden; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                    }
                }
                RippleButton {
                    Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 10; colBackground: "transparent"
                    onClicked: { root.foldersFirst = !root.foldersFirst; root.savePrefs(); root.closeAllPopups(); }
                    contentItem: RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        StyledText { text: "Folders Before Files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                        MaterialSymbol { visible: root.foldersFirst; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                    }
                }
            }
        }

        // Hamburger Menu Popover
        Rectangle {
            visible: opacity > 0
            opacity: root.showHamburgerMenu ? 1.0 : 0.0
            scale: root.showHamburgerMenu ? 1.0 : 0.94
            transformOrigin: Item.TopRight
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
            anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 56; anchors.rightMargin: 12
            width: 244; implicitHeight: hamCol.implicitHeight + 12
            radius: 16; color: Appearance.m3colors.m3surfaceContainerHigh
            ColumnLayout {
                id: hamCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                Repeater {
                    model: [
                        { label: "New Tab", icon: "tab", shortcut: "Ctrl+T", act: "newTab" },
                        { label: "New Folder...", icon: "create_new_folder", shortcut: "Ctrl+Shift+N", act: "newFolder" },
                        { label: "New File...", icon: "note_add", shortcut: "Ctrl+Alt+N", act: "newFile" },
                        { label: "Undo", icon: "undo", shortcut: "Ctrl+Z", act: "undo" },
                        { label: "Select All", icon: "select_all", shortcut: "Ctrl+A", act: "selectAll" },
                        { label: "Open in Terminal", icon: "terminal", shortcut: "", act: "terminal" },
                        { label: "---" },
                        { label: "Preferences", icon: "tune", shortcut: "Ctrl+,", act: "prefs" },
                        { label: "Keyboard Shortcuts", icon: "keyboard", shortcut: "", act: "shortcuts" },
                        { label: "About Kanso Files", icon: "info", shortcut: "", act: "about" }
                    ]
                    delegate: Item {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: modelData.label === "---" ? 9 : 34
                        Rectangle { visible: modelData.label === "---"; anchors.centerIn: parent; width: parent.width - 12; height: 1; color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25) }
                        RippleButton {
                            visible: modelData.label !== "---"
                            enabled: modelData.act !== "undo" || root.undoStack.length > 0
                            opacity: enabled ? 1.0 : 0.45
                            anchors.fill: parent; buttonRadius: 10; colBackground: "transparent"
                            onClicked: {
                                root.closeAllPopups();
                                const a = modelData.act;
                                if (a === "newTab") root.newTab();
                                else if (a === "newFolder") root.openNewFolderDialog();
                                else if (a === "newFile") root.openNewFileDialog();
                                else if (a === "undo") root.performUndo();
                                else if (a === "selectAll") root.selectAll();
                                else if (a === "terminal") Quickshell.execDetached(["ghostty", `--working-directory=${root.currentPath}`]);
                                else if (a === "prefs") root.modalType = "preferences";
                                else if (a === "shortcuts") root.modalType = "shortcuts";
                                else if (a === "about") root.modalType = "about";
                            }
                            contentItem: RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                MaterialSymbol { text: modelData.icon || ""; iconSize: 17; color: Appearance.m3colors.m3onSurface }
                                StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                StyledText { text: modelData.shortcut || ""; font.pixelSize: 10; color: Appearance.m3colors.m3onSurfaceVariant }
                            }
                        }
                    }
                }
            }
        }

        // Right-Click Context Menu
        Rectangle {
            id: ctxMenu
            visible: opacity > 0
            opacity: root.showContextMenu ? 1.0 : 0.0
            scale: root.showContextMenu ? 1.0 : 0.94
            transformOrigin: Item.TopLeft
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
            x: Math.min(root.ctxX, Math.max(8, bodyRoot.width - width - 10))
            y: Math.min(root.ctxY, Math.max(8, bodyRoot.height - height - 10))
            width: 230; implicitHeight: ctxCol.implicitHeight + 12
            radius: 16; color: Appearance.m3colors.m3surfaceContainerHigh

            ColumnLayout {
                id: ctxCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                Repeater {
                    model: {
                        if (root.ctxOnEmpty) {
                            return [
                                { label: "New Folder...", icon: "create_new_folder", act: "newFolder", enabled: !root.isVirtualDir },
                                { label: "New File...", icon: "note_add", act: "newFile", enabled: !root.isVirtualDir },
                                { label: "Paste", icon: "content_paste", act: "paste", enabled: root.clipboard !== null && !root.isVirtualDir },
                                { label: "---" },
                                { label: "Select All", icon: "select_all", act: "selectAll", enabled: true },
                                { label: "Open in Terminal", icon: "terminal", act: "terminal", enabled: !root.isVirtualDir },
                                { label: "Refresh", icon: "refresh", act: "refresh", enabled: true },
                                { label: "---" },
                                { label: "Properties", icon: "info", act: "propsFolder", enabled: !root.isVirtualDir }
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
                            if (single) {
                                arr.push({ label: "Rename...", icon: "drive_file_rename_outline", act: "rename", enabled: !root.isVirtualDir });
                                arr.push({ label: root.isStarred(it.path) ? "Unstar" : "Star", icon: "star", act: "star", enabled: true });
                            }
                            arr.push({ label: "---" });
                            if (single && it && !it.isDir && root.isArchiveFile(it.name)) {
                                arr.push({ label: "Extract Here", icon: "unarchive", act: "extractHere", enabled: true });
                                arr.push({ label: "Extract into Folder", icon: "folder_zip", act: "extractFolder", enabled: true });
                            }
                            if (!root.isVirtualDir) arr.push({ label: "Compress...", icon: "archive", act: "compress", enabled: true });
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
                        Layout.fillWidth: true; implicitHeight: modelData.label === "---" ? 8 : 32
                        Rectangle { visible: modelData.label === "---"; anchors.centerIn: parent; width: parent.width - 10; height: 1; color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25) }
                        RippleButton {
                            visible: modelData.label !== "---"
                            enabled: modelData.enabled !== false
                            opacity: enabled ? 1.0 : 0.45
                            anchors.fill: parent; buttonRadius: 10; colBackground: "transparent"
                            onClicked: {
                                root.closeAllPopups();
                                const a = modelData.act; const it = root.primarySelected;
                                if (a === "newFolder") root.openNewFolderDialog();
                                else if (a === "newFile") root.openNewFileDialog();
                                else if (a === "paste") root.pasteClipboard();
                                else if (a === "selectAll") root.selectAll();
                                else if (a === "terminal") Quickshell.execDetached(["ghostty", `--working-directory=${root.currentPath}`]);
                                else if (a === "refresh") root.loadDir(true);
                                else if (a === "propsFolder") root.openProperties(null);
                                else if (a === "open" && it) root.openFileNative(it);
                                else if (a === "openTab" && it) root.newTab(it.path);
                                else if (a === "run" && it) root.runExecutable(it, false);
                                else if (a === "runTerm" && it) root.runExecutable(it, true);
                                else if (a === "openWith" && it) root.openWithDialog(it);
                                else if (a === "cut") root.copySelected(true);
                                else if (a === "copy") root.copySelected(false);
                                else if (a === "rename") root.openRenameDialog();
                                else if (a === "star" && it) root.toggleStar(it.path);
                                else if (a === "extractHere" && it) root.startExtract(it, "--here");
                                else if (a === "extractFolder" && it) root.startExtract(it, "--folder");
                                else if (a === "compress") root.openCompressDialog();
                                else if (a === "copyPath" && it) { Quickshell.execDetached(["wl-copy", it.path]); root.showToast("Copied path to clipboard"); }
                                else if (a === "trash") root.trashSelected();
                                else if (a === "deletePerm") root.deleteSelectedPermanently();
                                else if (a === "restore") { for (const s of root.selectedItems) root.runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", s.path]); root.clearSelection(); }
                                else if (a === "propsItem" && it) root.openProperties(it);
                            }
                            contentItem: RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                MaterialSymbol { text: modelData.icon || ""; iconSize: 16; color: modelData.act === "deletePerm" ? "#bf616a" : Appearance.m3colors.m3onSurface }
                                StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small; color: modelData.act === "deletePerm" ? "#bf616a" : Appearance.m3colors.m3onSurface }
                            }
                        }
                    }
                }
            }
        }

        // Material 3 Toast
        Rectangle {
            visible: opacity > 0
            opacity: root.toastVisible ? 1.0 : 0.0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.toastVisible ? 28 : 14
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
            implicitWidth: toastRow.implicitWidth + 24; implicitHeight: 40; radius: 20
            color: Appearance.m3colors.m3surfaceContainerHighest
            RowLayout {
                id: toastRow; anchors.centerIn: parent; spacing: 10
                StyledText { text: root.toastText; font.pixelSize: Appearance.font.pixelSize.small }
                RippleButton {
                    visible: root.toastHasUndo; implicitHeight: 26; implicitWidth: 58; buttonRadius: 13
                    colBackground: Appearance.m3colors.m3secondaryContainer
                    onClicked: root.performUndo()
                    contentItem: StyledText { anchors.centerIn: parent; text: "Undo"; color: Appearance.m3colors.m3onSecondaryContainer; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                }
            }
        }

        // =========================================================================
        // MODAL DIALOGS (Clean M3 Cards, Full Backdrop Blocking, Zero Nested Boxes)
        // =========================================================================
        Rectangle {
            visible: opacity > 0
            opacity: root.modalType !== "" ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)
            Connections {
                target: root
                function onModalTypeChanged() { if (root.modalType === "") bodyRoot.forceActiveFocus(); }
            }
            MouseArea {
                enabled: root.modalType !== ""
                anchors.fill: parent; hoverEnabled: true; preventStealing: true
                onPressed: (m) => m.accepted = true; onWheel: (w) => w.accepted = true
                onClicked: root.modalType = ""
            }

            Rectangle {
                id: modalCard
                anchors.centerIn: parent
                readonly property real targetW: root.modalType === "preferences" || root.modalType === "openWith" || root.modalType === "shortcuts" ? 480 : (root.modalType === "about" ? 380 : 420)
                width: Math.min(parent.width - 32, targetW)
                height: Math.min(parent.height - 32, modalContentBox.implicitHeight + 40)
                scale: root.modalType !== "" ? 1.0 : 0.94
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0] } }
                radius: 24
                color: Appearance.m3colors.m3surfaceContainerHigh
                clip: true
                MouseArea { anchors.fill: parent; hoverEnabled: true; preventStealing: true; onPressed: (m) => m.accepted = true; onWheel: (w) => w.accepted = true }

                StyledFlickable {
                    anchors.fill: parent; anchors.margins: 20
                    contentHeight: modalContentBox.implicitHeight; clip: true

                    Item {
                        id: modalContentBox
                        width: parent.width
                        implicitHeight: {
                            if (dlgInput.visible) return dlgInput.implicitHeight;
                            if (dlgConflict.visible) return dlgConflict.implicitHeight;
                            if (dlgDelete.visible) return dlgDelete.implicitHeight;
                            if (dlgExec.visible) return dlgExec.implicitHeight;
                            if (dlgOpenWith.visible) return dlgOpenWith.implicitHeight;
                            if (dlgProps.visible) return dlgProps.implicitHeight;
                            if (dlgPrefs.visible) return dlgPrefs.implicitHeight;
                            if (dlgShortcuts.visible) return dlgShortcuts.implicitHeight;
                            if (dlgAbout.visible) return dlgAbout.implicitHeight;
                            return 120;
                        }

                        // 1. Text Input Modals
                        ColumnLayout {
                            id: dlgInput
                            visible: ["newFolder", "newFile", "rename", "compress"].includes(root.modalType)
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            spacing: 14
                            StyledText {
                                text: root.modalType === "newFolder" ? "New Folder" : (root.modalType === "newFile" ? "New File" : (root.modalType === "rename" ? "Rename" : "Compress"))
                                font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 44; radius: 14
                                color: Appearance.m3colors.m3surfaceContainerLowest
                                border.width: 1; border.color: Appearance.colors.colPrimary
                                TextInput {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: Text.AlignVCenter
                                    text: root.modalInputText; onTextChanged: root.modalInputText = text
                                    color: Appearance.m3colors.m3onSurface; font.family: Appearance.font.family.main
                                    onVisibleChanged: if (visible) { forceActiveFocus(); selectAll(); }
                                    onAccepted: modalConfirmBtn.clicked()
                                }
                            }
                            RowLayout {
                                visible: root.modalType === "compress"; Layout.fillWidth: true; spacing: 8
                                StyledText { text: "Format:"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.m3colors.m3onSurfaceVariant }
                                Repeater {
                                    model: ["zip", "tar.xz", "tar.gz", "7z"]
                                    delegate: RippleButton {
                                        required property string modelData
                                        implicitHeight: 30; implicitWidth: 66; buttonRadius: 15
                                        colBackground: root.compressFormat === modelData ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainer
                                        onClicked: root.compressFormat = modelData
                                        contentItem: StyledText {
                                            anchors.centerIn: parent; text: "." + modelData; font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: root.compressFormat === modelData ? Appearance.m3colors.m3onPrimary : Appearance.m3colors.m3onSurface
                                        }
                                    }
                                }
                            }
                            readonly property bool nameExists: {
                                const v = root.modalInputText.trim();
                                if (!v || root.modalType === "compress") return false;
                                if (root.modalType === "rename" && root.modalTargetItem && v === root.modalTargetItem.name) return false;
                                return root.items.some(it => it.name === v);
                            }
                            StyledText { visible: dlgInput.nameExists; text: "An item with this name already exists."; font.pixelSize: Appearance.font.pixelSize.smaller; color: "#ebcb8b" }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Item { Layout.fillWidth: true }
                                RippleButton { implicitHeight: 36; implicitWidth: 88; buttonRadius: 18; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: root.modalType = ""; contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" } }
                                RippleButton {
                                    id: modalConfirmBtn; enabled: !dlgInput.nameExists && root.modalInputText.trim().length > 0; opacity: enabled ? 1.0 : 0.45
                                    implicitHeight: 36; implicitWidth: 96; buttonRadius: 18; colBackground: Appearance.colors.colPrimary
                                    onClicked: {
                                        const val = root.modalInputText.trim();
                                        if (!val || dlgInput.nameExists) return;
                                        if (root.modalType === "newFolder") root.runAction(["mkdir", "-p", `${root.currentPath}/${val}`]);
                                        else if (root.modalType === "newFile") root.runAction(["touch", `${root.currentPath}/${val}`]);
                                        else if (root.modalType === "rename" && root.modalTargetItem) {
                                            const parentDir = root.modalTargetItem.path.substring(0, root.modalTargetItem.path.lastIndexOf("/"));
                                            const newPath = `${parentDir}/${val}`;
                                            let st = root.undoStack.slice(); st.push({ type: "rename", fromPath: root.modalTargetItem.path, toPath: newPath }); root.undoStack = st;
                                            root.runAction(["mv", root.modalTargetItem.path, newPath]);
                                        } else if (root.modalType === "compress") root.startCompress(val, root.compressFormat, root.selectedPaths);
                                        root.modalType = "";
                                    }
                                    contentItem: StyledText { anchors.centerIn: parent; text: root.modalType === "rename" ? "Rename" : "Create"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                                }
                            }
                        }

                        // 1b. File / Folder Conflict Dialog
                        ColumnLayout {
                            id: dlgConflict; visible: root.modalType === "conflict"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            readonly property var firstConflict: root.pendingConflicts.length > 0 ? root.pendingConflicts[0] : null
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                Rectangle { width: 42; height: 42; radius: 14; color: Qt.alpha("#ebcb8b", 0.18); MaterialSymbol { anchors.centerIn: parent; text: dlgConflict.firstConflict && dlgConflict.firstConflict.isDir ? "folder_copy" : "file_copy"; iconSize: 22; color: "#ebcb8b" } }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    StyledText {
                                        text: dlgConflict.firstConflict && dlgConflict.firstConflict.isDir
                                            ? (root.pendingConflicts.length > 1 ? `Merge ${root.pendingConflicts.length} folders?` : `Merge folder "${dlgConflict.firstConflict.name}"?`)
                                            : (root.pendingConflicts.length > 1 ? `Replace ${root.pendingConflicts.length} files?` : `Replace "${dlgConflict.firstConflict ? dlgConflict.firstConflict.name : ""}"?`)
                                        font.pixelSize: Appearance.font.pixelSize.normal; font.weight: Font.Bold; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                    }
                                    StyledText { text: `An item with the same name already exists in "${root.folderLabel(root.currentPath)}".`; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                }
                            }
                            Rectangle {
                                visible: dlgConflict.firstConflict !== null; Layout.fillWidth: true; implicitHeight: conflictMetaCol.implicitHeight + 18; radius: 14; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: conflictMetaCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 6
                                    RowLayout { Layout.fillWidth: true; StyledText { text: "Existing:"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant; Layout.preferredWidth: 70 } StyledText { text: dlgConflict.firstConflict ? `${dlgConflict.firstConflict.destSize}  •  ${dlgConflict.firstConflict.destMtime}` : ""; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight } }
                                    RowLayout { Layout.fillWidth: true; StyledText { text: "New:"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colPrimary; font.weight: Font.DemiBold; Layout.preferredWidth: 70 } StyledText { text: dlgConflict.firstConflict ? `${dlgConflict.firstConflict.srcSize}  •  ${dlgConflict.firstConflict.srcMtime}` : ""; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight } }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 8
                                RippleButton { Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 19; colBackground: "#bf616a"; onClicked: { root.executePaste("replace"); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: dlgConflict.firstConflict && dlgConflict.firstConflict.isDir ? "Merge" : "Replace"; color: "#eceff4"; font.weight: Font.Bold } }
                                RippleButton { Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 19; colBackground: Appearance.colors.colPrimary; onClicked: { root.executePaste("rename"); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Keep Both (Rename)"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold } }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    RippleButton { Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 17; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: { root.executePaste("skip"); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Skip" } }
                                    RippleButton { Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 17; colBackground: "transparent"; onClicked: { root.pendingPaste = null; root.pendingConflicts = []; root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Cancel"; color: Appearance.m3colors.m3onSurfaceVariant } }
                                }
                            }
                        }

                        // 2. Confirm Permanent Delete
                        ColumnLayout {
                            id: dlgDelete; visible: root.modalType === "confirmDelete"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 14
                            StyledText { text: "Delete Permanently?"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold }
                            StyledText { text: `Are you sure you want to permanently delete ${root.selectedPaths.length} ${root.selectedPaths.length === 1 ? "item" : "items"}? This cannot be undone.`; wrapMode: Text.WordWrap; Layout.fillWidth: true; color: Appearance.m3colors.m3onSurfaceVariant }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8; Item { Layout.fillWidth: true }
                                RippleButton { implicitHeight: 36; implicitWidth: 88; buttonRadius: 18; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: root.modalType = ""; contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" } }
                                RippleButton { implicitHeight: 36; implicitWidth: 96; buttonRadius: 18; colBackground: "#bf616a"; onClicked: { root.runAction(["rm", "-rf"].concat(root.selectedPaths)); root.clearSelection(); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Delete"; color: "#eceff4"; font.weight: Font.Bold } }
                            }
                        }

                        // 3. Executable Ask Dialog
                        ColumnLayout {
                            id: dlgExec; visible: root.modalType === "execAsk"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 14
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                Rectangle { width: 42; height: 42; radius: 14; color: Qt.alpha(Appearance.colors.colPrimary, 0.16); MaterialSymbol { anchors.centerIn: parent; text: "terminal"; iconSize: 22; color: Appearance.colors.colPrimary } }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    StyledText { text: root.modalTargetItem ? `Run "${root.modalTargetItem.name}"?` : "Run Executable"; font.pixelSize: Appearance.font.pixelSize.normal; font.weight: Font.Bold; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                    StyledText { text: "This file has executable permissions."; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant; Layout.fillWidth: true }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 8
                                RippleButton { Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 19; colBackground: Appearance.colors.colPrimary; onClicked: { root.runExecutable(root.modalTargetItem, false); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Run"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold } }
                                RippleButton { Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 19; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: { root.runExecutable(root.modalTargetItem, true); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Run in Terminal" } }
                                RippleButton { Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 19; colBackground: Appearance.m3colors.m3surfaceContainer; visible: root.modalTargetItem && root.isTextOrCode(root.modalTargetItem.name); onClicked: { Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", root.modalTargetItem.path]); root.modalType = ""; } contentItem: StyledText { anchors.centerIn: parent; text: "Open in Editor" } }
                                RippleButton { Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 17; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: StyledText { anchors.centerIn: parent; text: "Cancel"; color: Appearance.m3colors.m3onSurfaceVariant } }
                            }
                        }

                        // 4. Open With Dialog
                        ColumnLayout {
                            id: dlgOpenWith; visible: root.modalType === "openWith"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Open With"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton { implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 } }
                            }
                            StyledText { text: root.modalTargetItem ? `${root.modalTargetItem.name} (${root.openWithData.typeLabel || root.openWithData.mime || "File"})` : ""; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant; elide: Text.ElideMiddle; Layout.fillWidth: true }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 44; radius: 14; color: Appearance.m3colors.m3surfaceContainer
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                    MaterialSymbol { text: "star"; iconSize: 18; color: Appearance.m3colors.m3onSurface }
                                    StyledText { text: "Always use for this file type"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                    StyledSwitch { checked: root.openWithSetDefault; onClicked: root.openWithSetDefault = !root.openWithSetDefault }
                                }
                            }
                            StyledFlickable {
                                Layout.fillWidth: true; Layout.preferredHeight: 230; contentHeight: appsListCol.implicitHeight; clip: true
                                ColumnLayout {
                                    id: appsListCol; width: parent.width; spacing: 4
                                    StyledText { visible: root.openWithLoading; text: "Loading applications..."; color: Appearance.m3colors.m3onSurfaceVariant }
                                    Repeater {
                                        model: root.openWithShowAll
                                            ? (root.openWithData.recommended || []).concat(root.openWithData.others || [])
                                            : (root.openWithData.recommended && root.openWithData.recommended.length > 0 ? root.openWithData.recommended : (root.openWithData.others || []))
                                        delegate: RippleButton {
                                            required property var modelData
                                            Layout.fillWidth: true; implicitHeight: 38; buttonRadius: 12; colBackground: Appearance.m3colors.m3surfaceContainer
                                            onClicked: { Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "open-with", modelData.id, root.modalTargetItem.path, root.openWithSetDefault ? "1" : "0"]); root.modalType = ""; }
                                            contentItem: RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                                MaterialSymbol { text: "apps"; iconSize: 18; color: Appearance.colors.colPrimary }
                                                StyledText { text: modelData.name; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                                StyledText { visible: modelData.isDefault; text: "Default"; font.pixelSize: 10; color: Appearance.colors.colPrimary; font.weight: Font.Bold }
                                            }
                                        }
                                    }
                                }
                            }
                            RippleButton { Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 17; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: root.openWithShowAll = !root.openWithShowAll; contentItem: StyledText { anchors.centerIn: parent; text: root.openWithShowAll ? "Show Recommended Only" : "View All Applications"; font.pixelSize: Appearance.font.pixelSize.smaller } }
                        }

                        // 5. Properties Dialog
                        ColumnLayout {
                            id: dlgProps; visible: root.modalType === "properties"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Properties"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton { implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 } }
                            }
                            StyledText { visible: root.propsLoading; text: "Reading properties..."; color: Appearance.m3colors.m3onSurfaceVariant }
                            ColumnLayout {
                                visible: !root.propsLoading && root.propsData !== null; Layout.fillWidth: true; spacing: 10
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 64; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 12
                                        Rectangle {
                                            width: 44; height: 44; radius: 14; color: Appearance.m3colors.m3secondaryContainer
                                            MaterialSymbol { anchors.centerIn: parent; fill: 1; text: root.propsData && root.propsData.isDir ? "folder" : (root.propsData && root.propsData.isExec ? "terminal" : "draft"); iconSize: 22; color: Appearance.m3colors.m3onSecondaryContainer }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            StyledText { text: root.propsData ? root.propsData.name : ""; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.normal; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                            StyledText { text: root.propsData ? root.propsData.typeLabel : ""; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.m3colors.m3onSurfaceVariant; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: propsCardCol.implicitHeight + 20; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                    ColumnLayout {
                                        id: propsCardCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 } spacing: 8
                                        Repeater {
                                            model: root.propsData ? [
                                                { k: "Size", v: root.propsData.sizeHuman },
                                                { k: "Location", v: root.propsData.parent },
                                                { k: "MIME Type", v: root.propsData.mime },
                                                { k: "Modified", v: root.propsData.mtimeFull },
                                                { k: "Permissions", v: root.propsData.modeStr }
                                            ] : []
                                            delegate: RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true; spacing: 12
                                                StyledText { text: modelData.k; Layout.preferredWidth: 86; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.m3colors.m3onSurfaceVariant }
                                                StyledText { text: modelData.v; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small; elide: Text.ElideMiddle; horizontalAlignment: Text.AlignRight }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    visible: root.propsData && !root.propsData.isDir
                                    Layout.fillWidth: true; implicitHeight: 48; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 10
                                        MaterialSymbol { text: "terminal"; iconSize: 19; color: Appearance.m3colors.m3onSurface }
                                        StyledText { text: "Executable as Program"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                        StyledSwitch {
                                            checked: root.propsData ? root.propsData.isExec : false
                                            onClicked: { if (root.propsData) root.runAction(["chmod", root.propsData.isExec ? "-x" : "+x", root.propsData.path]); }
                                        }
                                    }
                                }
                            }
                        }

                        // 6. Preferences Dialog
                        ColumnLayout {
                            id: dlgPrefs; visible: root.modalType === "preferences"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Preferences"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton { implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 } }
                            }
                            StyledText { text: "General"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colPrimary }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: prefGenCol.implicitHeight + 16; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: prefGenCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 10
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "mouse"; iconSize: 18 } StyledText { text: "Single-click to open items"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.singleClickToOpen; onClicked: { root.singleClickToOpen = !root.singleClickToOpen; root.savePrefs(); } } }
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "folder"; iconSize: 18 } StyledText { text: "Sort folders before files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.foldersFirst; onClicked: { root.foldersFirst = !root.foldersFirst; root.savePrefs(); } } }
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "visibility"; iconSize: 18 } StyledText { text: "Show hidden files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.showHidden; onClicked: { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(false); } } }
                                }
                            }
                            StyledText { text: "Appearance & Performance"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colPrimary }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: prefViewCol.implicitHeight + 16; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: prefViewCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 10
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "image"; iconSize: 18 } StyledText { text: "Show image thumbnails"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.showThumbnails; onClicked: { root.showThumbnails = !root.showThumbnails; root.savePrefs(); } } }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        StyledText { text: "Grid icon size"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                        Repeater {
                                            model: ["small", "medium", "large"]
                                            delegate: RippleButton {
                                                required property string modelData
                                                implicitHeight: 28; implicitWidth: 66; buttonRadius: 14
                                                colBackground: root.gridSize === modelData ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
                                                onClicked: { root.gridSize = modelData; root.savePrefs(); }
                                                contentItem: StyledText { anchors.centerIn: parent; text: modelData.charAt(0).toUpperCase() + modelData.slice(1); font.pixelSize: Appearance.font.pixelSize.smaller; color: root.gridSize === modelData ? Appearance.m3colors.m3onPrimary : Appearance.m3colors.m3onSurface }
                                            }
                                        }
                                    }
                                }
                            }
                            StyledText { text: "Behavior"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colPrimary }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: prefBehCol.implicitHeight + 16; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: prefBehCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        StyledText { text: "Executable files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                        Repeater {
                                            model: [{ id: "ask", label: "Ask" }, { id: "run", label: "Run" }, { id: "view", label: "Display" }]
                                            delegate: RippleButton {
                                                required property var modelData
                                                implicitHeight: 28; implicitWidth: 62; buttonRadius: 14
                                                colBackground: root.execBehavior === modelData.id ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
                                                onClicked: { root.execBehavior = modelData.id; root.savePrefs(); }
                                                contentItem: StyledText { anchors.centerIn: parent; text: modelData.label; font.pixelSize: Appearance.font.pixelSize.smaller; color: root.execBehavior === modelData.id ? Appearance.m3colors.m3onPrimary : Appearance.m3colors.m3onSurface }
                                            }
                                        }
                                    }
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "delete"; iconSize: 18 } StyledText { text: "Trash archive after extraction"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.trashArchiveAfterExtract; onClicked: { root.trashArchiveAfterExtract = !root.trashArchiveAfterExtract; root.savePrefs(); } } }
                                    RowLayout { Layout.fillWidth: true; spacing: 10; MaterialSymbol { text: "warning"; iconSize: 18 } StyledText { text: "Confirm permanent delete"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small } StyledSwitch { checked: root.confirmPermanentDelete; onClicked: { root.confirmPermanentDelete = !root.confirmPermanentDelete; root.savePrefs(); } } }
                                }
                            }
                        }

                        // 7. Keyboard Shortcuts Dialog
                        ColumnLayout {
                            id: dlgShortcuts; visible: root.modalType === "shortcuts"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: "Keyboard Shortcuts"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold; Layout.fillWidth: true }
                                RippleButton { implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 } }
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: scListCol.implicitHeight + 16; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: scListCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 7
                                    Repeater {
                                        model: [
                                            { k: "Ctrl + A", d: "Select all items" }, { k: "Ctrl + C / X / V", d: "Copy / Cut / Paste" },
                                            { k: "Ctrl + Z", d: "Undo rename or trash" }, { k: "F2", d: "Rename selected item" },
                                            { k: "Del / Shift + Del", d: "Trash / Delete permanently" }, { k: "Ctrl + Shift + N", d: "New Folder" },
                                            { k: "Ctrl + Alt + N", d: "New File" }, { k: "Alt + Enter / Ctrl + I", d: "Properties" },
                                            { k: "Ctrl + L / Ctrl + F", d: "Edit location / Search" }, { k: "Ctrl + H", d: "Toggle hidden files" },
                                            { k: "Ctrl + 1 / Ctrl + 2", d: "Grid / List view" }, { k: "Ctrl + T / Ctrl + W", d: "New / Close tab" },
                                            { k: "Ctrl + ,", d: "Preferences" }
                                        ]
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            StyledText { text: modelData.d; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                            Rectangle { implicitWidth: scKeyTxt.implicitWidth + 14; implicitHeight: 22; radius: 8; color: Appearance.m3colors.m3surfaceContainerHighest; StyledText { id: scKeyTxt; anchors.centerIn: parent; text: modelData.k; font.pixelSize: 11; font.weight: Font.Bold; color: Appearance.colors.colPrimary } }
                                        }
                                    }
                                }
                            }
                        }

                        // 8. About Dialog
                        ColumnLayout {
                            id: dlgAbout; visible: root.modalType === "about"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout { Layout.fillWidth: true; Item { Layout.fillWidth: true } RippleButton { implicitWidth: 28; implicitHeight: 28; buttonRadius: 14; colBackground: "transparent"; onClicked: root.modalType = ""; contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 17 } } }
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter; width: 72; height: 72; radius: 22
                                color: Appearance.m3colors.m3primaryContainer
                                MaterialSymbol { anchors.centerIn: parent; text: "folder"; fill: 1; iconSize: 38; color: Appearance.m3colors.m3onPrimaryContainer }
                            }
                            ColumnLayout {
                                Layout.alignment: Qt.AlignHCenter; spacing: 3
                                StyledText { Layout.alignment: Qt.AlignHCenter; text: "Kanso Files"; font.pixelSize: Appearance.font.pixelSize.title; font.weight: Font.Bold }
                                StyledText { Layout.alignment: Qt.AlignHCenter; text: "Kanso Desktop"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.m3colors.m3onSurfaceVariant }
                            }
                            Rectangle { Layout.alignment: Qt.AlignHCenter; implicitWidth: verTxt.implicitWidth + 24; implicitHeight: 26; radius: 13; color: Appearance.m3colors.m3secondaryContainer; StyledText { id: verTxt; anchors.centerIn: parent; text: "3.0"; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.m3colors.m3onSecondaryContainer } }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: aboutCardCol.implicitHeight + 20; radius: 16; color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: aboutCardCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 } spacing: 8
                                    Repeater {
                                        model: [
                                            { k: "Engine", v: "Rust + Quickshell" },
                                            { k: "Motion", v: "GPU MultiEffect Blur" },
                                            { k: "Features", v: "Watch, Conflicts, Undo, Open With" },
                                            { k: "License", v: "GPL-3.0" }
                                        ]
                                        delegate: RowLayout { required property var modelData; Layout.fillWidth: true; StyledText { text: modelData.k; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.m3colors.m3onSurfaceVariant; Layout.fillWidth: true } StyledText { text: modelData.v; font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.Medium } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
