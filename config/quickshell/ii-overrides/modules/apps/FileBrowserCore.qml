import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    id: root

    // "browser" | "open_file" | "open_multiple" | "save_file" | "select_folder"
    property string mode: "browser"
    property string initialDir: homeDir
    property string pickerTitle: "Open Files"
    property string defaultFileName: "untitled"
    property var filters: [] // [{ label: "All Files", patterns: ["*"] }]

    signal confirmed(var uris)
    signal cancelled()
    signal titleChangedOut(string newTitle)

    readonly property bool isPortal: mode !== "browser"
    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"

    // Navigation & Tabs
    property var tabs: [{ path: initialDir || homeDir, history: [], forward: [], title: folderLabel(initialDir || homeDir) }]
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || tabs[0]
    readonly property string currentPath: currentTab ? currentTab.path : homeDir
    readonly property bool canGoBack: currentTab && currentTab.history && currentTab.history.length > 0
    readonly property bool canGoForward: currentTab && currentTab.forward && currentTab.forward.length > 0
    readonly property bool inTrash: currentPath === "trash://"
    readonly property bool isVirtualDir: currentPath === "trash://" || currentPath === "recent://" || currentPath === "starred://"

    // Preferences
    property string viewMode: isPortal ? "list" : "grid"
    property string sortBy: "name"
    property bool sortAsc: true
    property string folderPlacement: "folders_first" // "folders_first" | "files_first" | "mixed"
    property bool showHidden: false
    property bool singleClickToOpen: false
    property bool showThumbnails: true
    property string gridSize: "medium"
    property string execBehavior: "ask"
    property bool confirmPermanentDelete: true
    property bool trashArchiveAfterExtract: false

    // UI & Selection state
    property bool sidebarCollapsed: false
    property bool searchActive: false
    property string searchQuery: ""
    property bool editingPath: false
    property var items: []
    property var selectedPaths: []
    property int lastSelectedIdx: -1
    property bool justFinishedRubberBand: false
    property var clipboard: null
    property var undoStack: []
    property string statusMsg: ""
    property var bookmarks: []
    property var starredPaths: []
    property var mountedDrives: []
    readonly property bool isCurrentBookmarked: bookmarks.some(b => b.path === currentPath)
    property string lastDirStamp: ""

    // Portal state
    property string saveFileName: defaultFileName || "untitled"
    readonly property var effectiveFilters: {
        const base = (filters && filters.length > 0) ? filters.slice() : [];
        const hasAll = base.some(f => {
            const pats = Array.isArray(f?.patterns) ? f.patterns : [];
            const mimes = Array.isArray(f?.mimes) ? f.mimes : [];
            return pats.includes("*") || pats.includes("*.*") || mimes.includes("*/*");
        });
        if (!hasAll) base.push({ label: "All Files", patterns: ["*"], mimes: [] });
        return base;
    }
    property int activeFilterIdx: {
        const raw = parseInt(Quickshell.env("KANSO_PICKER_ACTIVE_FILTER") || "0");
        if (isNaN(raw) || raw < 0 || raw >= effectiveFilters.length) return 0;
        return raw;
    }

    // Clean 80ms cross-fade on directory change (zero scale/zoom/blur on files)
    property real dirOpacity: 1.0

    // Background Operations
    property bool opRunning: false
    property string opTitle: ""
    property real opProgress: 0.0

    // Toast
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
    property string modalType: ""
    property var modalTargetItem: null
    property string modalInputText: ""
    property string compressFormat: "zip"
    property var openWithData: ({ mime: "", typeLabel: "", recommended: [], others: [] })
    property bool openWithLoading: false
    property bool openWithSetDefault: false
    property bool openWithShowAll: false
    property string openWithQuery: ""
    property var propsData: null
    property bool propsLoading: false
    property var pendingConflicts: []
    property var pendingPaste: null

    function globToRegex(glob) {
        let re = "^";
        let i = 0;
        while (i < glob.length) {
            const c = glob[i];
            if (c === "*") {
                re += ".*";
            } else if (c === "?") {
                re += ".";
            } else if (c === "[") {
                const close = glob.indexOf("]", i + 1);
                if (close > i + 1) {
                    re += glob.slice(i, close + 1);
                    i = close;
                } else {
                    re += "\\[";
                }
            } else if (".+^$(){}|\\/".indexOf(c) >= 0) {
                re += "\\" + c;
            } else {
                re += c;
            }
            i += 1;
        }
        re += "$";
        try { return new RegExp(re, "i"); } catch (e) { return null; }
    }

    function matchesPattern(item, filterObj) {
        if (!filterObj) return true;
        const pats = Array.isArray(filterObj.patterns) ? filterObj.patterns : [];
        const mimes = Array.isArray(filterObj.mimes) ? filterObj.mimes : [];
        if (pats.length === 0 && mimes.length === 0) return true;

        const name = item?.name || "";
        const itemMime = (item?.mime || "").toLowerCase();

        for (const pat of pats) {
            const p = String(pat).trim();
            if (!p || p === "*" || p === "*.*") return true;
            const rx = globToRegex(p);
            if (rx && rx.test(name)) return true;
        }

        for (const m of mimes) {
            const ml = String(m).trim().toLowerCase();
            if (!ml || ml === "*/*") return true;
            if (itemMime === ml) return true;
            if (ml.endsWith("/*") && itemMime.startsWith(ml.slice(0, -1))) return true;
        }
        return false;
    }

    function typeGroupRank(item) {
        if (!item) return 8;
        if (item.isDir) return 0;
        const ext = fileExt(item.name);
        if (["pdf", "doc", "docx", "odt", "rtf", "txt", "md", "csv", "xls", "xlsx", "ods", "ppt", "pptx"].includes(ext)) return 1;
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp", "avif", "ico", "kra", "tiff", "tif"].includes(ext)) return 2;
        if (["mp4", "mkv", "webm", "mov", "avi", "flv", "m4v"].includes(ext)) return 3;
        if (["mp3", "wav", "flac", "ogg", "opus", "m4a", "aac"].includes(ext)) return 4;
        if (isArchiveFile(item.name) || ext === "iso") return 5;
        if (["rs", "py", "js", "ts", "tsx", "jsx", "qml", "json", "html", "css", "sh", "bash", "toml", "yaml", "yml", "xml", "c", "cpp", "h", "lua", "sql", "cfg", "conf", "ini"].includes(ext)) return 6;
        if (["desktop", "appimage"].includes(ext) || item.isExec) return 7;
        return 8;
    }

    readonly property var filteredItems: {
        const q = searchQuery.trim().toLowerCase();
        const curFilter = effectiveFilters[activeFilterIdx];
        let arr = items.filter(it => {
            if (mode === "select_folder" && !it.isDir) return false;
            if (isPortal && !it.isDir && !matchesPattern(it, curFilter)) return false;
            return !q || (it.name || "").toLowerCase().includes(q);
        });
        if (currentPath === "recent://" && !q) return arr;
        const dir = sortAsc ? 1 : -1;
        const coll = (s1, s2) => String(s1 || "").localeCompare(String(s2 || ""), undefined, { numeric: true, sensitivity: "base" });
        arr.sort((a, b) => {
            // Folder vs File placement mode
            if (folderPlacement === "folders_first" && a.isDir !== b.isDir) return a.isDir ? -1 : 1;
            if (folderPlacement === "files_first" && a.isDir !== b.isDir) return a.isDir ? 1 : -1;
            // Always push hidden items (.dotfiles / .dotfolders) below visible items
            const aHid = (a.name || "").startsWith(".");
            const bHid = (b.name || "").startsWith(".");
            if (aHid !== bHid) return aHid ? 1 : -1;
            if (sortBy === "size") return ((a.size || 0) - (b.size || 0)) * dir;
            if (sortBy === "mtime") return ((a.mtime || 0) - (b.mtime || 0)) * dir;
            if (sortBy === "type") {
                const r = typeGroupRank(a) - typeGroupRank(b);
                if (r !== 0) return r * dir;
                const tl = coll(a.typeLabel, b.typeLabel);
                if (tl !== 0) return tl * dir;
                return coll(a.name, b.name);
            }
            return coll(a.name, b.name) * dir;
        });
        return arr;
    }

    readonly property var selectedItems: filteredItems.filter(it => selectedPaths.indexOf(it.path) >= 0)
    readonly property var primarySelected: selectedItems.length > 0 ? selectedItems[0] : null

    // Unified sidebar model for KansoSidebar (single sliding pill + motion blur across all rows!)
    readonly property var sidebarItems: {
        let arr = [
            { name: "Recent", icon: "schedule", path: "recent://", dropTarget: false },
            { name: "Starred", icon: "star", path: "starred://", dropTarget: false },
            { name: "Home", icon: "home", path: homeDir, dropTarget: !isPortal },
            { name: "Desktop", icon: "desktop_windows", path: homeDir + "/Desktop", dropTarget: !isPortal },
            { name: "Documents", icon: "description", path: homeDir + "/Documents", dropTarget: !isPortal },
            { name: "Downloads", icon: "download", path: homeDir + "/Downloads", dropTarget: !isPortal },
            { name: "Music", icon: "music_note", path: homeDir + "/Music", dropTarget: !isPortal },
            { name: "Pictures", icon: "image", path: homeDir + "/Pictures", dropTarget: !isPortal },
            { name: "Videos", icon: "movie", path: homeDir + "/Videos", dropTarget: !isPortal }
        ];
        if (!isPortal) {
            arr.push({ name: "Trash", icon: "delete", path: "trash://", dropTarget: false });
        }
        if (bookmarks.length > 0) {
            arr.push({ divider: true });
            for (const bm of bookmarks) {
                arr.push({ name: bm.name, icon: "bookmark", path: bm.path, removable: true, dropTarget: !isPortal });
            }
        }
        arr.push({ divider: true });
        for (const drv of mountedDrives) {
            arr.push({ name: drv.name, icon: drv.icon || "usb", path: drv.path, ejectable: !isPortal, dropTarget: !isPortal });
        }
        arr.push({ name: "File System", icon: "hard_drive", path: "/", dropTarget: !isPortal });
        return arr;
    }

    readonly property int sidebarCurrentIndex: {
        for (let i = 0; i < sidebarItems.length; i++) {
            if (!sidebarItems[i].divider && sidebarItems[i].path === currentPath) return i;
        }
        return -1;
    }

    onCurrentPathChanged: titleChangedOut(folderLabel(currentPath))

    NumberAnimation {
        id: dirTransitionAnim
        target: root
        property: "dirOpacity"
        from: 0.78
        to: 1.0
        duration: KansoMotion.durationCrossFade
        easing.type: Easing.OutQuad
    }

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

    Timer {
        id: watchTimer
        interval: 950; repeat: true
        running: !root.isVirtualDir && root.modalType === "" && root.visible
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
                    if (!root.isPortal && p.viewMode) root.viewMode = p.viewMode;
                    if (p.sortBy) root.sortBy = p.sortBy;
                    if (p.sortAsc !== undefined) root.sortAsc = p.sortAsc;
                    if (p.folderPlacement) root.folderPlacement = p.folderPlacement;
                    else if (p.foldersFirst !== undefined) root.folderPlacement = p.foldersFirst ? "folders_first" : "files_first";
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
        if (isPortal) return;
        savePrefsProc.payload = JSON.stringify({
            viewMode: root.viewMode, sortBy: root.sortBy, sortAsc: root.sortAsc,
            folderPlacement: root.folderPlacement, showHidden: root.showHidden,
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
        onExited: {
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
        onExited: (code) => {
            root.opProgress = 1.0; root.opRunning = false;
            if (code === 0) {
                if (root.trashArchiveAfterExtract && targetPath.length > 0) root.runAction(["gio", "trash", targetPath]);
                else root.loadDir(false);
                root.showToast("Extracted " + archiveName);
            } else {
                root.showToast("Failed to extract " + archiveName);
            }
        }
    }

    function startExtract(item, m) {
        if (!item) return;
        root.opTitle = "Extracting " + item.name;
        root.opProgress = 0.08; root.opRunning = true;
        extractProc.mode = m; extractProc.targetPath = item.path; extractProc.archiveName = item.name;
        extractProc.running = false; extractProc.running = true;
    }

    Process {
        id: compressProc
        property var cmd: ["true"]
        property string outName: ""
        command: cmd
        onExited: (code) => {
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
        root.openWithSetDefault = false; root.openWithShowAll = false; root.openWithQuery = ""; root.openWithLoading = true;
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
    function displayLabel(item) {
        if (!item) return "Untitled";
        return item.displayName || item.name || item.fileName || "Untitled";
    }

    function folderLabel(p) {
        if (!p) return "Home";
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
        if (item.isDir) return { icon: "folder", color: Theme.primary, filled: true };
        const ext = fileExt(item.name);
        if (item.isExec && !isImageFile(item.name) && !isArchiveFile(item.name)) {
            if (ext === "sh" || ext === "bash" || ext === "zsh" || ext === "py")
                return { icon: "terminal", color: Theme.success, filled: false };
            return { icon: "settings_applications", color: Theme.primary, filled: true };
        }
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp", "kra"].includes(ext)) return { icon: "image", color: Theme.success, filled: true };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: Theme.onSurface, filled: true };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: Theme.secondary, filled: true };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: Theme.error, filled: true };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: Theme.success, filled: true };
        if (isArchiveFile(item.name)) return { icon: "folder_zip", color: "#ebcb8b", filled: true };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: Theme.tertiary, filled: true };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770", filled: true };
        if (isTextOrCode(item.name)) return { icon: "code", color: Theme.primary, filled: false };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: Theme.primary, filled: false };
        return { icon: "draft", color: Theme.onSurfaceVariant, filled: true };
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
        if (isPortal) {
            if (item.isDir) { root.openPath(item.path, true); return; }
            if (mode !== "select_folder") {
                if (mode === "save_file") saveFileName = item.name;
                selectedPaths = [item.path];
                confirmPortal();
            }
            return;
        }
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
        else {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "add-recent", item.path]);
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "open-default", item.path]);
        }
    }

    // ---------- Portal Confirm ----------
    readonly property bool portalCanConfirm: {
        if (!isPortal) return false;
        if (mode === "save_file") return !isVirtualDir && saveFileName.trim().length > 0;
        if (mode === "select_folder") return !isVirtualDir;
        return selectedItems.some(it => !it.isDir);
    }

    function confirmPortal() {
        if (!portalCanConfirm) return;
        if (mode === "save_file") {
            const base = currentPath === "/" ? "" : currentPath;
            confirmed(["file://" + base + "/" + saveFileName.trim()]);
            return;
        }
        if (mode === "select_folder") {
            const dirs = selectedItems.filter(it => it.isDir).map(it => "file://" + it.path);
            confirmed(dirs.length > 0 ? [dirs[0]] : ["file://" + currentPath]);
            return;
        }
        const files = selectedItems.filter(it => !it.isDir).map(it => "file://" + it.path);
        if (files.length > 0) confirmed(mode === "open_multiple" ? files : [files[0]]);
    }

    // ---------- Selection, Clipboard, Conflicts & Undo ----------
    function isSelected(p) { return selectedPaths.indexOf(p) >= 0; }
    function selectAll() {
        if (mode === "open_file" || mode === "save_file") return;
        selectedPaths = filteredItems.map(it => it.path);
    }
    function clearSelection() { selectedPaths = []; lastSelectedIdx = -1; }

    function handleItemClick(item, idx, modifiers) {
        if (mode === "save_file" && !item.isDir) {
            saveFileName = item.name;
            selectedPaths = [item.path];
            lastSelectedIdx = idx;
            return;
        }
        if (mode === "open_file" || mode === "select_folder") {
            selectedPaths = [item.path];
            lastSelectedIdx = idx;
            return;
        }
        const allowMulti = !isPortal || mode === "open_multiple";
        if (allowMulti && (modifiers & Qt.ControlModifier)) {
            let arr = selectedPaths.slice();
            const pos = arr.indexOf(item.path);
            if (pos >= 0) arr.splice(pos, 1); else arr.push(item.path);
            selectedPaths = arr; lastSelectedIdx = idx;
        } else if (allowMulti && (modifiers & Qt.ShiftModifier) && lastSelectedIdx >= 0) {
            const lo = Math.min(lastSelectedIdx, idx);
            const hi = Math.max(lastSelectedIdx, idx);
            let arr = [];
            for (let i = lo; i <= hi; i++) {
                const it = filteredItems[i];
                if (it) arr.push(it.path);
            }
            selectedPaths = arr;
        } else {
            selectedPaths = [item.path]; lastSelectedIdx = idx;
            if (!isPortal && root.singleClickToOpen) openFileNative(item);
        }
    }

    function copySelected(cut) {
        if (isPortal || selectedPaths.length === 0) return;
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
        if (isPortal || !clipboard || !clipboard.paths || clipboard.paths.length === 0 || isVirtualDir) return;
        pendingPaste = { destDir: currentPath, cut: clipboard.cut, paths: clipboard.paths.slice() };
        checkConflictsProc.cmd = ["/home/lex/.local/bin/kanso-files-helper", "check-conflicts", currentPath].concat(clipboard.paths);
        checkConflictsProc.running = false; checkConflictsProc.running = true;
    }

    function trashSelected() {
        if (isPortal || selectedPaths.length === 0) return;
        if (inTrash) { deleteSelectedPermanently(); return; }
        const names = selectedItems.map(it => it.name);
        let st = undoStack.slice(); st.push({ type: "trash", names: names }); undoStack = st;
        runAction(["gio", "trash"].concat(selectedPaths));
        showToast(selectedPaths.length === 1 ? `Moved "${names[0]}" to Trash` : `Moved ${selectedPaths.length} items to Trash`, true);
        clearSelection();
    }

    function deleteSelectedPermanently() {
        if (isPortal || selectedPaths.length === 0) return;
        if (confirmPermanentDelete) modalType = "confirmDelete";
        else { runAction(["rm", "-rf"].concat(selectedPaths)); clearSelection(); }
    }

    function performUndo() {
        if (isPortal || undoStack.length === 0) return;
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

    function openRenameDialog() { if (isPortal || !primarySelected || isVirtualDir) return; modalTargetItem = primarySelected; modalInputText = primarySelected.name; modalType = "rename"; }
    function openNewFolderDialog() { if (isVirtualDir) return; modalInputText = "New Folder"; modalType = "newFolder"; }
    function openNewFileDialog() { if (isPortal || isVirtualDir) return; modalInputText = "untitled.txt"; modalType = "newFile"; }
    function openCompressDialog() {
        if (isPortal || selectedItems.length === 0 || isVirtualDir) return;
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
        if (isPortal) return;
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

    function startMultiDrag(item, dragProxyObj) {
        if (!root.isSelected(item.path)) {
            root.selectedPaths = [item.path];
        }
        const paths = root.selectedPaths.length > 0 ? root.selectedPaths : [item.path];
        dragProxyObj.Drag.mimeData = { "text/uri-list": paths.map(p => "file://" + encodeURI(p)).join("\r\n") };
        dragBadgeCount.text = paths.length > 1 ? String(paths.length) : "";
        dragBadgePill.visible = paths.length > 1;
        dragBadgeLabel.text = item.name || "Item";
        dragBadgePreview.grabToImage((res) => {
            if (res && res.url) {
                dragProxyObj.Drag.imageSource = res.url;
                dragProxyObj.Drag.hotSpot = Qt.point(28, 22);
            }
            dragProxyObj.Drag.active = true;
            dragProxyObj.Drag.startDrag(Qt.CopyAction | Qt.MoveAction);
        });
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        loadBookmarksProc.running = true;
        loadStarredProc.running = true;
        mountsProc.running = true;
        loadPrefsProc.running = true;
    }

    // Off-screen Drag Preview Badge for multi-file drag
    Rectangle {
        id: dragBadgePreview
        x: -1000; y: -1000
        width: 156; height: 48
        radius: 14
        color: Theme.secondaryContainer
        border.width: 1.5; border.color: Theme.primary

        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
            MaterialSymbol { text: "file_copy"; iconSize: 20; color: Theme.primary }
            Text {
                id: dragBadgeLabel
                Layout.fillWidth: true
                font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                color: Theme.onSecondaryContainer; elide: Text.ElideMiddle
            }
            Rectangle {
                id: dragBadgePill
                visible: false
                implicitWidth: Math.max(22, dragBadgeCount.implicitWidth + 10)
                height: 22; radius: 11
                color: Theme.primary
                Text {
                    id: dragBadgeCount
                    anchors.centerIn: parent
                    font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold
                    color: Theme.onPrimary
                }
            }
        }
    }

    // =========================================================================
    // MAIN BODY (Zero internal titlebar, Material 3 Tonal Elevation)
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
            if (!root.isPortal && ctrl && alt && event.key === Qt.Key_N) { root.openNewFileDialog(); event.accepted = true; return; }

            if (ctrl && !alt) {
                if (event.key === Qt.Key_A) { root.selectAll(); event.accepted = true; }
                else if (event.key === Qt.Key_C) { root.copySelected(false); event.accepted = true; }
                else if (event.key === Qt.Key_X) { root.copySelected(true); event.accepted = true; }
                else if (event.key === Qt.Key_V) { root.pasteClipboard(); event.accepted = true; }
                else if (event.key === Qt.Key_Z) { root.performUndo(); event.accepted = true; }
                else if (event.key === Qt.Key_T) { root.newTab(); event.accepted = true; }
                else if (event.key === Qt.Key_W) { root.closeTab(root.activeTab); event.accepted = true; }
                else if (event.key === Qt.Key_Tab && root.tabs.length > 1) {
                    root.activeTab = (root.activeTab + 1) % root.tabs.length; root.clearSelection(); root.loadDir(true); event.accepted = true;
                }
                else if (event.key === Qt.Key_H) { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(false); event.accepted = true; }
                else if (event.key === Qt.Key_L && !root.isVirtualDir) { root.editingPath = true; pathInput.forceActiveFocus(); pathInput.selectAll(); event.accepted = true; }
                else if (event.key === Qt.Key_F) { root.searchActive = true; searchField.forceActiveFocus(); event.accepted = true; }
                else if (event.key === Qt.Key_R) { root.loadDir(true); event.accepted = true; }
                else if (event.key === Qt.Key_I) { root.openProperties(root.primarySelected); event.accepted = true; }
                else if (event.key === Qt.Key_1) { root.viewMode = "grid"; root.savePrefs(); event.accepted = true; }
                else if (event.key === Qt.Key_2) { root.viewMode = "list"; root.savePrefs(); event.accepted = true; }
                else if (!root.isPortal && event.key === Qt.Key_Comma) { root.modalType = "preferences"; event.accepted = true; }
            } else if (alt && !ctrl) {
                if (event.key === Qt.Key_Left) { root.goBack(); event.accepted = true; }
                else if (event.key === Qt.Key_Right) { root.goForward(); event.accepted = true; }
                else if (event.key === Qt.Key_Up) { root.goUp(); event.accepted = true; }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.openProperties(root.primarySelected); event.accepted = true; }
            } else if (!ctrl && !alt) {
                if (!root.isPortal && event.key === Qt.Key_Delete) { if (shift) root.deleteSelectedPermanently(); else root.trashSelected(); event.accepted = true; }
                else if (!root.isPortal && event.key === Qt.Key_F2) { root.openRenameDialog(); event.accepted = true; }
                else if (event.key === Qt.Key_F5) { root.loadDir(true); event.accepted = true; }
                else if (event.key === Qt.Key_Backspace) { root.goUp(); event.accepted = true; }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (root.isPortal && root.portalCanConfirm && (!root.primarySelected || !root.primarySelected.isDir)) root.confirmPortal();
                    else if (root.primarySelected) root.openFileNative(root.primarySelected);
                    event.accepted = true;
                }
                else if (event.key === Qt.Key_Escape) {
                    root.closeAllPopups();
                    if (root.editingPath) root.editingPath = false;
                    else if (root.searchActive) { root.searchActive = false; root.searchQuery = ""; searchField.text = ""; }
                    else if (root.selectedPaths.length > 0) root.clearSelection();
                    else if (root.isPortal) root.cancelled();
                    event.accepted = true;
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.surface
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8

            // LEFT SIDEBAR (Unified KansoSidebar with sliding pill + directional motion blur)
            KansoSidebar {
                Layout.fillHeight: true
                collapsed: root.sidebarCollapsed
                items: root.sidebarItems
                currentIndex: root.sidebarCurrentIndex
                enableDrop: !root.isPortal
                onToggleCollapsed: root.sidebarCollapsed = !root.sidebarCollapsed
                onItemSelected: (idx) => {
                    const it = root.sidebarItems[idx];
                    if (it && it.path) root.openPath(it.path, true);
                }
                onItemRemoved: (idx) => {
                    const it = root.sidebarItems[idx];
                    if (!it) return;
                    if (it.removable) root.toggleBookmark(it.path);
                    else if (it.ejectable) { ejectProc.mountPath = it.path; ejectProc.running = false; ejectProc.running = true; }
                }
                onItemDropped: (idx, urls, modifiers) => {
                    const it = root.sidebarItems[idx];
                    if (!it || !it.path || it.path.includes("://")) return;
                    const cmd = (modifiers & Qt.ControlModifier) ? "copy-files" : "move-files";
                    root.runAction(["/home/lex/.local/bin/kanso-files-helper", cmd, it.path].concat(urls));
                }
                footerContent: Rectangle {
                    visible: root.opRunning
                    Layout.fillWidth: true
                    implicitHeight: sideOpsCol.implicitHeight + 16
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    ColumnLayout {
                        id: sideOpsCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            MaterialSymbol { text: "downloading"; iconSize: 15; color: Theme.primary }
                            Text {
                                text: root.opTitle; Layout.fillWidth: true; elide: Text.ElideMiddle
                                font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.onSurface
                            }
                            Text {
                                text: Math.round(root.opProgress * 100) + "%"
                                font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.primary
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 5; radius: 3; color: Theme.surface
                            Rectangle {
                                width: parent.width * root.opProgress; height: parent.height; radius: 3; color: Theme.primary
                                Behavior on width { NumberAnimation { duration: 150 } }
                            }
                        }
                    }
                }
            }

            // RIGHT RAISED MATERIAL 3 PANEL (surfaceContainerLow, radius: 28, zero borders)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusLarge
                color: Theme.surfaceContainerLow
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    // Clean KansoHeaderBar (52px, transparent, no manual "Enter path..." bar)
                    KansoHeaderBar {
                        showSidebarToggle: root.sidebarCollapsed
                        onSidebarToggleClicked: root.sidebarCollapsed = false

                        leftContent: RowLayout {
                            spacing: 6

                            // Back / Forward pill
                            Rectangle {
                                implicitHeight: 36; implicitWidth: 74; radius: 18
                                color: Theme.surfaceContainerHigh
                                RowLayout {
                                    anchors.fill: parent; spacing: 0
                                    KansoIconButton {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        materialIcon: "chevron_left"
                                        enabled: root.canGoBack
                                        tooltip: "Back (Alt+Left)"
                                        onClicked: root.goBack()
                                    }
                                    KansoIconButton {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        materialIcon: "chevron_right"
                                        enabled: root.canGoForward
                                        tooltip: "Forward (Alt+Right)"
                                        onClicked: root.goForward()
                                    }
                                }
                            }
                        }

                        centerContent: Rectangle {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 260
                            Layout.preferredWidth: 480
                            implicitHeight: 38
                            radius: 19
                            color: Theme.surfaceContainerHigh

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 4

                                // Search Mode
                                RowLayout {
                                    visible: root.searchActive; Layout.fillWidth: true; spacing: 6
                                    MaterialSymbol { text: "search"; iconSize: 18; color: Theme.primary; Layout.leftMargin: 6 }
                                    TextInput {
                                        id: searchField; Layout.fillWidth: true
                                        color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                        clip: true
                                        onTextChanged: root.searchQuery = text
                                        Keys.onEscapePressed: { text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                        Text {
                                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                            text: "Search in " + root.folderLabel(root.currentPath) + "..."
                                            color: Theme.onSurfaceVariant; font: parent.font; visible: !parent.text
                                        }
                                    }
                                    KansoIconButton {
                                        implicitWidth: 26; implicitHeight: 26; materialIcon: "close"
                                        onClicked: { searchField.text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                    }
                                }

                                // Breadcrumb Chips (no permanent manual path input)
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
                                            return arr.length > 5 ? [arr[0], { label: "…", path: "" }].concat(arr.slice(-3)) : arr;
                                        }
                                        delegate: Rectangle {
                                            required property var modelData
                                            implicitHeight: 26
                                            implicitWidth: chipLbl.implicitWidth + 18
                                            radius: 13
                                            color: chipMouse.containsMouse && modelData.path ? Theme.secondaryContainer : Theme.surfaceContainerHighest
                                            Text {
                                                id: chipLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Medium
                                                color: chipMouse.containsMouse && modelData.path ? Theme.onSecondaryContainer : Theme.onSurface
                                            }
                                            MouseArea {
                                                id: chipMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: modelData.path ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: { if (modelData.path) root.openPath(modelData.path, true); }
                                            }
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // Ctrl+L Location Input (hidden unless explicitly toggled with Ctrl+L)
                                TextInput {
                                    id: pathInput
                                    visible: !root.searchActive && root.editingPath
                                    Layout.fillWidth: true; Layout.leftMargin: 8; text: root.currentPath
                                    color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                    clip: true
                                    onAccepted: { root.editingPath = false; root.openPath(text.trim(), true); bodyRoot.forceActiveFocus(); }
                                    Keys.onEscapePressed: { root.editingPath = false; bodyRoot.forceActiveFocus(); }
                                }

                                KansoIconButton {
                                    visible: !root.isVirtualDir && !root.searchActive
                                    implicitWidth: 28; implicitHeight: 28
                                    materialIcon: root.isCurrentBookmarked ? "bookmark" : "bookmark_add"
                                    iconColor: root.isCurrentBookmarked ? Theme.primary : Theme.onSurfaceVariant
                                    tooltip: root.isCurrentBookmarked ? "Remove Bookmark" : "Bookmark Folder"
                                    onClicked: root.toggleBookmark()
                                }
                            }
                        }

                        rightContent: RowLayout {
                            spacing: 6

                            KansoIconButton {
                                visible: root.isPortal && !root.isVirtualDir
                                tonal: true
                                materialIcon: "create_new_folder"
                                tooltip: "New Folder"
                                onClicked: root.openNewFolderDialog()
                            }

                            KansoIconButton {
                                tonal: true
                                active: root.searchActive
                                materialIcon: "search"
                                tooltip: "Search (Ctrl+F)"
                                onClicked: {
                                    root.searchActive = !root.searchActive;
                                    if (root.searchActive) searchField.forceActiveFocus();
                                    else { searchField.text = ""; bodyRoot.forceActiveFocus(); }
                                }
                            }

                            Rectangle {
                                implicitHeight: 38; implicitWidth: 68; radius: 19
                                color: Theme.surfaceContainerHigh
                                RowLayout {
                                    anchors.fill: parent; spacing: 0
                                    KansoIconButton {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        materialIcon: root.viewMode === "grid" ? "view_list" : "grid_view"
                                        tooltip: root.viewMode === "grid" ? "List View (Ctrl+2)" : "Grid View (Ctrl+1)"
                                        onClicked: { root.viewMode = (root.viewMode === "grid") ? "list" : "grid"; root.savePrefs(); }
                                    }
                                    KansoIconButton {
                                        implicitWidth: 28; Layout.fillHeight: true
                                        active: root.showViewMenu
                                        materialIcon: "arrow_drop_down"
                                        tooltip: "Sort & Options"
                                        onClicked: { const n = !root.showViewMenu; root.closeAllPopups(); root.showViewMenu = n; }
                                    }
                                }
                            }

                            KansoIconButton {
                                visible: !root.isPortal
                                tonal: true
                                active: root.showHamburgerMenu
                                materialIcon: "menu"
                                tooltip: "Menu"
                                onClicked: { const n = !root.showHamburgerMenu; root.closeAllPopups(); root.showHamburgerMenu = n; }
                            }
                        }
                    }

                    // Tab Bar (only when multiple tabs are open in browser mode)
                    Flickable {
                        visible: !root.isPortal && root.tabs.length > 1
                        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14
                        implicitHeight: 36; contentWidth: tabRow.implicitWidth; contentHeight: 36; clip: true
                        RowLayout {
                            id: tabRow; spacing: 6
                            Repeater {
                                model: root.tabs
                                Rectangle {
                                    required property int index
                                    required property var modelData
                                    implicitHeight: 32; implicitWidth: tabInner.implicitWidth + 18; radius: 16
                                    color: index === root.activeTab ? Theme.secondaryContainer : Theme.surfaceContainerHigh
                                    RowLayout {
                                        id: tabInner; anchors.centerIn: parent; spacing: 6
                                        MouseArea {
                                            Layout.preferredWidth: tabTitleLbl.implicitWidth + 8; Layout.preferredHeight: 28
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.activeTab = index; root.clearSelection(); root.loadDir(true); }
                                            Text {
                                                id: tabTitleLbl; anchors.centerIn: parent; text: modelData.title
                                                font.family: Theme.fontFamily; font.pixelSize: 12
                                                color: index === root.activeTab ? Theme.onSecondaryContainer : Theme.onSurface
                                                font.weight: index === root.activeTab ? Font.Bold : Font.Medium
                                            }
                                        }
                                        KansoIconButton {
                                            implicitWidth: 18; implicitHeight: 18; materialIcon: "close"
                                            onClicked: root.closeTab(index)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Trash Banner (browser mode)
                    Rectangle {
                        visible: !root.isPortal && root.inTrash
                        Layout.fillWidth: true; Layout.margins: 12; Layout.bottomMargin: 0
                        implicitHeight: 48; radius: 16
                        color: Theme.surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 10; spacing: 10
                            MaterialSymbol { text: "delete_outline"; iconSize: 20; color: Theme.primary }
                            Text {
                                text: "Trash"; Layout.fillWidth: true
                                font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.bodyMedium; color: Theme.onSurface
                            }
                            KansoPillButton {
                                visible: root.selectedItems.length > 0
                                text: "Restore"; variant: KansoPillButton.Variant.Filled
                                onClicked: { for (const it of root.selectedItems) root.runAction(["/home/lex/.local/bin/kanso-files-helper", "restore-trash", it.path]); root.clearSelection(); }
                            }
                            KansoPillButton {
                                text: "Empty Trash"; variant: KansoPillButton.Variant.Danger
                                onClicked: { root.runAction(["gio", "trash", "--empty"]); root.showToast("Trash emptied"); }
                            }
                        }
                    }

                    // File View Container (crisp, zero ghost/blur/scale on directory change)
                    Item {
                        id: fileViewContainer
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.margins: 12
                        Layout.bottomMargin: root.isPortal ? 6 : 30
                        opacity: root.dirOpacity

                        Connections {
                            target: root
                            function onCurrentPathChanged() {
                                gridView.contentY = 0;
                                listView.contentY = 0;
                            }
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: (wheel) => {
                                const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.pixelDelta.y;
                                const step = dy * 0.65;
                                if (root.viewMode === "grid") {
                                    const maxY = Math.max(0, gridView.contentHeight - gridView.height);
                                    gridView.contentY = Math.max(0, Math.min(maxY, gridView.contentY - step));
                                } else {
                                    const maxY = Math.max(0, listView.contentHeight - listView.height);
                                    listView.contentY = Math.max(0, Math.min(maxY, listView.contentY - step));
                                }
                            }
                        }

                        DropArea {
                            id: canvasDrop
                            anchors.fill: parent
                            enabled: !root.isPortal && !root.isVirtualDir
                            keys: ["text/uri-list"]
                            onDropped: (drop) => {
                                if (drop.hasUrls && !root.isVirtualDir) {
                                    const uris = drop.urls.map(u => u.toString());
                                    const cmd = (drop.modifiers & Qt.ControlModifier) ? "copy-files" : "move-files";
                                    root.runAction(["/home/lex/.local/bin/kanso-files-helper", cmd, root.currentPath].concat(uris));
                                    drop.acceptProposedAction();
                                }
                            }
                        }

                        // CRITICAL FIX #1: Rubber-Band Multi-Selection with Persistence
                        MouseArea {
                            id: rubberBandMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            property real startX: 0
                            property real startY: 0
                            property bool draggingBand: false
                            property var baseSelection: []

                            onPressed: (mouse) => {
                                if (mouse.button === Qt.LeftButton) {
                                    startX = mouse.x;
                                    startY = mouse.y;
                                    draggingBand = false;
                                    baseSelection = (mouse.modifiers & Qt.ControlModifier) ? root.selectedPaths.slice() : [];
                                }
                            }

                            onPositionChanged: (mouse) => {
                                if ((mouse.buttons & Qt.LeftButton) && (Math.abs(mouse.x - startX) > 8 || Math.abs(mouse.y - startY) > 8)) {
                                    draggingBand = true;
                                    rubberRect.x = Math.min(startX, mouse.x);
                                    rubberRect.y = Math.min(startY, mouse.y);
                                    rubberRect.width = Math.abs(mouse.x - startX);
                                    rubberRect.height = Math.abs(mouse.y - startY);

                                    let sel = baseSelection.slice();
                                    const addPath = (p) => { if (sel.indexOf(p) < 0) sel.push(p); };

                                    if (root.viewMode === "grid") {
                                        const cW = gridView.cellWidth;
                                        const cH = gridView.cellHeight;
                                        const cols = gridView.cols;
                                        for (let i = 0; i < root.filteredItems.length; i++) {
                                            const it = root.filteredItems[i];
                                            if (root.mode === "open_file" || root.mode === "save_file" || root.mode === "select_folder") continue;
                                            const r = Math.floor(i / cols);
                                            const c = i % cols;
                                            const tx = gridView.x + c * cW;
                                            const ty = gridView.y + r * cH - gridView.contentY;
                                            if (tx < rubberRect.x + rubberRect.width && tx + cW > rubberRect.x &&
                                                ty < rubberRect.y + rubberRect.height && ty + cH > rubberRect.y) {
                                                addPath(it.path);
                                            }
                                        }
                                    } else {
                                        const headerOffset = 34; // 30px header + 4px spacing
                                        const rowStride = 44;    // 42px row + 2px spacing
                                        for (let i = 0; i < root.filteredItems.length; i++) {
                                            const it = root.filteredItems[i];
                                            if (root.mode === "open_file" || root.mode === "save_file" || root.mode === "select_folder") continue;
                                            const ty = listCol.y + headerOffset + i * rowStride - listView.contentY;
                                            if (ty < rubberRect.y + rubberRect.height && ty + 42 > rubberRect.y) {
                                                addPath(it.path);
                                            }
                                        }
                                    }
                                    root.selectedPaths = sel;
                                }
                            }

                            onReleased: (mouse) => {
                                if (draggingBand) {
                                    draggingBand = false;
                                    root.justFinishedRubberBand = true;
                                    Qt.callLater(() => { root.justFinishedRubberBand = false; });
                                }
                            }

                            onClicked: (mouse) => {
                                if (root.justFinishedRubberBand) return;
                                root.closeAllPopups();
                                root.clearSelection();
                                bodyRoot.forceActiveFocus();
                                if (!root.isPortal && mouse.button === Qt.RightButton) {
                                    const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                    root.ctxX = pt.x; root.ctxY = pt.y;
                                    root.ctxOnEmpty = true; root.showContextMenu = true;
                                }
                            }
                        }

                        Rectangle {
                            id: rubberRect
                            visible: rubberBandMouse.draggingBand
                            z: 50
                            color: Qt.alpha(Theme.primary, 0.16)
                            border.width: 1.5
                            border.color: Theme.primary
                            radius: 6
                        }

                        // Empty State
                        KansoStatusPage {
                            visible: root.filteredItems.length === 0
                            anchors.fill: parent
                            iconName: root.inTrash ? "delete_outline" : (root.currentPath === "starred://" ? "star_outline" : "folder_open")
                            title: root.searchQuery ? "No matching files" : (root.inTrash ? "Trash is empty" : "Folder is empty")
                            description: root.searchQuery ? "Try a different search query." : ""
                        }

                        // GRID VIEW (Fixed height 2-line ElideMiddle labels, persistent highlight, multi-file DnD)
                        GridView {
                            id: gridView
                            visible: root.viewMode === "grid" && root.filteredItems.length > 0
                            anchors.fill: parent
                            anchors.margins: 6
                            clip: true
                            cacheBuffer: 600
                            interactive: false
                            readonly property int targetCellW: root.gridSize === "small" ? 112 : (root.gridSize === "large" ? 156 : 132)
                            readonly property int cols: Math.max(1, Math.floor(width / targetCellW))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: root.gridSize === "small" ? 104 : (root.gridSize === "large" ? 136 : 120)

                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            model: root.filteredItems
                            delegate: Item {
                                id: gridTile
                                required property int index
                                required property var modelData
                                width: gridView.cellWidth
                                height: gridView.cellHeight
                                readonly property bool selected: root.selectedPaths.indexOf(modelData.path) >= 0
                                readonly property var meta: root.fileTypeMeta(modelData)
                                readonly property bool isImg: root.showThumbnails && !modelData.isDir && root.isImageFile(modelData.name) && root.fileExt(modelData.name) !== "webp"
                                readonly property bool starred: root.isStarred(modelData.path)

                                Rectangle {
                                    id: tileCard
                                    anchors.fill: parent; anchors.margins: 4; radius: 16; clip: true
                                    color: gridTile.selected
                                        ? Theme.secondaryContainer
                                        : (tileMouse.containsMouse ? Theme.surfaceContainerHigh : "transparent")
                                    border.width: folderDrop.containsDrag ? 2 : 0
                                    border.color: Theme.primary

                                    ColumnLayout {
                                        anchors.fill: parent; anchors.margins: 8; spacing: 6

                                        Rectangle {
                                            visible: gridTile.isImg
                                            Layout.alignment: Qt.AlignHCenter
                                            width: root.gridSize === "small" ? 38 : (root.gridSize === "large" ? 58 : 48)
                                            height: width; radius: 10
                                            color: Theme.surfaceContainer; clip: true
                                            Image {
                                                anchors.fill: parent
                                                source: gridTile.isImg ? ("file://" + modelData.path) : ""
                                                fillMode: Image.PreserveAspectCrop; asynchronous: true
                                                sourceSize.width: 96; sourceSize.height: 96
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
                                                color: Theme.surfaceContainer
                                                Text {
                                                    id: extBadgeTxt; anchors.centerIn: parent
                                                    text: root.fileBadgeLabel(modelData)
                                                    font.family: Theme.fontFamily; font.pixelSize: 9; font.weight: Font.Bold; color: gridTile.meta.color
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 32
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignTop
                                            text: root.displayLabel(modelData)
                                            elide: Text.ElideMiddle
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: gridTile.selected ? Theme.onSecondaryContainer : Theme.onSurface
                                        }
                                    }

                                    Item {
                                        id: dragProxy
                                        Drag.dragType: Drag.Automatic
                                        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                                    }

                                    // Multi-file drag count badge overlay
                                    Rectangle {
                                        visible: dragProxy.Drag.active && root.isSelected(modelData.path) && root.selectedPaths.length > 1
                                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 6
                                        width: 24; height: 24; radius: 12; color: Theme.primary; z: 30
                                        Text {
                                            anchors.centerIn: parent; text: String(root.selectedPaths.length)
                                            font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.onPrimary
                                        }
                                    }

                                    DropArea {
                                        id: folderDrop
                                        anchors.fill: parent
                                        enabled: !root.isPortal && modelData.isDir && !root.isVirtualDir
                                        keys: ["text/uri-list"]
                                        onDropped: (drop) => {
                                            if (drop.hasUrls) {
                                                const uris = drop.urls.map(u => u.toString());
                                                const cmd = (drop.modifiers & Qt.ControlModifier) ? "copy-files" : "move-files";
                                                root.runAction(["/home/lex/.local/bin/kanso-files-helper", cmd, modelData.path].concat(uris));
                                                drop.acceptProposedAction();
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        property point pressPos: Qt.point(0, 0)
                                        property bool pressedPreSelected: false
                                        onPressed: (mouse) => {
                                            pressPos = Qt.point(mouse.x, mouse.y);
                                            pressedPreSelected = false;
                                            if (mouse.button === Qt.LeftButton
                                                && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))
                                                && !root.isSelected(modelData.path)
                                                && !(!root.isPortal && root.singleClickToOpen)) {
                                                root.handleItemClick(modelData, gridTile.index, 0);
                                                pressedPreSelected = true;
                                            }
                                        }
                                        onPositionChanged: (mouse) => {
                                            if (!root.isPortal && (mouse.buttons & Qt.LeftButton) && !dragProxy.Drag.active &&
                                                (Math.abs(mouse.x - pressPos.x) > 12 || Math.abs(mouse.y - pressPos.y) > 12)) {
                                                root.startMultiDrag(modelData, dragProxy);
                                            }
                                        }
                                        onReleased: { if (dragProxy.Drag.active) dragProxy.Drag.active = false; }
                                        onClicked: (mouse) => {
                                            root.closeAllPopups(); bodyRoot.forceActiveFocus();
                                            if (!root.isPortal && mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) { root.selectedPaths = [modelData.path]; root.lastSelectedIdx = gridTile.index; }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x; root.ctxY = pt.y; root.ctxOnEmpty = false; root.showContextMenu = true;
                                            } else if (!(mouse.button === Qt.LeftButton && pressedPreSelected && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))) {
                                                root.handleItemClick(modelData, gridTile.index, mouse.modifiers);
                                            }
                                            pressedPreSelected = false;
                                        }
                                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root.openFileNative(modelData); }
                                    }

                                    KansoIconButton {
                                        visible: !root.isPortal && !root.inTrash && (gridTile.starred || tileMouse.containsMouse)
                                        anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 4
                                        implicitWidth: 24; implicitHeight: 24
                                        materialIcon: "star"
                                        iconColor: gridTile.starred ? "#ebcb8b" : Theme.onSurfaceVariant
                                        onClicked: root.toggleStar(modelData.path)
                                    }
                                }
                            }
                        }

                        // LIST VIEW (with DropArea, Multi-File DnD, and exact 42px row height)
                        ColumnLayout {
                            id: listCol
                            visible: root.viewMode === "list" && root.filteredItems.length > 0
                            anchors.fill: parent; anchors.margins: 6; spacing: 4

                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 30; radius: 10; color: Theme.surfaceContainer
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 42; anchors.rightMargin: 36; spacing: 12
                                    Text { text: "Name"; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurfaceVariant }
                                    Text { text: "Size"; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurfaceVariant }
                                    Text { text: "Type"; Layout.preferredWidth: 130; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurfaceVariant }
                                    Text { text: "Modified"; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurfaceVariant }
                                }
                            }

                            ListView {
                                id: listView
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 2; cacheBuffer: 600
                                interactive: false
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                model: root.filteredItems

                                delegate: Rectangle {
                                    id: listRow
                                    required property int index
                                    required property var modelData
                                    width: ListView.view.width; height: 42; radius: 12
                                    readonly property bool selected: root.selectedPaths.indexOf(modelData.path) >= 0
                                    readonly property var meta: root.fileTypeMeta(modelData)
                                    readonly property bool starred: root.isStarred(modelData.path)
                                    color: selected ? Theme.secondaryContainer : (rowMouse.containsMouse ? Theme.surfaceContainerHigh : "transparent")
                                    border.width: listFolderDrop.containsDrag ? 2 : 0
                                    border.color: Theme.primary

                                    Item {
                                        id: listDragProxy
                                        Drag.dragType: Drag.Automatic
                                        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                                    }

                                    DropArea {
                                        id: listFolderDrop
                                        anchors.fill: parent
                                        enabled: !root.isPortal && modelData.isDir && !root.isVirtualDir
                                        keys: ["text/uri-list"]
                                        onDropped: (drop) => {
                                            if (drop.hasUrls) {
                                                const uris = drop.urls.map(u => u.toString());
                                                const cmd = (drop.modifiers & Qt.ControlModifier) ? "copy-files" : "move-files";
                                                root.runAction(["/home/lex/.local/bin/kanso-files-helper", cmd, modelData.path].concat(uris));
                                                drop.acceptProposedAction();
                                            }
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 12
                                        MaterialSymbol { text: listRow.meta.icon; fill: listRow.meta.filled ? 1 : 0; iconSize: 20; color: listRow.meta.color }
                                        Text {
                                            text: root.displayLabel(modelData)
                                            Layout.fillWidth: true; elide: Text.ElideMiddle
                                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                            color: listRow.selected ? Theme.onSecondaryContainer : Theme.onSurface
                                        }
                                        Text {
                                            text: modelData.sizeHuman || "—"; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignRight
                                            font.family: Theme.fontFamily; font.pixelSize: 12; color: listRow.selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                        }
                                        Text {
                                            text: modelData.typeLabel || ""; Layout.preferredWidth: 130; elide: Text.ElideRight
                                            font.family: Theme.fontFamily; font.pixelSize: 12; color: listRow.selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                        }
                                        Text {
                                            text: modelData.mtimeHuman || ""; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight
                                            font.family: Theme.fontFamily; font.pixelSize: 12; color: listRow.selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                        }
                                        KansoIconButton {
                                            visible: !root.isPortal && !root.inTrash
                                            opacity: (listRow.starred || rowMouse.containsMouse) ? 1.0 : 0.0
                                            implicitWidth: 24; implicitHeight: 24
                                            materialIcon: "star"
                                            iconColor: listRow.starred ? "#ebcb8b" : Theme.onSurfaceVariant
                                            onClicked: root.toggleStar(modelData.path)
                                        }
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent; anchors.rightMargin: root.isPortal ? 0 : 32
                                        hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        property point pressPos: Qt.point(0, 0)
                                        property bool pressedPreSelected: false
                                        onPressed: (mouse) => {
                                            pressPos = Qt.point(mouse.x, mouse.y);
                                            pressedPreSelected = false;
                                            if (mouse.button === Qt.LeftButton
                                                && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))
                                                && !root.isSelected(modelData.path)
                                                && !(!root.isPortal && root.singleClickToOpen)) {
                                                root.handleItemClick(modelData, listRow.index, 0);
                                                pressedPreSelected = true;
                                            }
                                        }
                                        onPositionChanged: (mouse) => {
                                            if (!root.isPortal && (mouse.buttons & Qt.LeftButton) && !listDragProxy.Drag.active &&
                                                (Math.abs(mouse.x - pressPos.x) > 12 || Math.abs(mouse.y - pressPos.y) > 12)) {
                                                root.startMultiDrag(modelData, listDragProxy);
                                            }
                                        }
                                        onReleased: { if (listDragProxy.Drag.active) listDragProxy.Drag.active = false; }
                                        onClicked: (mouse) => {
                                            root.closeAllPopups(); bodyRoot.forceActiveFocus();
                                            if (!root.isPortal && mouse.button === Qt.RightButton) {
                                                if (!root.isSelected(modelData.path)) { root.selectedPaths = [modelData.path]; root.lastSelectedIdx = listRow.index; }
                                                const pt = mapToItem(bodyRoot, mouse.x, mouse.y);
                                                root.ctxX = pt.x; root.ctxY = pt.y; root.ctxOnEmpty = false; root.showContextMenu = true;
                                            } else if (!(mouse.button === Qt.LeftButton && pressedPreSelected && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))) {
                                                root.handleItemClick(modelData, listRow.index, mouse.modifiers);
                                            }
                                            pressedPreSelected = false;
                                        }
                                        onDoubleClicked: (mouse) => { if (mouse.button === Qt.LeftButton) root.openFileNative(modelData); }
                                    }
                                }
                            }
                        }
                    }

                    // PORTAL ACTION FOOTER (Save filename input, filter dropdown, Cancel & Open/Save buttons)
                    Rectangle {
                        visible: root.isPortal
                        Layout.fillWidth: true
                        implicitHeight: 62
                        color: Theme.surfaceContainer

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16; anchors.rightMargin: 16
                            spacing: 10

                            // Save filename field
                            Rectangle {
                                visible: root.mode === "save_file"
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: 19
                                color: Theme.surfaceContainerHighest
                                border.width: saveNameInput.activeFocus ? 1.5 : 0
                                border.color: Theme.primary

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                                    Text {
                                        text: "Name:"
                                        font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold
                                        color: Theme.primary
                                    }
                                    TextInput {
                                        id: saveNameInput
                                        Layout.fillWidth: true
                                        text: root.saveFileName
                                        color: Theme.onSurface
                                        font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                        clip: true
                                        onTextChanged: root.saveFileName = text
                                        onAccepted: root.confirmPortal()
                                    }
                                }
                            }

                            Text {
                                visible: root.mode !== "save_file"
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall
                                color: Theme.onSurfaceVariant
                                elide: Text.ElideMiddle
                                text: {
                                    if (root.mode === "select_folder") {
                                        const d = root.selectedItems.find(it => it.isDir);
                                        return "Selected folder: " + (d ? d.path : root.currentPath);
                                    }
                                    const files = root.selectedItems.filter(it => !it.isDir);
                                    if (files.length === 0) return root.statusMsg;
                                    if (files.length === 1) return files[0].name;
                                    return `${files.length} files selected`;
                                }
                            }

                            KansoDropdown {
                                visible: root.mode !== "select_folder" && root.effectiveFilters.length > 0
                                preferUpward: true
                                model: root.effectiveFilters.map(f => f.label)
                                currentIndex: root.activeFilterIdx
                                onSelected: (idx) => root.activeFilterIdx = idx
                            }

                            KansoPillButton {
                                text: "Cancel"
                                variant: KansoPillButton.Variant.Tonal
                                onClicked: root.cancelled()
                            }

                            KansoPillButton {
                                text: root.mode === "save_file" ? "Save" : (root.mode === "select_folder" ? "Select" : "Open")
                                materialIcon: root.mode === "save_file" ? "save" : "check"
                                variant: KansoPillButton.Variant.Filled
                                enabled: root.portalCanConfirm
                                onClicked: root.confirmPortal()
                            }
                        }
                    }
                }

                // Browser Mode Status Footer
                Text {
                    visible: !root.isPortal
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.leftMargin: 20; anchors.bottomMargin: 10
                    font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant
                    text: {
                        if (root.selectedItems.length === 0) return root.statusMsg;
                        let totalBytes = 0;
                        for (let i = 0; i < root.selectedItems.length; i++) totalBytes += (root.selectedItems[i].size || 0);
                        const sizeTxt = totalBytes > 0
                            ? (totalBytes >= 1048576 ? ` (${(totalBytes / 1048576).toFixed(1)} MB)` : ` (${Math.max(1, Math.round(totalBytes / 1024))} KB)`)
                            : "";
                        return `${root.selectedItems.length} ${root.selectedItems.length === 1 ? "item" : "items"} selected${sizeTxt}`;
                    }
                }

                // Material 3 FAB (hidden in Portal mode and virtual folders)
                Item {
                    visible: !root.isPortal && !root.isVirtualDir
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.rightMargin: 20; anchors.bottomMargin: 18
                    width: 56; height: 56

                    Rectangle {
                        anchors.fill: parent; anchors.topMargin: 3; anchors.bottomMargin: -3
                        radius: 16; color: Qt.rgba(0, 0, 0, 0.28)
                    }

                    Rectangle {
                        anchors.fill: parent; radius: 16
                        color: fabMouse.containsMouse ? Qt.lighter(Theme.primary, 1.08) : Theme.primary
                        Behavior on color { ColorAnimation { duration: 140 } }
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.showFabMenu ? "close" : "add"
                            iconSize: 24; color: Theme.onPrimary
                        }
                        MouseArea {
                            id: fabMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { const n = !root.showFabMenu; root.closeAllPopups(); root.showFabMenu = n; }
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
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
            anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.rightMargin: 30; anchors.bottomMargin: 94
            width: 196; implicitHeight: fabMenuCol.implicitHeight + 12
            radius: 16; color: Theme.surfaceContainerHigh
            border.width: 0
            ColumnLayout {
                id: fabMenuCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                KansoPillButton {
                    Layout.fillWidth: true; variant: KansoPillButton.Variant.Text; materialIcon: "create_new_folder"; text: "New Folder..."
                    onClicked: { root.closeAllPopups(); root.openNewFolderDialog(); }
                }
                KansoPillButton {
                    Layout.fillWidth: true; variant: KansoPillButton.Variant.Text; materialIcon: "note_add"; text: "New File..."
                    onClicked: { root.closeAllPopups(); root.openNewFileDialog(); }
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
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
            anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: root.isPortal ? 14 : 54
            width: 224; implicitHeight: viewMenuCol.implicitHeight + 12
            radius: 16; color: Theme.surfaceContainerHigh
            border.width: 0
            ColumnLayout {
                id: viewMenuCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                Text { text: "Sort"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.onSurfaceVariant; leftPadding: 10; topPadding: 4 }
                Repeater {
                    model: [
                        { label: "A–Z", key: "name", asc: true },
                        { label: "Z–A", key: "name", asc: false },
                        { label: "Last Modified", key: "mtime", asc: false },
                        { label: "Size", key: "size", asc: false },
                        { label: "Group by Type", key: "type", asc: true }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool chosen: root.sortBy === modelData.key && root.sortAsc === modelData.asc
                        Layout.fillWidth: true; implicitHeight: 32; radius: 10
                        color: sortRowMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                        MouseArea {
                            id: sortRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.sortBy = modelData.key; root.sortAsc = modelData.asc; root.savePrefs(); root.closeAllPopups(); }
                        }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            Text { text: modelData.label; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                            MaterialSymbol { visible: chosen; text: "check"; iconSize: 16; color: Theme.primary }
                        }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.25) }
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 32; radius: 10
                    color: hidMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                    MouseArea { id: hidMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.showHidden = !root.showHidden; root.savePrefs(); root.loadDir(false); root.closeAllPopups(); } }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                        Text { text: "Show Hidden Files"; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                        MaterialSymbol { visible: root.showHidden; text: "check"; iconSize: 16; color: Theme.primary }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.25) }
                Text { text: "Placement"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.onSurfaceVariant; leftPadding: 10; topPadding: 4 }
                Repeater {
                    model: [
                        { label: "Folders First", key: "folders_first" },
                        { label: "Files First", key: "files_first" },
                        { label: "Mixed", key: "mixed" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool chosen: root.folderPlacement === modelData.key
                        Layout.fillWidth: true; implicitHeight: 32; radius: 10
                        color: plRowMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                        MouseArea {
                            id: plRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.folderPlacement = modelData.key; root.savePrefs(); root.closeAllPopups(); }
                        }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            Text { text: modelData.label; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                            MaterialSymbol { visible: chosen; text: "check"; iconSize: 16; color: Theme.primary }
                        }
                    }
                }
            }
        }

        // Hamburger Menu Popover
        Rectangle {
            visible: opacity > 0 && !root.isPortal
            opacity: root.showHamburgerMenu ? 1.0 : 0.0
            scale: root.showHamburgerMenu ? 1.0 : 0.94
            transformOrigin: Item.TopRight
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
            anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 14
            width: 244; implicitHeight: hamCol.implicitHeight + 12
            radius: 16; color: Theme.surfaceContainerHigh
            border.width: 0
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
                        Rectangle { visible: modelData.label === "---"; anchors.centerIn: parent; width: parent.width - 12; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.25) }
                        Rectangle {
                            visible: modelData.label !== "---"
                            enabled: modelData.act !== "undo" || root.undoStack.length > 0
                            opacity: enabled ? 1.0 : 0.45
                            anchors.fill: parent; radius: 10
                            color: hamRowMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                            MouseArea {
                                id: hamRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                enabled: parent.enabled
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
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                MaterialSymbol { text: modelData.icon || ""; iconSize: 17; color: Theme.onSurface }
                                Text { text: modelData.label; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                                Text { text: modelData.shortcut || ""; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.onSurfaceVariant }
                            }
                        }
                    }
                }
            }
        }

        // Right-Click Context Menu
        Rectangle {
            visible: opacity > 0 && !root.isPortal
            opacity: root.showContextMenu ? 1.0 : 0.0
            scale: root.showContextMenu ? 1.0 : 0.94
            transformOrigin: Item.TopLeft
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
            x: Math.min(root.ctxX, Math.max(8, bodyRoot.width - width - 10))
            y: Math.min(root.ctxY, Math.max(8, bodyRoot.height - height - 10))
            width: 230; implicitHeight: ctxCol.implicitHeight + 12
            radius: 16; color: Theme.surfaceContainerHigh
            border.width: 0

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
                            if (single && it) {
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
                        Rectangle { visible: modelData.label === "---"; anchors.centerIn: parent; width: parent.width - 10; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.25) }
                        Rectangle {
                            visible: modelData.label !== "---"
                            enabled: modelData.enabled !== false
                            opacity: enabled ? 1.0 : 0.45
                            anchors.fill: parent; radius: 10
                            color: ctxRowMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                            MouseArea {
                                id: ctxRowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                enabled: parent.enabled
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
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                MaterialSymbol { text: modelData.icon || ""; iconSize: 16; color: modelData.act === "deletePerm" ? Theme.error : Theme.onSurface }
                                Text { text: modelData.label; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: modelData.act === "deletePerm" ? Theme.error : Theme.onSurface }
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
            anchors.bottomMargin: root.toastVisible ? (root.isPortal ? 74 : 28) : 14
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
            implicitWidth: toastRow.implicitWidth + 24; implicitHeight: 40; radius: 20
            color: Theme.surfaceContainerHighest
            RowLayout {
                id: toastRow; anchors.centerIn: parent; spacing: 10
                Text { text: root.toastText; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                KansoPillButton {
                    visible: root.toastHasUndo
                    implicitHeight: 28; text: "Undo"; variant: KansoPillButton.Variant.Tonal
                    onClicked: root.performUndo()
                }
            }
        }

        // =========================================================================
        // MODAL DIALOGS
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
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve } }
                radius: 24
                color: Theme.surfaceContainerHigh
                clip: true
                MouseArea { anchors.fill: parent; hoverEnabled: true; preventStealing: true; onPressed: (m) => m.accepted = true; onWheel: (w) => w.accepted = true }

                Flickable {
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
                            Text {
                                text: root.modalType === "newFolder" ? "New Folder" : (root.modalType === "newFile" ? "New File" : (root.modalType === "rename" ? "Rename" : "Compress"))
                                font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 44; radius: 14
                                color: Theme.surface
                                border.width: 1; border.color: Theme.primary
                                TextInput {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: Text.AlignVCenter
                                    text: root.modalInputText; onTextChanged: root.modalInputText = text
                                    color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                    onVisibleChanged: if (visible) { forceActiveFocus(); selectAll(); }
                                    onAccepted: modalConfirmBtn.clicked()
                                }
                            }
                            RowLayout {
                                visible: root.modalType === "compress"; Layout.fillWidth: true; spacing: 8
                                Text { text: "Format:"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurfaceVariant }
                                Repeater {
                                    model: ["zip", "tar.xz", "tar.gz", "7z"]
                                    delegate: KansoPillButton {
                                        required property string modelData
                                        text: "." + modelData
                                        variant: root.compressFormat === modelData ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                                        onClicked: root.compressFormat = modelData
                                    }
                                }
                            }
                            readonly property bool nameExists: {
                                const v = root.modalInputText.trim();
                                if (!v || root.modalType === "compress") return false;
                                if (root.modalType === "rename" && root.modalTargetItem && v === root.modalTargetItem.name) return false;
                                return root.items.some(it => it.name === v);
                            }
                            Text { visible: dlgInput.nameExists; text: "An item with this name already exists."; font.family: Theme.fontFamily; font.pixelSize: 12; color: "#ebcb8b" }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Item { Layout.fillWidth: true }
                                KansoPillButton { text: "Cancel"; variant: KansoPillButton.Variant.Tonal; onClicked: root.modalType = "" }
                                KansoPillButton {
                                    id: modalConfirmBtn
                                    enabled: !dlgInput.nameExists && root.modalInputText.trim().length > 0
                                    text: root.modalType === "rename" ? "Rename" : "Create"
                                    variant: KansoPillButton.Variant.Filled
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
                                    Text {
                                        text: dlgConflict.firstConflict && dlgConflict.firstConflict.isDir
                                            ? (root.pendingConflicts.length > 1 ? `Merge ${root.pendingConflicts.length} folders?` : `Merge folder "${dlgConflict.firstConflict.name}"?`)
                                            : (root.pendingConflicts.length > 1 ? `Replace ${root.pendingConflicts.length} files?` : `Replace "${dlgConflict.firstConflict ? dlgConflict.firstConflict.name : ""}"?`)
                                        font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.onSurface; wrapMode: Text.WordWrap; Layout.fillWidth: true
                                    }
                                    Text { text: `An item with the same name already exists in "${root.folderLabel(root.currentPath)}".`; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                }
                            }
                            Rectangle {
                                visible: dlgConflict.firstConflict !== null; Layout.fillWidth: true; implicitHeight: conflictMetaCol.implicitHeight + 18; radius: 14; color: Theme.surface
                                ColumnLayout {
                                    id: conflictMetaCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 } spacing: 6
                                    RowLayout { Layout.fillWidth: true; Text { text: "Existing:"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; Layout.preferredWidth: 70 } Text { text: dlgConflict.firstConflict ? `${dlgConflict.firstConflict.destSize}  •  ${dlgConflict.firstConflict.destMtime}` : ""; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurface; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight } }
                                    RowLayout { Layout.fillWidth: true; Text { text: "New:"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.primary; font.weight: Font.DemiBold; Layout.preferredWidth: 70 } Text { text: dlgConflict.firstConflict ? `${dlgConflict.firstConflict.srcSize}  •  ${dlgConflict.firstConflict.srcMtime}` : ""; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurface; Layout.fillWidth: true; horizontalAlignment: Text.AlignRight } }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 8
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Danger; text: dlgConflict.firstConflict && dlgConflict.firstConflict.isDir ? "Merge" : "Replace"; onClicked: { root.executePaste("replace"); root.modalType = ""; } }
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Filled; text: "Keep Both (Rename)"; onClicked: { root.executePaste("rename"); root.modalType = ""; } }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Tonal; text: "Skip"; onClicked: { root.executePaste("skip"); root.modalType = ""; } }
                                    KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Outlined; text: "Cancel"; onClicked: { root.pendingPaste = null; root.pendingConflicts = []; root.modalType = ""; } }
                                }
                            }
                        }

                        // 2. Confirm Permanent Delete
                        ColumnLayout {
                            id: dlgDelete; visible: root.modalType === "confirmDelete"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 14
                            Text { text: "Delete Permanently?"; font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface }
                            Text { text: `Are you sure you want to permanently delete ${root.selectedPaths.length} ${root.selectedPaths.length === 1 ? "item" : "items"}? This cannot be undone.`; wrapMode: Text.WordWrap; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurfaceVariant }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8; Item { Layout.fillWidth: true }
                                KansoPillButton { text: "Cancel"; variant: KansoPillButton.Variant.Tonal; onClicked: root.modalType = "" }
                                KansoPillButton { text: "Delete"; variant: KansoPillButton.Variant.Danger; onClicked: { root.runAction(["rm", "-rf"].concat(root.selectedPaths)); root.clearSelection(); root.modalType = ""; } }
                            }
                        }

                        // 3. Executable Ask Dialog
                        ColumnLayout {
                            id: dlgExec; visible: root.modalType === "execAsk"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 14
                            RowLayout {
                                Layout.fillWidth: true; spacing: 12
                                Rectangle { width: 42; height: 42; radius: 14; color: Qt.alpha(Theme.primary, 0.16); MaterialSymbol { anchors.centerIn: parent; text: "terminal"; iconSize: 22; color: Theme.primary } }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: root.modalTargetItem ? `Run "${root.modalTargetItem.name}"?` : "Run Executable"; font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.onSurface; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                    Text { text: "This file has executable permissions."; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; Layout.fillWidth: true }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 8
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Filled; text: "Run"; onClicked: { root.runExecutable(root.modalTargetItem, false); root.modalType = ""; } }
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Tonal; text: "Run in Terminal"; onClicked: { root.runExecutable(root.modalTargetItem, true); root.modalType = ""; } }
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Tonal; visible: root.modalTargetItem && root.isTextOrCode(root.modalTargetItem.name); text: "Open in Editor"; onClicked: { Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", root.modalTargetItem.path]); root.modalType = ""; } }
                                KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Outlined; text: "Cancel"; onClicked: root.modalType = "" }
                            }
                        }

                        // 4. Open With Dialog
                        ColumnLayout {
                            id: dlgOpenWith; visible: root.modalType === "openWith"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Open With"; font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface; Layout.fillWidth: true }
                                KansoIconButton { implicitWidth: 28; implicitHeight: 28; materialIcon: "close"; onClicked: root.modalType = "" }
                            }
                            Text { text: root.modalTargetItem ? `${root.modalTargetItem.name} (${root.openWithData.typeLabel || root.openWithData.mime || "File"})` : ""; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; elide: Text.ElideMiddle; Layout.fillWidth: true }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 48; radius: 14; color: Theme.surface
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                    MaterialSymbol { text: "star"; iconSize: 18; color: Theme.onSurface }
                                    Text { text: "Always use for this file type"; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                                    KansoSwitch { checked: root.openWithSetDefault; onToggled: (c) => root.openWithSetDefault = c }
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 38; radius: 19; color: Theme.surface
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                                    MaterialSymbol { text: "search"; iconSize: 17; color: Theme.onSurfaceVariant }
                                    TextInput {
                                        Layout.fillWidth: true
                                        color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: 13
                                        text: root.openWithQuery
                                        onTextChanged: root.openWithQuery = text
                                        clip: true
                                        Text {
                                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                            text: "Search applications..."
                                            color: Theme.onSurfaceVariant; font: parent.font
                                            visible: !parent.text
                                        }
                                    }
                                }
                            }
                            Flickable {
                                Layout.fillWidth: true; Layout.preferredHeight: 220; contentHeight: appsListCol.implicitHeight; clip: true
                                ColumnLayout {
                                    id: appsListCol; width: parent.width; spacing: 4
                                    Text { visible: root.openWithLoading; text: "Loading applications..."; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant }
                                    Repeater {
                                        model: {
                                            const q = root.openWithQuery.trim().toLowerCase();
                                            const all = (root.openWithData.recommended || []).concat(root.openWithData.others || []);
                                            const base = (root.openWithShowAll || q.length > 0)
                                                ? all
                                                : ((root.openWithData.recommended && root.openWithData.recommended.length > 0) ? root.openWithData.recommended : (root.openWithData.others || []));
                                            if (!q) return base;
                                            return base.filter(a => (a.name || "").toLowerCase().includes(q) || (a.id || "").toLowerCase().includes(q));
                                        }
                                        delegate: Rectangle {
                                            id: owRow
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 46
                                            radius: 12
                                            color: owMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : Theme.surface
                                            MouseArea {
                                                id: owMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "open-with", owRow.modelData.id, root.modalTargetItem.path, root.openWithSetDefault ? "1" : "0"]);
                                                    root.modalType = "";
                                                }
                                            }
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                                IconImage {
                                                    Layout.alignment: Qt.AlignVCenter
                                                    implicitSize: 24
                                                    visible: Boolean(owRow.modelData.icon)
                                                    source: owRow.modelData.icon ? Quickshell.iconPath(owRow.modelData.icon, "application-x-executable") : ""
                                                }
                                                MaterialSymbol {
                                                    Layout.alignment: Qt.AlignVCenter
                                                    visible: !owRow.modelData.icon
                                                    text: "apps"; iconSize: 20; color: Theme.onSurfaceVariant
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: owRow.modelData.name
                                                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium
                                                    color: Theme.onSurface; elide: Text.ElideRight
                                                }
                                                Text {
                                                    visible: owRow.modelData.isDefault
                                                    text: "Default"
                                                    font.family: Theme.fontFamily; font.pixelSize: 11
                                                    color: Theme.primary; font.weight: Font.Bold
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            KansoPillButton { Layout.fillWidth: true; variant: KansoPillButton.Variant.Tonal; text: root.openWithShowAll ? "Show Recommended Only" : "View All Applications"; onClicked: root.openWithShowAll = !root.openWithShowAll }
                        }

                        // 5. Properties Dialog
                        ColumnLayout {
                            id: dlgProps; visible: root.modalType === "properties"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Properties"; font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface; Layout.fillWidth: true }
                                KansoIconButton { implicitWidth: 28; implicitHeight: 28; materialIcon: "close"; onClicked: root.modalType = "" }
                            }
                            Text { visible: root.propsLoading; text: "Reading properties..."; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant }
                            ColumnLayout {
                                visible: !root.propsLoading && root.propsData !== null; Layout.fillWidth: true; spacing: 10
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 64; radius: 16; color: Theme.surface
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 12
                                        Rectangle {
                                            width: 44; height: 44; radius: 14; color: Theme.secondaryContainer
                                            MaterialSymbol { anchors.centerIn: parent; fill: 1; text: root.propsData && root.propsData.isDir ? "folder" : (root.propsData && root.propsData.isExec ? "terminal" : "draft"); iconSize: 22; color: Theme.onSecondaryContainer }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: root.propsData ? root.propsData.name : ""; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: 14; color: Theme.onSurface; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                            Text { text: root.propsData ? root.propsData.typeLabel : ""; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: propsCardCol.implicitHeight + 20; radius: 16; color: Theme.surface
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
                                                Text { text: modelData.k; Layout.preferredWidth: 86; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                                                Text { text: modelData.v; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurface; elide: Text.ElideMiddle; horizontalAlignment: Text.AlignRight }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    visible: root.propsData && !root.propsData.isDir
                                    Layout.fillWidth: true; implicitHeight: 48; radius: 16; color: Theme.surface
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 10
                                        MaterialSymbol { text: "terminal"; iconSize: 19; color: Theme.onSurface }
                                        Text { text: "Executable as Program"; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                                        KansoSwitch {
                                            checked: root.propsData ? root.propsData.isExec : false
                                            onToggled: { if (root.propsData) root.runAction(["chmod", root.propsData.isExec ? "-x" : "+x", root.propsData.path]); }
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
                                Text { text: "Preferences"; font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface; Layout.fillWidth: true }
                                KansoIconButton { implicitWidth: 28; implicitHeight: 28; materialIcon: "close"; onClicked: root.modalType = "" }
                            }
                            KansoPreferenceGroup {
                                title: "General"
                                KansoActionRow {
                                    iconName: "mouse"; title: "Single-click to open items"
                                    KansoSwitch { checked: root.singleClickToOpen; onToggled: (c) => { root.singleClickToOpen = c; root.savePrefs(); } }
                                }
                                KansoActionRow {
                                    iconName: "folder"; title: "Folder & file order"
                                    KansoDropdown {
                                        model: [
                                            { displayName: "Folders First", value: "folders_first" },
                                            { displayName: "Files First", value: "files_first" },
                                            { displayName: "Mixed", value: "mixed" }
                                        ]
                                        currentIndex: root.folderPlacement === "files_first" ? 1 : (root.folderPlacement === "mixed" ? 2 : 0)
                                        onSelected: (idx, val) => { root.folderPlacement = val; root.savePrefs(); }
                                    }
                                }
                                KansoActionRow {
                                    iconName: "visibility"; title: "Show hidden files"
                                    KansoSwitch { checked: root.showHidden; onToggled: (c) => { root.showHidden = c; root.savePrefs(); root.loadDir(false); } }
                                }
                            }
                            KansoPreferenceGroup {
                                title: "Appearance"
                                KansoActionRow {
                                    iconName: "image"; title: "Show image thumbnails"
                                    KansoSwitch { checked: root.showThumbnails; onToggled: (c) => { root.showThumbnails = c; root.savePrefs(); } }
                                }
                                KansoActionRow {
                                    iconName: "grid_view"; title: "Grid icon size"
                                    RowLayout {
                                        spacing: 6
                                        Repeater {
                                            model: ["small", "medium", "large"]
                                            KansoPillButton {
                                                required property string modelData
                                                text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                                                variant: root.gridSize === modelData ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                                                onClicked: { root.gridSize = modelData; root.savePrefs(); }
                                            }
                                        }
                                    }
                                }
                            }
                            KansoPreferenceGroup {
                                title: "Behavior"
                                KansoActionRow {
                                    iconName: "terminal"; title: "Executable files"
                                    RowLayout {
                                        spacing: 6
                                        Repeater {
                                            model: [{ id: "ask", label: "Ask" }, { id: "run", label: "Run" }, { id: "view", label: "Display" }]
                                            KansoPillButton {
                                                required property var modelData
                                                text: modelData.label
                                                variant: root.execBehavior === modelData.id ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                                                onClicked: { root.execBehavior = modelData.id; root.savePrefs(); }
                                            }
                                        }
                                    }
                                }
                                KansoActionRow {
                                    iconName: "delete"; title: "Trash archive after extraction"
                                    KansoSwitch { checked: root.trashArchiveAfterExtract; onToggled: (c) => { root.trashArchiveAfterExtract = c; root.savePrefs(); } }
                                }
                                KansoActionRow {
                                    iconName: "warning"; title: "Confirm permanent delete"
                                    KansoSwitch { checked: root.confirmPermanentDelete; onToggled: (c) => { root.confirmPermanentDelete = c; root.savePrefs(); } }
                                }
                            }
                        }

                        // 7. Shortcuts Dialog
                        ColumnLayout {
                            id: dlgShortcuts; visible: root.modalType === "shortcuts"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Keyboard Shortcuts"; font.family: Theme.fontFamily; font.pixelSize: 18; font.weight: Font.Bold; color: Theme.onSurface; Layout.fillWidth: true }
                                KansoIconButton { implicitWidth: 28; implicitHeight: 28; materialIcon: "close"; onClicked: root.modalType = "" }
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: scListCol.implicitHeight + 16; radius: 16; color: Theme.surface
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
                                            Text { text: modelData.d; Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurface }
                                            Rectangle { implicitWidth: scKeyTxt.implicitWidth + 14; implicitHeight: 22; radius: 8; color: Theme.surfaceContainerHighest; Text { id: scKeyTxt; anchors.centerIn: parent; text: modelData.k; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.primary } }
                                        }
                                    }
                                }
                            }
                        }

                        // 8. About Dialog
                        ColumnLayout {
                            id: dlgAbout; visible: root.modalType === "about"; anchors { left: parent.left; right: parent.right; top: parent.top } spacing: 12
                            RowLayout { Layout.fillWidth: true; Item { Layout.fillWidth: true } KansoIconButton { implicitWidth: 28; implicitHeight: 28; materialIcon: "close"; onClicked: root.modalType = "" } }
                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter; width: 72; height: 72; radius: 22
                                color: Theme.primaryContainer
                                MaterialSymbol { anchors.centerIn: parent; text: "folder"; fill: 1; iconSize: 38; color: Theme.onPrimaryContainer }
                            }
                            ColumnLayout {
                                Layout.alignment: Qt.AlignHCenter; spacing: 3
                                Text { Layout.alignment: Qt.AlignHCenter; text: "Kanso Files"; font.family: Theme.fontFamily; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.onSurface }
                                Text { Layout.alignment: Qt.AlignHCenter; text: "Kanso Desktop"; font.family: Theme.fontFamily; font.pixelSize: 13; color: Theme.onSurfaceVariant }
                            }
                            Rectangle { Layout.alignment: Qt.AlignHCenter; implicitWidth: verTxt.implicitWidth + 24; implicitHeight: 26; radius: 13; color: Theme.secondaryContainer; Text { id: verTxt; anchors.centerIn: parent; text: "4.0"; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSecondaryContainer } }
                        }
                    }
                }
            }
        }
    }
}
