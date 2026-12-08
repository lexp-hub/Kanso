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
    appTitle: pickerTitle
    showNavRail: false
    width: 980
    height: 640

    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"
    readonly property string pickerMode: Quickshell.env("KANSO_PICKER_MODE") || "open" // open | open_multiple | dir | save
    readonly property string pickerTitle: Quickshell.env("KANSO_PICKER_TITLE") || (pickerMode === "save" ? "Save File" : (pickerMode === "dir" ? "Select Folder" : "Open Files"))
    readonly property string outFile: Quickshell.env("KANSO_PICKER_OUT") || "/tmp/kanso_picker_out.json"
    readonly property string initialDir: {
        const d = Quickshell.env("KANSO_PICKER_DIR") || "";
        return d.length > 0 ? d : homeDir;
    }

    // Navigation history
    property string currentPath: initialDir
    property var history: []
    property var forwardHistory: []
    readonly property bool canGoBack: history.length > 0
    readonly property bool canGoForward: forwardHistory.length > 0
    readonly property bool isVirtualDir: currentPath === "recent://" || currentPath === "starred://"

    // View & Sort preferences (shared with files.qml)
    property string viewMode: "list"
    property string sortBy: "name"
    property bool sortAsc: true
    property bool foldersFirst: true
    property bool showHidden: false
    property bool showThumbnails: false
    property string gridSize: "medium"

    // UI & Selection state
    property bool sidebarVisible: true
    property bool searchActive: false
    property string searchQuery: ""
    property bool editingPath: false
    property var items: []
    property var selectedPaths: []
    property int lastSelectedIdx: -1
    property string saveFileName: Quickshell.env("KANSO_PICKER_DEFAULT_NAME") || "untitled"
    property bool finished: false
    property var bookmarks: []
    property var mountedDrives: []
    readonly property bool isCurrentBookmarked: bookmarks.some(b => b.path === currentPath)

    property bool showViewMenu: false
    property bool showNewFolderModal: false
    property string newFolderName: "New Folder"

    readonly property var filteredItems: {
        const q = searchQuery.trim().toLowerCase();
        let arr = items.filter(it => {
            if (pickerMode === "dir" && !it.isDir) return false;
            return !q || it.name.toLowerCase().includes(q);
        });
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

    // ---------- Processes (Rust-backed) ----------
    Process {
        id: loadPrefsProc
        command: ["cat", homeDir + "/.config/kanso/files-prefs.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    if (p.sortBy) root.sortBy = p.sortBy;
                    if (p.sortAsc !== undefined) root.sortAsc = p.sortAsc;
                    if (p.foldersFirst !== undefined) root.foldersFirst = p.foldersFirst;
                    if (p.showHidden !== undefined) root.showHidden = p.showHidden;
                    if (p.showThumbnails !== undefined) root.showThumbnails = p.showThumbnails;
                    if (p.gridSize) root.gridSize = p.gridSize;
                } catch (e) {}
                root.loadDir();
            }
        }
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

    function toggleBookmark(pathOverride) {
        const p = pathOverride || root.currentPath;
        if (!p || p === "recent://" || p === "starred://") return;
        let list = root.bookmarks.slice();
        const idx = list.findIndex(b => b.path === p);
        if (idx >= 0) list.splice(idx, 1);
        else list.push({ name: folderLabel(p), icon: "bookmark", path: p });
        root.bookmarks = list;
        saveBookmarksProc.payload = JSON.stringify(list);
        saveBookmarksProc.running = false;
        saveBookmarksProc.running = true;
    }

    Process {
        id: mountsProc
        command: ["/home/lex/.local/bin/kanso-files-helper", "mounts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text.trim() || "[]");
                    if (Array.isArray(arr)) root.mountedDrives = arr;
                } catch (e) { root.mountedDrives = []; }
            }
        }
    }

    Process {
        id: listProc
        property string targetPath: root.initialDir
        property bool includeHidden: false
        command: ["/home/lex/.local/bin/kanso-files-helper", "list", targetPath, includeHidden ? "1" : "0"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim() || "[]");
                    if (parsed.length === 1 && parsed[0].error) root.items = [];
                    else root.items = parsed;
                } catch (e) { root.items = []; }
            }
        }
    }

    Process {
        id: mkdirProc
        property string folderPath: ""
        command: ["mkdir", "-p", folderPath]
        onExited: root.loadDir()
    }

    // ---------- Portal Finish ----------
    onClosing: {
        if (!finished) finishCancelled();
    }

    function finishWithUris(uris) {
        finished = true;
        const payload = JSON.stringify({ cancelled: false, uris: uris });
        writeProc.command = ["python3", "-c", "import sys; open(sys.argv[1],'w').write(sys.argv[2])", outFile, payload];
        writeProc.running = true;
    }

    function finishCancelled() {
        finished = true;
        const payload = JSON.stringify({ cancelled: true, uris: [] });
        writeProc.command = ["python3", "-c", "import sys; open(sys.argv[1],'w').write(sys.argv[2])", outFile, payload];
        writeProc.running = true;
    }

    Process {
        id: writeProc
        onExited: Qt.quit()
    }

    // ---------- Helpers ----------
    function folderLabel(p) {
        if (p === "/") return "File System";
        if (p === "recent://") return "Recent";
        if (p === "starred://") return "Starred";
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

    function isArchiveFile(name) {
        const lower = (name || "").toLowerCase();
        return [".zip", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tbz2", ".tar.zst", ".tar", ".7z", ".rar"]
            .some(ext => lower.endsWith(ext));
    }

    function fileTypeMeta(item) {
        if (item.isDir) return { icon: "folder", color: Appearance.colors.colPrimary };
        const ext = fileExt(item.name);
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp"].includes(ext)) return { icon: "image", color: "#a3be8c" };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: "#d8dee9" };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: "#81a1c1" };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: "#bf616a" };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: "#a3be8c" };
        if (isArchiveFile(item.name)) return { icon: "folder_zip", color: "#ebcb8b" };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: "#b48ead" };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770" };
        if (["rs", "py", "js", "ts", "qml", "c", "cpp", "h", "html", "css", "json", "sql", "sh", "xml", "yaml", "yml"].includes(ext))
            return { icon: "code", color: "#8fbcbb" };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: "#88c0d0" };
        return { icon: "draft", color: Appearance.colors.colSubtext };
    }

    function fileBadgeLabel(item) {
        if (item.isDir) return "";
        const lower = (item.name || "").toLowerCase();
        if (lower.endsWith(".tar.gz")) return "TAR.GZ";
        if (lower.endsWith(".tar.xz")) return "TAR.XZ";
        if (lower.endsWith(".tar.bz2")) return "TAR.BZ2";
        const ext = fileExt(item.name).toUpperCase();
        return ext.length > 0 && ext.length <= 6 ? ext : "";
    }

    function isSelected(p) { return selectedPaths.indexOf(p) >= 0; }

    function selectAll() {
        if (pickerMode === "open_multiple") {
            selectedPaths = filteredItems.filter(it => !it.isDir).map(it => it.path);
        }
    }

    function handleItemClick(item, idx, modifiers) {
        if (pickerMode === "save" && !item.isDir) {
            saveFileName = item.name;
            selectedPaths = [item.path];
            lastSelectedIdx = idx;
            return;
        }
        if (pickerMode === "open_multiple" && !item.isDir) {
            if (modifiers & Qt.ControlModifier) {
                let arr = selectedPaths.slice();
                const pos = arr.indexOf(item.path);
                if (pos >= 0) arr.splice(pos, 1);
                else arr.push(item.path);
                selectedPaths = arr;
                lastSelectedIdx = idx;
                return;
            } else if ((modifiers & Qt.ShiftModifier) && lastSelectedIdx >= 0) {
                const lo = Math.min(lastSelectedIdx, idx);
                const hi = Math.max(lastSelectedIdx, idx);
                let arr = [];
                for (let i = lo; i <= hi; i++) {
                    if (filteredItems[i] && !filteredItems[i].isDir) arr.push(filteredItems[i].path);
                }
                selectedPaths = arr;
                return;
            }
        }
        if (pickerMode === "dir" && !item.isDir) return;
        selectedPaths = [item.path];
        lastSelectedIdx = idx;
    }

    function handleItemDoubleClick(item) {
        if (item.isDir) {
            navigate(item.path, true);
        } else if (pickerMode !== "dir") {
            if (pickerMode === "save") saveFileName = item.name;
            selectedPaths = [item.path];
            confirmSelection();
        }
    }

    function confirmSelection() {
        if (pickerMode === "save") {
            const name = saveFileName.trim();
            if (!name || isVirtualDir) return;
            const full = currentPath.replace(/\/$/, "") + "/" + name;
            finishWithUris(["file://" + full]);
            return;
        }
        if (pickerMode === "dir") {
            const target = selectedPaths.length > 0 ? selectedPaths[0] : currentPath;
            if (target === "recent://" || target === "starred://") return;
            finishWithUris(["file://" + target]);
            return;
        }
        if (selectedPaths.length > 0) {
            finishWithUris(selectedPaths.map(p => "file://" + p));
        }
    }

    function loadDir() {
        listProc.running = false;
        listProc.targetPath = currentPath;
        listProc.includeHidden = showHidden;
        listProc.running = true;
    }

    function navigate(dir, pushHist) {
        if (!dir) return;
        showViewMenu = false;
        if (pushHist !== false && currentPath !== dir) {
            history = history.concat([currentPath]);
            forwardHistory = [];
        }
        currentPath = dir;
        selectedPaths = [];
        lastSelectedIdx = -1;
        if (searchActive) { searchActive = false; searchQuery = ""; }
        loadDir();
    }

    function goBack() {
        if (!canGoBack) return;
        const prev = history[history.length - 1];
        history = history.slice(0, -1);
        forwardHistory = forwardHistory.concat([currentPath]);
        navigate(prev, false);
    }

    function goForward() {
        if (!canGoForward) return;
        const nxt = forwardHistory[forwardHistory.length - 1];
        forwardHistory = forwardHistory.slice(0, -1);
        history = history.concat([currentPath]);
        navigate(nxt, false);
    }

    function goUp() {
        if (currentPath === "/" || isVirtualDir) return;
        const parts = currentPath.split("/").filter(Boolean);
        parts.pop();
        navigate("/" + parts.join("/"), true);
    }

    Component.onCompleted: {
        loadBookmarksProc.running = true;
        mountsProc.running = true;
        loadPrefsProc.running = true;
    }

    customBody: Component {
        Item {
            id: bodyRoot
            anchors.fill: parent
            focus: true

            Keys.onPressed: (event) => {
                if (root.showNewFolderModal) {
                    if (event.key === Qt.Key_Escape) { root.showNewFolderModal = false; event.accepted = true; }
                    return;
                }
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                const alt = (event.modifiers & Qt.AltModifier) !== 0;

                if (ctrl && shift && event.key === Qt.Key_N && !root.isVirtualDir) {
                    root.newFolderName = "New Folder";
                    root.showNewFolderModal = true;
                    event.accepted = true;
                    return;
                }
                if (ctrl && !alt) {
                    if (event.key === Qt.Key_A) { root.selectAll(); event.accepted = true; }
                    else if (event.key === Qt.Key_H) { root.showHidden = !root.showHidden; root.loadDir(); event.accepted = true; }
                    else if (event.key === Qt.Key_L && !root.isVirtualDir) { root.editingPath = true; pathInput.forceActiveFocus(); pathInput.selectAll(); event.accepted = true; }
                    else if (event.key === Qt.Key_F) { root.searchActive = true; searchField.forceActiveFocus(); event.accepted = true; }
                    else if (event.key === Qt.Key_1) { root.viewMode = "grid"; event.accepted = true; }
                    else if (event.key === Qt.Key_2) { root.viewMode = "list"; event.accepted = true; }
                } else if (alt && !ctrl) {
                    if (event.key === Qt.Key_Left) { root.goBack(); event.accepted = true; }
                    else if (event.key === Qt.Key_Right) { root.goForward(); event.accepted = true; }
                    else if (event.key === Qt.Key_Up) { root.goUp(); event.accepted = true; }
                } else if (!ctrl && !alt) {
                    if (event.key === Qt.Key_Backspace) { root.goUp(); event.accepted = true; }
                    else if (event.key === Qt.Key_Escape) {
                        root.showViewMenu = false;
                        if (root.searchActive) { root.searchActive = false; root.searchQuery = ""; searchField.text = ""; }
                        else root.finishCancelled();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.confirmSelection();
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
                anchors.margins: 8
                spacing: 8

                // Nautilus-style Left Sidebar
                Rectangle {
                    visible: root.sidebarVisible
                    Layout.preferredWidth: 214
                    Layout.fillHeight: true
                    radius: 16
                    color: Appearance.m3colors.m3surfaceContainer
                    border.width: 1
                    border.color: Appearance.colors.colLayer0Border
                    clip: true

                    StyledFlickable {
                        anchors.fill: parent
                        anchors.margins: 10
                        contentHeight: sideCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: sideCol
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
                                    { name: "Videos", icon: "movie", path: root.homeDir + "/Videos" }
                                ]
                                delegate: RippleButton {
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true; implicitHeight: 35; buttonRadius: 10
                                    colBackground: active ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : "transparent"
                                    onClicked: root.navigate(modelData.path, true)
                                    contentItem: RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                        MaterialSymbol { text: modelData.icon; iconSize: 18; color: active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext }
                                        StyledText {
                                            text: modelData.name; Layout.fillWidth: true
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: active ? Font.Bold : Font.Medium
                                            color: active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: root.bookmarks.length > 0
                                Layout.fillWidth: true; height: 1; Layout.topMargin: 6; Layout.bottomMargin: 4
                                color: Appearance.colors.colLayer0Border
                            }

                            Repeater {
                                model: root.bookmarks
                                delegate: RippleButton {
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 10
                                    colBackground: active ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : "transparent"
                                    onClicked: root.navigate(modelData.path, true)
                                    contentItem: RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 10
                                        MaterialSymbol { text: "bookmark"; iconSize: 17; color: active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext }
                                        StyledText {
                                            text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                                        }
                                        RippleButton {
                                            implicitWidth: 22; implicitHeight: 22; buttonRadius: 11; colBackground: "transparent"
                                            onClicked: root.toggleBookmark(modelData.path)
                                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 13; color: Appearance.colors.colSubtext }
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; Layout.topMargin: 6; Layout.bottomMargin: 4; color: Appearance.colors.colLayer0Border }

                            Repeater {
                                model: root.mountedDrives
                                delegate: RippleButton {
                                    required property var modelData
                                    readonly property bool active: root.currentPath === modelData.path
                                    Layout.fillWidth: true; implicitHeight: 34; buttonRadius: 10
                                    colBackground: active ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : "transparent"
                                    onClicked: root.navigate(modelData.path, true)
                                    contentItem: RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                        MaterialSymbol { text: "usb"; iconSize: 17; color: active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext }
                                        StyledText { text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight; font.pixelSize: Appearance.font.pixelSize.small }
                                    }
                                }
                            }

                            RippleButton {
                                readonly property bool active: root.currentPath === "/"
                                Layout.fillWidth: true; implicitHeight: 35; buttonRadius: 10
                                colBackground: active ? Qt.alpha(Appearance.colors.colPrimary, 0.18) : "transparent"
                                onClicked: root.navigate("/", true)
                                contentItem: RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                    MaterialSymbol { text: "hard_drive"; iconSize: 18; color: active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext }
                                    StyledText {
                                        text: "File System"; Layout.fillWidth: true
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: active ? Font.Bold : Font.Medium
                                        color: active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                        }
                    }
                }

                // Right Main Pane
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    // Nautilus Headerbar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: root.sidebarVisible = !root.sidebarVisible
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "dock_to_left"; iconSize: 18 }
                            StyledToolTip { text: "Toggle Sidebar" }
                        }

                        Rectangle {
                            implicitHeight: 34; implicitWidth: 70; radius: 10
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent; spacing: 0
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 10; colBackground: "transparent"
                                    enabled: root.canGoBack; opacity: enabled ? 1.0 : 0.35
                                    onClicked: root.goBack()
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 20 }
                                }
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 10; colBackground: "transparent"
                                    enabled: root.canGoForward; opacity: enabled ? 1.0 : 0.35
                                    onClicked: root.goForward()
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 20 }
                                }
                            }
                        }

                        // Breadcrumb / Editable Path / Search
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 36; radius: 12
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            border.width: (root.editingPath || root.searchActive) ? 1 : 0
                            border.color: Appearance.colors.colPrimary

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 4

                                RowLayout {
                                    visible: root.searchActive; Layout.fillWidth: true; spacing: 6
                                    MaterialSymbol { text: "search"; iconSize: 17; color: Appearance.colors.colPrimary }
                                    TextInput {
                                        id: searchField; Layout.fillWidth: true
                                        color: Appearance.colors.colOnLayer0; font.family: Appearance.font.family.main; font.pixelSize: Appearance.font.pixelSize.small
                                        onTextChanged: root.searchQuery = text
                                        Keys.onEscapePressed: { text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                        Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Search..."; color: Appearance.colors.colSubtext; font: parent.font; visible: !parent.text }
                                    }
                                    RippleButton {
                                        implicitWidth: 24; implicitHeight: 24; buttonRadius: 12; colBackground: "transparent"
                                        onClicked: { searchField.text = ""; root.searchActive = false; bodyRoot.forceActiveFocus(); }
                                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 15 }
                                    }
                                }

                                RowLayout {
                                    visible: !root.searchActive && !root.editingPath
                                    Layout.fillWidth: true; spacing: 2
                                    Repeater {
                                        model: {
                                            if (root.currentPath === "recent://") return [{ label: "Recent", path: "recent://" }];
                                            if (root.currentPath === "starred://") return [{ label: "Starred", path: "starred://" }];
                                            const segs = root.currentPath.split("/").filter(Boolean);
                                            let acc = "";
                                            let arr = [{ label: "/", path: "/" }];
                                            for (const s of segs) { acc += "/" + s; arr.push({ label: s, path: acc }); }
                                            return arr;
                                        }
                                        delegate: RowLayout {
                                            required property int index
                                            required property var modelData
                                            spacing: 1
                                            StyledText { visible: index > 1; text: "/"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.small }
                                            RippleButton {
                                                implicitHeight: 26; implicitWidth: crumbLbl.implicitWidth + 14; buttonRadius: 7; colBackground: "transparent"
                                                onClicked: root.navigate(modelData.path, true)
                                                contentItem: StyledText { id: crumbLbl; anchors.centerIn: parent; text: modelData.label; font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.Medium }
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
                                    Layout.fillWidth: true; text: root.currentPath
                                    color: Appearance.colors.colOnLayer0; font.family: Appearance.font.family.main; font.pixelSize: Appearance.font.pixelSize.small
                                    onAccepted: { root.editingPath = false; root.navigate(text.trim(), true); bodyRoot.forceActiveFocus(); }
                                    Keys.onEscapePressed: { root.editingPath = false; bodyRoot.forceActiveFocus(); }
                                }

                                RippleButton {
                                    visible: !root.isVirtualDir && !root.searchActive
                                    implicitWidth: 26; implicitHeight: 26; buttonRadius: 8; colBackground: "transparent"
                                    onClicked: root.toggleBookmark()
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: root.isCurrentBookmarked ? "bookmark_added" : "bookmark_add"
                                        iconSize: 16; color: root.isCurrentBookmarked ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: root.searchActive ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: {
                                root.searchActive = !root.searchActive;
                                if (root.searchActive) searchField.forceActiveFocus();
                                else { searchField.text = ""; bodyRoot.forceActiveFocus(); }
                            }
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "search"; iconSize: 18 }
                            StyledToolTip { text: "Search (Ctrl+F)" }
                        }

                        RippleButton {
                            visible: !root.isVirtualDir
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: { root.newFolderName = "New Folder"; root.showNewFolderModal = true; }
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "create_new_folder"; iconSize: 18 }
                            StyledToolTip { text: "New Folder (Ctrl+Shift+N)" }
                        }

                        Rectangle {
                            implicitHeight: 34; implicitWidth: 68; radius: 10
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent; spacing: 0
                                RippleButton {
                                    Layout.fillWidth: true; Layout.fillHeight: true; buttonRadius: 10; colBackground: "transparent"
                                    onClicked: root.viewMode = (root.viewMode === "grid") ? "list" : "grid"
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.viewMode === "grid" ? "view_list" : "grid_view"; iconSize: 18 }
                                }
                                RippleButton {
                                    implicitWidth: 26; Layout.fillHeight: true; buttonRadius: 10
                                    colBackground: root.showViewMenu ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : "transparent"
                                    onClicked: root.showViewMenu = !root.showViewMenu
                                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_drop_down"; iconSize: 18 }
                                }
                            }
                        }
                    }

                    // File Area (Grid / List)
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        GridView {
                            id: gridView
                            visible: root.viewMode === "grid"
                            anchors.fill: parent; clip: true; cacheBuffer: 600
                            readonly property int targetCellW: root.gridSize === "small" ? 108 : (root.gridSize === "large" ? 154 : 128)
                            readonly property int cols: Math.max(1, Math.floor(width / targetCellW))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: 108
                            model: root.filteredItems
                            delegate: Item {
                                id: gTile
                                required property int index
                                required property var modelData
                                width: gridView.cellWidth; height: gridView.cellHeight
                                readonly property bool selected: root.isSelected(modelData.path)
                                readonly property var meta: root.fileTypeMeta(modelData)
                                readonly property bool isImg: root.showThumbnails && !modelData.isDir && root.isImageFile(modelData.name)

                                Rectangle {
                                    anchors.fill: parent; anchors.margins: 4; radius: 12
                                    color: gTile.selected ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : (gMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")
                                    border.width: gTile.selected ? 1 : 0; border.color: Qt.alpha(Appearance.colors.colPrimary, 0.65)
                                    ColumnLayout {
                                        anchors.fill: parent; anchors.margins: 8; spacing: 5
                                        Rectangle {
                                            visible: gTile.isImg; Layout.alignment: Qt.AlignHCenter; width: 46; height: 46; radius: 8
                                            color: Appearance.m3colors.m3surfaceContainerLowest; clip: true
                                            Image { anchors.fill: parent; source: gTile.isImg ? ("file://" + modelData.path) : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 96; sourceSize.height: 96 }
                                        }
                                        Item {
                                            visible: !gTile.isImg; Layout.alignment: Qt.AlignHCenter; width: 50; height: 44
                                            MaterialSymbol { anchors.centerIn: parent; text: gTile.meta.icon; iconSize: 38; color: gTile.meta.color }
                                            Rectangle {
                                                visible: !modelData.isDir && root.fileBadgeLabel(modelData).length > 0
                                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                                implicitWidth: gbTxt.implicitWidth + 8; implicitHeight: 15; radius: 5
                                                color: Appearance.m3colors.m3surfaceContainerLowest; border.width: 1; border.color: gTile.meta.color
                                                StyledText { id: gbTxt; anchors.centerIn: parent; text: root.fileBadgeLabel(modelData); font.pixelSize: 9; font.weight: Font.Bold; color: gTile.meta.color }
                                            }
                                        }
                                        StyledText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: modelData.name; elide: Text.ElideMiddle; maximumLineCount: 2; wrapMode: Text.WrapAnywhere; font.pixelSize: Appearance.font.pixelSize.smaller }
                                    }
                                    MouseArea {
                                        id: gMouse; anchors.fill: parent; hoverEnabled: true
                                        onClicked: (m) => { bodyRoot.forceActiveFocus(); root.handleItemClick(modelData, gTile.index, m.modifiers); }
                                        onDoubleClicked: root.handleItemDoubleClick(modelData)
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: root.viewMode === "list"
                            anchors.fill: parent; spacing: 4
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 28; radius: 8; color: Appearance.m3colors.m3surfaceContainerHigh
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 40; anchors.rightMargin: 12; spacing: 12
                                    StyledText { text: "Name"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Size"; Layout.preferredWidth: 80; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Type"; Layout.preferredWidth: 120; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                    StyledText { text: "Modified"; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold; color: Appearance.colors.colSubtext }
                                }
                            }
                            ListView {
                                id: listView
                                Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 2; cacheBuffer: 600
                                model: root.filteredItems
                                delegate: Rectangle {
                                    id: lRow
                                    required property int index
                                    required property var modelData
                                    width: listView.width; height: 38; radius: 8
                                    readonly property bool selected: root.isSelected(modelData.path)
                                    readonly property var meta: root.fileTypeMeta(modelData)
                                    color: selected ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : (lMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHigh : "transparent")
                                    border.width: selected ? 1 : 0; border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 12; spacing: 12
                                        MaterialSymbol { text: lRow.meta.icon; iconSize: 20; color: lRow.meta.color }
                                        StyledText { text: modelData.name; Layout.fillWidth: true; elide: Text.ElideMiddle; font.pixelSize: Appearance.font.pixelSize.small }
                                        StyledText { text: modelData.sizeHuman || "—"; Layout.preferredWidth: 80; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                        StyledText { text: modelData.typeLabel || ""; Layout.preferredWidth: 120; elide: Text.ElideRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                        StyledText { text: modelData.mtimeHuman || ""; Layout.preferredWidth: 110; horizontalAlignment: Text.AlignRight; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                    }
                                    MouseArea {
                                        id: lMouse; anchors.fill: parent; hoverEnabled: true
                                        onClicked: (m) => { bodyRoot.forceActiveFocus(); root.handleItemClick(modelData, lRow.index, m.modifiers); }
                                        onDoubleClicked: root.handleItemDoubleClick(modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Save Filename Bar (Save mode only)
                    Rectangle {
                        visible: root.pickerMode === "save"
                        Layout.fillWidth: true; implicitHeight: 42; radius: 12
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1; border.color: Appearance.colors.colPrimary
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                            StyledText { text: "File name:"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.small }
                            TextInput {
                                Layout.fillWidth: true; color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main; font.pixelSize: Appearance.font.pixelSize.small
                                text: root.saveFileName; onTextChanged: root.saveFileName = text
                                Keys.onReturnPressed: root.confirmSelection()
                            }
                        }
                    }

                    // Bottom Action Bar
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        StyledText {
                            text: root.selectedPaths.length > 0
                                ? `${root.selectedPaths.length} selected`
                                : (root.pickerMode === "dir" ? `Folder: ${root.folderLabel(root.currentPath)}` : `${root.filteredItems.length} items`)
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            Layout.fillWidth: true
                        }
                        RippleButton {
                            implicitWidth: 96; implicitHeight: 36; buttonRadius: 10
                            colBackground: Appearance.m3colors.m3surfaceContainerHigh
                            onClicked: root.finishCancelled()
                            contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" }
                        }
                        RippleButton {
                            implicitWidth: 118; implicitHeight: 36; buttonRadius: 10
                            colBackground: Appearance.colors.colPrimary
                            enabled: root.pickerMode === "save" ? root.saveFileName.trim().length > 0 : (root.pickerMode === "dir" ? !root.isVirtualDir : root.selectedPaths.length > 0)
                            opacity: enabled ? 1.0 : 0.45
                            onClicked: root.confirmSelection()
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: root.pickerMode === "save" ? "Save" : (root.pickerMode === "dir" ? "Select" : "Open")
                                color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold
                            }
                        }
                    }
                }
            }

            // View & Sort Popover
            MouseArea {
                visible: root.showViewMenu; enabled: visible; anchors.fill: parent; hoverEnabled: true; preventStealing: true
                onPressed: (m) => { m.accepted = true; root.showViewMenu = false; }
                onWheel: (w) => w.accepted = true
            }
            Rectangle {
                visible: opacity > 0
                opacity: root.showViewMenu ? 1.0 : 0.0
                scale: root.showViewMenu ? 1.0 : 0.94
                transformOrigin: Item.TopRight
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 52; anchors.rightMargin: 12
                width: 220; implicitHeight: pViewCol.implicitHeight + 12; radius: 14
                color: Appearance.m3colors.m3surfaceContainerHigh; border.width: 1; border.color: Appearance.colors.colLayer0Border
                ColumnLayout {
                    id: pViewCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 } spacing: 2
                    Repeater {
                        model: [
                            { label: "A–Z", key: "name", asc: true },
                            { label: "Z–A", key: "name", asc: false },
                            { label: "Last Modified", key: "mtime", asc: false },
                            { label: "Size", key: "size", asc: false }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            readonly property bool chosen: root.sortBy === modelData.key && root.sortAsc === modelData.asc
                            Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8; colBackground: "transparent"
                            onClicked: { root.sortBy = modelData.key; root.sortAsc = modelData.asc; root.showViewMenu = false; }
                            contentItem: RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                StyledText { text: modelData.label; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                                MaterialSymbol { visible: chosen; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                            }
                        }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: Appearance.colors.colLayer0Border }
                    RippleButton {
                        Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8; colBackground: "transparent"
                        onClicked: { root.showHidden = !root.showHidden; root.loadDir(); root.showViewMenu = false; }
                        contentItem: RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            StyledText { text: "Show Hidden Files"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                            MaterialSymbol { visible: root.showHidden; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                        }
                    }
                    RippleButton {
                        Layout.fillWidth: true; implicitHeight: 32; buttonRadius: 8; colBackground: "transparent"
                        onClicked: { root.showThumbnails = !root.showThumbnails; root.showViewMenu = false; }
                        contentItem: RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            StyledText { text: "Show Thumbnails"; Layout.fillWidth: true; font.pixelSize: Appearance.font.pixelSize.small }
                            MaterialSymbol { visible: root.showThumbnails; text: "check"; iconSize: 16; color: Appearance.colors.colPrimary }
                        }
                    }
                }
            }

            // New Folder Modal
            Rectangle {
                visible: opacity > 0
                opacity: root.showNewFolderModal ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.55)
                MouseArea {
                    enabled: root.showNewFolderModal; anchors.fill: parent; hoverEnabled: true; preventStealing: true
                    onPressed: (m) => m.accepted = true; onWheel: (w) => w.accepted = true
                    onClicked: root.showNewFolderModal = false
                }
                Rectangle {
                    anchors.centerIn: parent; width: 380; implicitHeight: nfCol.implicitHeight + 36; radius: 18
                    color: Appearance.m3colors.m3surfaceContainerHigh; border.width: 1; border.color: Appearance.colors.colLayer0Border
                    MouseArea { anchors.fill: parent; hoverEnabled: true; preventStealing: true; onPressed: (m) => m.accepted = true }
                    ColumnLayout {
                        id: nfCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 } spacing: 12
                        StyledText { text: "New Folder"; font.pixelSize: Appearance.font.pixelSize.large; font.weight: Font.Bold }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 40; radius: 10; color: Appearance.m3colors.m3surfaceContainerLowest; border.width: 1; border.color: Appearance.colors.colPrimary
                            TextInput {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: Text.AlignVCenter
                                text: root.newFolderName; onTextChanged: root.newFolderName = text
                                color: Appearance.colors.colOnLayer0; font.family: Appearance.font.family.main
                                onVisibleChanged: if (visible) { forceActiveFocus(); selectAll(); }
                                onAccepted: nfCreateBtn.clicked()
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Item { Layout.fillWidth: true }
                            RippleButton { implicitHeight: 34; implicitWidth: 84; buttonRadius: 10; colBackground: Appearance.m3colors.m3surfaceContainer; onClicked: root.showNewFolderModal = false; contentItem: StyledText { anchors.centerIn: parent; text: "Cancel" } }
                            RippleButton {
                                id: nfCreateBtn; implicitHeight: 34; implicitWidth: 92; buttonRadius: 10; colBackground: Appearance.colors.colPrimary
                                onClicked: {
                                    const n = root.newFolderName.trim();
                                    if (n) { mkdirProc.folderPath = root.currentPath.replace(/\/$/, "") + "/" + n; mkdirProc.running = false; mkdirProc.running = true; }
                                    root.showNewFolderModal = false;
                                }
                                contentItem: StyledText { anchors.centerIn: parent; text: "Create"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                            }
                        }
                    }
                }
            }
        }
    }
}
