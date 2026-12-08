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
    appTitle: "kansoDE Files"
    showNavRail: true

    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"
    readonly property string startDir: {
        const d = Quickshell.env("KANSO_FILES_DIR") || "";
        return d.length > 0 ? d : homeDir;
    }
    property var tabs: [{ path: startDir, history: [], forward: [], title: folderLabel(startDir) }]
    property int activeTab: 0
    property bool showHidden: false
    property string searchQuery: ""
    property bool editingPath: false
    property var items: []
    property var selectedItem: null
    property var clipboardItem: null // { path, cut }
    property string statusMsg: ""
    property bool showNewFolderBar: false
    property bool showRenameBar: false
    property bool showSmartDrawer: false
    property var bookmarks: []
    property real storagePct: 0
    property string storageLabel: "..."
    property string trashSize: "0 B"
    property string cacheSize: "0 B"
    property int dupCount: 0
    property int looseCount: 0
    property bool showThumbnails: false
    property bool extracting: false
    property string extractArchiveName: ""
    property string extractArchivePath: ""
    property bool deleteArchiveAfter: false
    property real extractProgress: 0.0

    Timer {
        id: extractAnimTimer
        interval: 120
        repeat: true
        running: root.extracting
        onTriggered: {
            if (root.extractProgress < 0.90) {
                root.extractProgress = Math.min(0.90, root.extractProgress + 0.05);
            }
        }
    }

    Process {
        id: extractProc
        property string mode: "--folder"
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-extract", mode, targetPath]
        onExited: (code, status) => {
            root.extractProgress = 1.0;
            root.extracting = false;
            if (code === 0 && root.deleteArchiveAfter && root.extractArchivePath.length > 0) {
                root.runAction(["gio", "trash", root.extractArchivePath]);
                root.statusMsg = "Extracted & moved archive to Trash";
            } else {
                root.statusMsg = code === 0 ? ("Extracted " + root.extractArchiveName) : "Extraction failed";
                root.loadDir();
            }
        }
    }

    function startExtract(item, mode) {
        if (!item) return;
        root.extractArchiveName = item.name;
        root.extractArchivePath = item.path;
        root.extractProgress = 0.08;
        root.extracting = true;
        extractProc.mode = mode;
        extractProc.targetPath = item.path;
        extractProc.running = false;
        extractProc.running = true;
    }

    readonly property string currentPath: (tabs[activeTab] && tabs[activeTab].path) ? tabs[activeTab].path : homeDir
    readonly property bool isCurrentBookmarked: bookmarks.some(b => b.path === currentPath)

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
            root.statusMsg = "Removed bookmark: " + folderLabel(p);
        } else {
            list.push({ name: folderLabel(p), icon: "bookmark", path: p });
            root.statusMsg = "Bookmarked: " + folderLabel(p);
        }
        root.bookmarks = list;
        saveBookmarksProc.payload = JSON.stringify(list);
        saveBookmarksProc.running = false;
        saveBookmarksProc.running = true;
    }

    Process {
        id: storageScanProc
        property string targetDir: root.homeDir
        command: ["python3", "-c", `
import os, subprocess, sys, hashlib
d = sys.argv[1]
home = os.path.expanduser("~")
df = subprocess.check_output(["df", "-BG", "--output=used,size,pcent", "/"], text=True).strip().splitlines()[-1].split()
def du_str(path):
    if not os.path.exists(path): return "0 MB"
    try:
        out = subprocess.check_output(["du", "-sh", path], text=True, stderr=subprocess.DEVNULL).split()[0]
        return out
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
                if sz > 0 and sz in seen_sizes:
                    dups += 1
                else:
                    seen_sizes[sz] = fp
            except Exception: pass

import json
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
    dest_cat = None
    for cat, exts in cats.items():
        if ext in exts:
            dest_cat = cat
            break
    if dest_cat:
        dest_dir = os.path.join(d, dest_cat)
        os.makedirs(dest_dir, exist_ok=True)
        dest_fp = os.path.join(dest_dir, f)
        if not os.path.exists(dest_fp):
            shutil.move(fp, dest_fp)
            moved += 1
print(moved)
`, targetDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = parseInt(text.trim()) || 0;
                root.statusMsg = n > 0 ? ("Smart Organize: moved " + n + " loose file(s) into folders") : "No loose files needed organizing";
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

    function fileTypeMeta(name, isDir) {
        if (isDir) return { icon: "folder", color: Appearance.colors.colPrimary };
        const ext = fileExt(name);
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp"].includes(ext)) return { icon: "image", color: "#a3be8c" };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: "#d8dee9" };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: "#81a1c1" };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: "#bf616a" };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: "#a3be8c" };
        if (["zip", "tar", "gz", "xz", "7z", "rar", "bz2", "tgz"].includes(ext)) return { icon: "folder_zip", color: "#ebcb8b" };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: "#b48ead" };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770" };
        if (["rs", "py", "js", "ts", "qml", "c", "cpp", "h", "html", "css", "json", "sql", "sh", "xml", "yaml", "yml"].includes(ext))
            return { icon: "code", color: "#8fbcbb" };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: "#88c0d0" };
        return { icon: "draft", color: Appearance.colors.colSubtext };
    }

    function isArchiveFile(name) {
        const lower = (name || "").toLowerCase();
        return [".zip", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tbz2", ".tar.zst", ".tar", ".7z", ".rar"]
            .some(ext => lower.endsWith(ext));
    }

    function fileBadgeLabel(name) {
        const lower = (name || "").toLowerCase();
        if (lower.endsWith(".tar.gz")) return "TAR.GZ";
        if (lower.endsWith(".tar.xz")) return "TAR.XZ";
        if (lower.endsWith(".tar.bz2")) return "TAR.BZ2";
        if (lower.endsWith(".tar.zst")) return "TAR.ZST";
        const ext = fileExt(name).toUpperCase();
        return ext.length > 0 && ext.length <= 6 ? ext : "";
    }

    function openFileNative(item) {
        if (item.isDir) { root.openPath(item.path, true); return; }
        const ext = fileExt(item.name);
        if (isArchiveFile(item.name)) {
            root.startExtract(item, "--folder");
        } else if (isImageFile(item.name)) {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-viewer", item.path]);
        } else if (ext === "pdf") {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-docs", item.path]);
        } else if (["txt", "md", "log", "json", "qml", "rs", "py", "sh", "sql", "html", "css", "js", "ts", "cfg", "conf", "ini", "yaml", "yml"].includes(ext)) {
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-editor", item.path]);
        } else {
            Quickshell.execDetached(["xdg-open", item.path]);
        }
    }

    function openPath(newPath, pushHistory) {
        if (!newPath) return;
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
        selectedItem = null;
        loadDir();
    }

    function newTab(path) {
        const p = path || currentPath;
        let t = tabs.slice();
        t.push({ path: p, history: [], forward: [], title: folderLabel(p) });
        tabs = t;
        activeTab = tabs.length - 1;
        loadDir();
    }

    function closeTab(idx) {
        if (tabs.length <= 1) return;
        let t = tabs.slice();
        t.splice(idx, 1);
        tabs = t;
        if (activeTab >= tabs.length) activeTab = tabs.length - 1;
        else if (idx < activeTab) activeTab -= 1;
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
        loadDir();
    }

    Process {
        id: listProc
        property string targetPath: root.homeDir
        property bool includeHidden: false
        command: ["python3", "-c",
            "import os, json, sys\n" +
            "p = sys.argv[1]\n" +
            "hid = sys.argv[2] == '1'\n" +
            "if p == 'trash://':\n" +
            "    p = os.path.expanduser('~/.local/share/Trash/files')\n" +
            "out = []\n" +
            "try:\n" +
            "    for e in sorted(os.scandir(p), key=lambda x: (not x.is_dir(follow_symlinks=False), x.name.lower())):\n" +
            "        if not hid and e.name.startswith('.'): continue\n" +
            "        try:\n" +
            "            st = e.stat(follow_symlinks=False)\n" +
            "            sz = st.st_size\n" +
            "        except Exception:\n" +
            "            sz = 0\n" +
            "        out.append({'name': e.name, 'path': e.path, 'isDir': e.is_dir(follow_symlinks=False), 'size': sz})\n" +
            "except Exception as ex:\n" +
            "    out = [{'error': str(ex)}]\n" +
            "print(json.dumps(out))\n",
            targetPath, includeHidden ? "1" : "0"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim() || "[]");
                    if (parsed.length === 1 && parsed[0].error) {
                        root.statusMsg = "Error: " + parsed[0].error;
                        root.items = [];
                    } else {
                        root.items = parsed;
                        root.statusMsg = `${parsed.length} items`;
                    }
                } catch (e) {
                    root.statusMsg = "Error reading directory";
                    root.items = [];
                }
            }
        }
    }

    Process {
        id: actionProc
        property var cmd: ["true"]
        command: cmd
        onExited: root.loadDir()
    }

    function runAction(cmdArr) {
        actionProc.cmd = cmdArr;
        actionProc.running = true;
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
            anchors.fill: parent

            Keys.onPressed: (event) => {
                if (event.modifiers === Qt.ControlModifier) {
                    if (event.key === Qt.Key_T) { root.newTab(); event.accepted = true; }
                    else if (event.key === Qt.Key_W) { root.closeTab(root.activeTab); event.accepted = true; }
                    else if (event.key === Qt.Key_Tab) {
                        if (root.tabs.length > 1) {
                            root.activeTab = (root.activeTab + 1) % root.tabs.length;
                            root.loadDir();
                        }
                        event.accepted = true;
                    }
                    else if (event.key === Qt.Key_H) { root.showHidden = !root.showHidden; root.loadDir(); event.accepted = true; }
                    else if (event.key === Qt.Key_L) { root.editingPath = true; event.accepted = true; }
                    else if (event.key === Qt.Key_F) { searchField.forceActiveFocus(); event.accepted = true; }
                } else if (event.key === Qt.Key_Delete && root.selectedItem) {
                    root.runAction(["gio", "trash", root.selectedItem.path]);
                    event.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // Tab Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledFlickable {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        contentWidth: tabRow.implicitWidth
                        contentHeight: 36
                        clip: true

                        RowLayout {
                            id: tabRow
                            spacing: 6
                            Repeater {
                                model: root.tabs
                                Rectangle {
                                    required property int index
                                    required property var modelData
                                    implicitHeight: 34
                                    implicitWidth: tabInner.implicitWidth + 16
                                    radius: Appearance.rounding.normal
                                    color: index === root.activeTab
                                        ? Appearance.m3colors.m3surfaceContainerHighest
                                        : Appearance.m3colors.m3surfaceContainerHigh
                                    border.width: index === root.activeTab ? 1 : 0
                                    border.color: Appearance.colors.colPrimary

                                    Behavior on color {
                                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                    }

                                    RowLayout {
                                        id: tabInner
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MouseArea {
                                            Layout.preferredWidth: tabTitleLbl.implicitWidth + 8
                                            Layout.preferredHeight: 30
                                            onClicked: { root.activeTab = index; root.loadDir(); }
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
                                            implicitWidth: 20
                                            implicitHeight: 20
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
                        implicitWidth: 34
                        implicitHeight: 34
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.newTab()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "add"; iconSize: 18 }
                        StyledToolTip { text: "New Tab (Ctrl+T)" }
                    }
                }

                // Navigation + Pathbar + Actions
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.goBack()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_back"; iconSize: 18 }
                    }
                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.goForward()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_forward"; iconSize: 18 }
                    }

                    // Breadcrumb / Editable path
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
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
                                        implicitHeight: 28
                                        implicitWidth: crumbTxt.implicitWidth + 14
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
                                }
                                Keys.onEscapePressed: root.editingPath = false
                            }

                            RippleButton {
                                implicitWidth: 28; implicitHeight: 28
                                buttonRadius: Appearance.rounding.small
                                colBackground: "transparent"
                                onClicked: {
                                    root.editingPath = !root.editingPath;
                                    if (root.editingPath) pathInput.forceActiveFocus();
                                }
                                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "edit"; iconSize: 15 }
                            }
                        }
                    }

                    // Search
                    Rectangle {
                        Layout.preferredWidth: 200
                        implicitHeight: 38
                        radius: Appearance.rounding.full
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6
                            MaterialSymbol { text: "search"; iconSize: 16; color: Appearance.colors.colSubtext }
                            TextInput {
                                id: searchField
                                Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.small
                                onTextChanged: root.searchQuery = text
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Filter..."
                                    color: Appearance.colors.colSubtext
                                    font: parent.font
                                    visible: !parent.text
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.showHidden ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: { root.showHidden = !root.showHidden; root.loadDir(); }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "visibility"; iconSize: 18 }
                        StyledToolTip { text: "Hidden Files (Ctrl+H)" }
                    }

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.showNewFolderBar = !root.showNewFolderBar
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "create_new_folder"; iconSize: 18 }
                        StyledToolTip { text: "New Folder" }
                    }

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.isCurrentBookmarked ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.toggleBookmark()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.isCurrentBookmarked ? "bookmark_added" : "bookmark_add"; iconSize: 18; color: root.isCurrentBookmarked ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0 }
                        StyledToolTip { text: root.isCurrentBookmarked ? "Remove Bookmark" : "Bookmark This Folder" }
                    }

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: root.showSmartDrawer ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            root.showSmartDrawer = !root.showSmartDrawer;
                            if (root.showSmartDrawer) root.refreshStorage();
                        }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "auto_awesome"; iconSize: 18; color: root.showSmartDrawer ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0 }
                        StyledToolTip { text: "Smart Organizer & Storage Cleaner" }
                    }

                    RippleButton {
                        implicitWidth: 36; implicitHeight: 36
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: Quickshell.execDetached(["ghostty", `--working-directory=${root.currentPath}`])
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "terminal"; iconSize: 18 }
                        StyledToolTip { text: "Open in Ghostty" }
                    }
                }

                // New Folder inline bar
                Rectangle {
                    visible: root.showNewFolderBar
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        StyledText { text: "New folder:"; color: Appearance.colors.colPrimary; font.weight: Font.DemiBold }
                        TextInput {
                            id: newFolderInput
                            Layout.fillWidth: true
                            color: Appearance.colors.colOnLayer0
                            font.family: Appearance.font.family.main
                            onAccepted: {
                                const name = text.trim();
                                if (name) root.runAction(["mkdir", "-p", `${root.currentPath}/${name}`]);
                                text = "";
                                root.showNewFolderBar = false;
                            }
                        }
                        RippleButton {
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: newFolderInput.accepted()
                            contentItem: StyledText { text: "Create"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                        }
                    }
                }

                // Windows 7-style Archive Extraction Progress Card
                Rectangle {
                    visible: root.extracting
                    Layout.fillWidth: true
                    implicitHeight: extCardCol.implicitHeight + 20
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                    ColumnLayout {
                        id: extCardCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; leftMargin: 14; rightMargin: 14 }
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            MaterialSymbol { text: "folder_zip"; iconSize: 20; color: "#ebcb8b" }
                            StyledText {
                                Layout.fillWidth: true
                                text: "Extracting " + root.extractArchiveName + "..."
                                font.weight: Font.DemiBold
                                elide: Text.ElideMiddle
                            }
                            StyledText {
                                text: Math.round(root.extractProgress * 100) + "%"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Bold
                                color: Appearance.colors.colPrimary
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 7
                            radius: 4
                            color: Appearance.m3colors.m3surfaceContainerLowest
                            Rectangle {
                                width: parent.width * root.extractProgress
                                height: parent.height
                                radius: 4
                                color: Appearance.colors.colPrimary
                                Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            }
                        }

                        ConfigSwitch {
                            buttonIcon: "delete"
                            text: "Delete archive after extraction"
                            checked: root.deleteArchiveAfter
                            onClicked: root.deleteArchiveAfter = !root.deleteArchiveAfter
                        }
                    }
                }

                // Selection Action Bar
                Rectangle {
                    visible: root.selectedItem !== null || root.clipboardItem !== null
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        StyledText {
                            text: root.selectedItem ? root.selectedItem.name : (root.clipboardItem ? `Clipboard: ${root.clipboardItem.path}` : "")
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            color: Appearance.colors.colPrimary
                        }
                        RippleButton {
                            visible: root.selectedItem && root.selectedItem.isDir
                            implicitWidth: 96; implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.newTab(root.selectedItem.path)
                            contentItem: StyledText { anchors.centerIn: parent; text: "Open in Tab"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItem && !root.selectedItem.isDir && root.isArchiveFile(root.selectedItem.name)
                            implicitWidth: 96; implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: root.startExtract(root.selectedItem, "--here")
                            contentItem: StyledText { anchors.centerIn: parent; text: "Extract Here"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItem && !root.selectedItem.isDir && root.isArchiveFile(root.selectedItem.name)
                            implicitWidth: 112; implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.startExtract(root.selectedItem, "--folder")
                            contentItem: StyledText { anchors.centerIn: parent; text: "Extract Folder"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItem !== null
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.clipboardItem = { path: root.selectedItem.path, cut: false }
                            contentItem: StyledText { text: "Copy"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItem !== null
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: root.clipboardItem = { path: root.selectedItem.path, cut: true }
                            contentItem: StyledText { text: "Cut"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.clipboardItem !== null
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: {
                                const cb = root.clipboardItem;
                                if (cb.cut) {
                                    root.runAction(["mv", cb.path, root.currentPath]);
                                    root.clipboardItem = null;
                                } else {
                                    root.runAction(["cp", "-r", cb.path, root.currentPath]);
                                }
                            }
                            contentItem: StyledText { text: "Paste"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            visible: root.selectedItem !== null
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3errorContainer
                            onClicked: root.runAction(["gio", "trash", root.selectedItem.path])
                            contentItem: StyledText { text: "Trash"; color: Appearance.m3colors.m3onErrorContainer; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                    }
                }

                // File List / Grid + Optional Smart Tools & Storage Cleaner Drawer
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    GridView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: 130
                        cellHeight: 108
                        model: root.items.filter(it => {
                            const q = root.searchQuery.trim().toLowerCase();
                            return !q || it.name.toLowerCase().includes(q);
                        })
                        delegate: RippleButton {
                            required property var modelData
                            width: 122
                            height: 100
                            buttonRadius: Appearance.rounding.normal
                            colBackground: (root.selectedItem && root.selectedItem.path === modelData.path)
                                ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                : "transparent"
                            onClicked: {
                                if (root.selectedItem && root.selectedItem.path === modelData.path) {
                                    root.openFileNative(modelData);
                                } else {
                                    root.selectedItem = modelData;
                                }
                            }
                            contentItem: ColumnLayout {
                                id: tileCol
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6
                                readonly property bool isImg: root.showThumbnails && !modelData.isDir && root.isImageFile(modelData.name)
                                readonly property var meta: root.fileTypeMeta(modelData.name, modelData.isDir)

                                Rectangle {
                                    visible: tileCol.isImg
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 46; height: 46
                                    radius: Appearance.rounding.small
                                    color: Appearance.m3colors.m3surfaceContainerLowest
                                    clip: true
                                    Image {
                                        anchors.fill: parent
                                        source: tileCol.isImg ? ("file://" + modelData.path) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize.width: 96
                                        sourceSize.height: 96
                                    }
                                }

                                Item {
                                    visible: !tileCol.isImg
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 48; height: 44

                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: tileCol.meta.icon
                                        iconSize: 38
                                        color: tileCol.meta.color
                                    }

                                    Rectangle {
                                        visible: !modelData.isDir && root.fileBadgeLabel(modelData.name).length > 0
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        implicitWidth: extBadgeTxt.implicitWidth + 8
                                        implicitHeight: 15
                                        radius: 5
                                        color: Appearance.m3colors.m3surfaceContainerLowest
                                        border.width: 1
                                        border.color: tileCol.meta.color

                                        StyledText {
                                            id: extBadgeTxt
                                            anchors.centerIn: parent
                                            text: root.fileBadgeLabel(modelData.name)
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: tileCol.meta.color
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
                        }
                    }

                    // Collapsible Smart Organizer & Android-style Storage Drawer
                    Rectangle {
                        visible: root.showSmartDrawer
                        Layout.preferredWidth: root.showSmartDrawer ? 320 : 0
                        Layout.fillHeight: true
                        radius: 18
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1
                        border.color: Appearance.colors.colLayer0Border
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 14

                            // Header
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    width: 32; height: 32; radius: 10
                                    color: Qt.alpha(Appearance.colors.colPrimary, 0.16)
                                    MaterialSymbol { anchors.centerIn: parent; text: "cleaning_services"; iconSize: 17; color: Appearance.colors.colPrimary }
                                }
                                StyledText { text: "Storage & Smart"; font.pixelSize: Appearance.font.pixelSize.normal; font.weight: Font.Bold; Layout.fillWidth: true }
                                Rectangle {
                                    width: 28; height: 28; radius: 14
                                    color: closeDrawerMouse.containsMouse ? Appearance.m3colors.m3surfaceContainerHighest : "transparent"
                                    MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 16; color: Appearance.colors.colSubtext }
                                    MouseArea { id: closeDrawerMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showSmartDrawer = false }
                                }
                            }

                            // Android-style Storage Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: storageCardCol.implicitHeight + 24
                                radius: 14
                                color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: storageCardCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                    spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        StyledText { text: "System Storage"; font.weight: Font.DemiBold; font.pixelSize: Appearance.font.pixelSize.small }
                                        Item { Layout.fillWidth: true }
                                        StyledText { text: Math.round(root.storagePct * 100) + "%"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colPrimary }
                                    }
                                    // Segmented bar
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 10
                                        radius: 5
                                        color: Appearance.m3colors.m3surfaceContainerLowest
                                        clip: true
                                        Row {
                                            anchors.fill: parent
                                            spacing: 2
                                            Rectangle {
                                                width: Math.max(8, parent.width * Math.min(0.95, root.storagePct))
                                                height: parent.height
                                                radius: 5
                                                color: root.storagePct > 0.85 ? "#bf616a" : Appearance.colors.colPrimary
                                            }
                                            Rectangle {
                                                width: 14
                                                height: parent.height
                                                radius: 5
                                                color: "#ebcb8b"
                                                visible: root.trashSize !== "0" && root.trashSize !== "0 B" && root.trashSize !== "0 MB"
                                            }
                                        }
                                    }
                                    StyledText {
                                        text: root.storageLabel + " used"
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }

                            // Cleanable items
                            Repeater {
                                model: [
                                    { title: "Trash", sub: root.trashSize, icon: "delete_outline", btnText: "Empty", btnBg: "#bf616a", btnFg: "#eceff4", act: "trash" },
                                    { title: "Thumbnail Cache", sub: root.cacheSize, icon: "cached", btnText: "Clean", btnBg: "#4c566a", btnFg: "#eceff4", act: "cache" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 54
                                    radius: 12
                                    color: Appearance.m3colors.m3surfaceContainer
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 10
                                        MaterialSymbol { text: modelData.icon; iconSize: 20; color: Appearance.colors.colSubtext }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            StyledText { text: modelData.title; font.pixelSize: Appearance.font.pixelSize.small; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                            StyledText { text: modelData.sub; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext; Layout.fillWidth: true }
                                        }
                                        Rectangle {
                                            implicitWidth: 70
                                            implicitHeight: 30
                                            radius: 15
                                            color: modelData.btnBg
                                            opacity: cleanBtnMouse.containsMouse ? 0.88 : 1.0
                                            StyledText {
                                                anchors.centerIn: parent
                                                text: modelData.btnText
                                                color: modelData.btnFg
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.Bold
                                            }
                                            MouseArea {
                                                id: cleanBtnMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (modelData.act === "trash") root.runAction(["gio", "trash", "--empty"]);
                                                    else root.runAction(["sh", "-c", "rm -rf ~/.cache/thumbnails/*"]);
                                                    root.refreshStorage();
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Folder stats chips
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 34; radius: 10
                                    color: Appearance.m3colors.m3surfaceContainer
                                    StyledText { anchors.centerIn: parent; text: "Duplicates: " + root.dupCount; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 34; radius: 10
                                    color: Appearance.m3colors.m3surfaceContainer
                                    StyledText { anchors.centerIn: parent; text: "Loose files: " + root.looseCount; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext }
                                }
                            }

                            // Smart Folder Organizer Card
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: orgCardCol.implicitHeight + 24
                                radius: 14
                                color: Appearance.m3colors.m3surfaceContainer
                                ColumnLayout {
                                    id: orgCardCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                    spacing: 10
                                    RowLayout {
                                        spacing: 8
                                        MaterialSymbol { text: "auto_awesome"; iconSize: 18; color: Appearance.colors.colPrimary }
                                        StyledText { text: "Smart Organizer"; font.weight: Font.Bold; Layout.fillWidth: true }
                                    }
                                    StyledText {
                                        text: "Group loose files here into Documents, Images, Videos, Audio, Archives & Code."
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        radius: 19
                                        color: orgMouse.pressed ? "#73aabb" : (orgMouse.containsMouse ? "#9dd0de" : Appearance.colors.colPrimary)
                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 8
                                            MaterialSymbol { text: "auto_awesome"; iconSize: 17; color: "#2e3440" }
                                            StyledText { text: "Organize Loose Files"; color: "#2e3440"; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small }
                                        }
                                        MouseArea {
                                            id: orgMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                smartOrgProc.targetDir = root.currentPath;
                                                smartOrgProc.running = false;
                                                smartOrgProc.running = true;
                                            }
                                        }
                                    }
                                }
                            }

                            ConfigSwitch {
                                buttonIcon: "image"
                                text: "Show Image Thumbnails"
                                checked: root.showThumbnails
                                onClicked: root.showThumbnails = !root.showThumbnails
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // Status bar
                StyledText {
                    text: `${root.statusMsg}  •  Double-click to open  •  Ctrl+T new tab  •  Ctrl+W close tab`
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
        }
    }
}
