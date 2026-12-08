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
    showNavRail: true
    width: 920
    height: 600

    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"
    readonly property string pickerMode: Quickshell.env("KANSO_PICKER_MODE") || "open" // open | open_multiple | dir | save
    readonly property string pickerTitle: Quickshell.env("KANSO_PICKER_TITLE") || (pickerMode === "save" ? "Save File" : (pickerMode === "dir" ? "Select Folder" : "Open Files"))
    readonly property string outFile: Quickshell.env("KANSO_PICKER_OUT") || "/tmp/kanso_picker_out.json"
    readonly property string initialDir: {
        const d = Quickshell.env("KANSO_PICKER_DIR") || "";
        return d.length > 0 ? d : homeDir;
    }

    property string currentPath: initialDir
    property string searchQuery: ""
    property bool showHidden: false
    property var items: []
    property var selectedPaths: []
    property string saveFileName: Quickshell.env("KANSO_PICKER_DEFAULT_NAME") || "untitled"
    property bool finished: false
    property var bookmarks: []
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
        let list = root.bookmarks.slice();
        const idx = list.findIndex(b => b.path === root.currentPath);
        if (idx >= 0) {
            list.splice(idx, 1);
        } else {
            const parts = root.currentPath.split("/").filter(Boolean);
            const name = parts.length > 0 ? parts[parts.length - 1] : "/";
            list.push({ name: name, icon: "bookmark", path: root.currentPath });
        }
        root.bookmarks = list;
        saveBookmarksProc.payload = JSON.stringify(list);
        saveBookmarksProc.running = false;
        saveBookmarksProc.running = true;
    }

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

    function navigate(dir) {
        currentPath = dir;
        selectedPaths = [];
        listProc.running = false;
        listProc.running = true;
    }

    function confirmSelection() {
        if (pickerMode === "save") {
            const name = saveFileName.trim();
            if (!name) return;
            const full = currentPath.replace(/\/$/, "") + "/" + name;
            finishWithUris(["file://" + full]);
            return;
        }
        if (pickerMode === "dir") {
            const target = selectedPaths.length > 0 ? selectedPaths[0] : currentPath;
            finishWithUris(["file://" + target]);
            return;
        }
        if (selectedPaths.length > 0) {
            finishWithUris(selectedPaths.map(p => "file://" + p));
        }
    }

    Component.onCompleted: {
        loadBookmarksProc.running = true;
        listProc.running = true;
    }

    Process {
        id: listProc
        command: ["python3", "-c", `
import os, json, sys
p = sys.argv[1]
show_hidden = sys.argv[2] == "1"
out = []
try:
    for entry in os.scandir(p):
        if not show_hidden and entry.name.startswith("."):
            continue
        try:
            st = entry.stat(follow_symlinks=False)
            is_dir = entry.is_dir(follow_symlinks=True)
            out.append({
                "name": entry.name,
                "path": entry.path,
                "isDir": is_dir,
                "size": st.st_size if not is_dir else 0
            })
        except Exception:
            pass
except Exception:
    pass
out.sort(key=lambda x: (not x["isDir"], x["name"].lower()))
print(json.dumps(out))
`, root.currentPath, root.showHidden ? "1" : "0"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.items = JSON.parse(text || "[]"); } catch (e) { root.items = []; }
            }
        }
    }

    function formatSize(b) {
        if (b < 1024) return b + " B";
        if (b < 1048576) return (b / 1024).toFixed(1) + " KB";
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " MB";
        return (b / 1073741824).toFixed(2) + " GB";
    }

    function fileExt(name) {
        const idx = (name || "").lastIndexOf(".");
        return idx > 0 ? name.slice(idx + 1).toLowerCase() : "";
    }

    function fileBadgeLabel(name) {
        const lower = (name || "").toLowerCase();
        if (lower.endsWith(".tar.gz")) return "TAR.GZ";
        if (lower.endsWith(".tar.xz")) return "TAR.XZ";
        if (lower.endsWith(".tar.bz2")) return "TAR.BZ2";
        const ext = fileExt(name).toUpperCase();
        return ext.length > 0 && ext.length <= 6 ? ext : "";
    }

    function fileTypeMeta(name, isDir) {
        if (isDir) return { icon: "folder", color: Appearance.colors.colPrimary };
        const ext = fileExt(name);
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "bmp"].includes(ext)) return { icon: "image", color: "#a3be8c" };
        if (["txt", "md", "log", "cfg", "conf", "ini"].includes(ext)) return { icon: "article", color: "#d8dee9" };
        if (["docx", "doc", "odt", "rtf"].includes(ext)) return { icon: "description", color: "#81a1c1" };
        if (ext === "pdf") return { icon: "picture_as_pdf", color: "#bf616a" };
        if (["xlsx", "xls", "csv", "ods"].includes(ext)) return { icon: "table_chart", color: "#a3be8c" };
        if (["zip", "tar", "gz", "xz", "7z", "rar", "bz2", "tgz", "zst"].includes(ext)) return { icon: "folder_zip", color: "#ebcb8b" };
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(ext)) return { icon: "audio_file", color: "#b48ead" };
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext)) return { icon: "video_file", color: "#d08770" };
        if (["rs", "py", "js", "ts", "qml", "c", "cpp", "h", "html", "css", "json", "sql", "sh", "xml", "yaml", "yml"].includes(ext))
            return { icon: "code", color: "#8fbcbb" };
        if (["desktop", "appimage"].includes(ext)) return { icon: "apps", color: "#88c0d0" };
        return { icon: "draft", color: Appearance.colors.colSubtext };
    }

    pages: [
        { name: "Home", icon: "home", path: homeDir },
        { name: "Desktop", icon: "desktop_windows", path: homeDir + "/Desktop" },
        { name: "Documents", icon: "description", path: homeDir + "/Documents" },
        { name: "Downloads", icon: "download", path: homeDir + "/Downloads" },
        { name: "Pictures", icon: "image", path: homeDir + "/Pictures" },
        { name: "Videos", icon: "movie", path: homeDir + "/Videos" }
    ].concat(root.bookmarks)

    onCurrentPageChanged: {
        if (pages[currentPage] && pages[currentPage].path) {
            navigate(pages[currentPage].path);
        }
    }

    customBody: Component {
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Path & Search bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    implicitWidth: 36; implicitHeight: 36; buttonRadius: 10
                    colBackground: Appearance.m3colors.m3surfaceContainerHigh
                    onClicked: {
                        const parts = root.currentPath.split("/").filter(Boolean);
                        parts.pop();
                        root.navigate("/" + parts.join("/"));
                    }
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "arrow_upward"; iconSize: 18 }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 36
                    radius: 10
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)
                    StyledText {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: root.currentPath
                        font.pixelSize: Appearance.font.pixelSize.small
                        elide: Text.ElideLeft
                        color: Appearance.m3colors.m3onSurface
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 200
                    implicitHeight: 36
                    radius: 10
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    border.width: 1
                    border.color: srchInput.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)
                    TextInput {
                        id: srchInput
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        color: Appearance.m3colors.m3onSurface
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Filter..."
                            color: Appearance.colors.colSubtext
                            visible: !parent.text
                        }
                    }
                }

                RippleButton {
                    implicitWidth: 36; implicitHeight: 36; buttonRadius: 10
                    colBackground: root.isCurrentBookmarked ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : Appearance.m3colors.m3surfaceContainerHigh
                    onClicked: root.toggleBookmark()
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: root.isCurrentBookmarked ? "bookmark" : "bookmark_add"; iconSize: 18; color: root.isCurrentBookmarked ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurface }
                    StyledToolTip { text: root.isCurrentBookmarked ? "Remove Bookmark" : "Bookmark This Folder" }
                }

                RippleButton {
                    implicitWidth: 36; implicitHeight: 36; buttonRadius: 10
                    colBackground: root.showHidden ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : Appearance.m3colors.m3surfaceContainerHigh
                    onClicked: { root.showHidden = !root.showHidden; root.navigate(root.currentPath); }
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "visibility"; iconSize: 18; color: root.showHidden ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurface }
                    StyledToolTip { text: "Show Hidden Files" }
                }
            }

            // File List
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                model: root.items.filter(it => {
                    if (root.pickerMode === "dir" && !it.isDir) return false;
                    const q = root.searchQuery.trim().toLowerCase();
                    return !q || it.name.toLowerCase().includes(q);
                })
                delegate: Rectangle {
                    id: fRow
                    required property var modelData
                    readonly property bool isSel: root.selectedPaths.includes(modelData.path)
                    width: ListView.view.width
                    height: 44
                    radius: 10
                    color: isSel
                        ? Appearance.colors.colPrimaryContainer
                        : (fHover.hovered ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh)
                    border.width: 1
                    border.color: isSel ? Appearance.colors.colPrimary : Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.18)

                    HoverHandler { id: fHover }

                    Rectangle {
                        width: 3
                        height: (fRow.isSel || fHover.hovered) ? 20 : 0
                        radius: 2
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        color: Appearance.colors.colPrimary
                        opacity: (fRow.isSel || fHover.hovered) ? 1 : 0
                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 14
                        spacing: 12
                        readonly property var meta: root.fileTypeMeta(modelData.name, modelData.isDir)
                        readonly property string extLabel: !modelData.isDir ? root.fileBadgeLabel(modelData.name) : ""

                        MaterialSymbol {
                            text: parent.meta.icon
                            iconSize: 20
                            color: fRow.isSel ? Appearance.colors.colOnPrimaryContainer : parent.meta.color
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.name
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: fRow.isSel ? Font.DemiBold : Font.Normal
                            color: fRow.isSel ? Appearance.colors.colOnPrimaryContainer : Appearance.m3colors.m3onSurface
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: parent.extLabel.length > 0
                            implicitWidth: fpExtTxt.implicitWidth + 12
                            implicitHeight: 20
                            radius: 6
                            color: Qt.alpha(parent.meta.color, 0.16)
                            border.width: 1
                            border.color: Qt.alpha(parent.meta.color, 0.45)

                            StyledText {
                                id: fpExtTxt
                                anchors.centerIn: parent
                                text: parent.parent.extLabel
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: parent.parent.meta.color
                            }
                        }

                        StyledText {
                            visible: !modelData.isDir
                            text: root.formatSize(modelData.size)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: fRow.isSel ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: (mouse) => {
                            if (modelData.isDir && root.pickerMode !== "dir") {
                                if (root.pickerMode === "save") return;
                            }
                            if (root.pickerMode === "save" && !modelData.isDir) {
                                root.saveFileName = modelData.name;
                            }
                            if (root.pickerMode === "open_multiple" && (mouse.modifiers & Qt.ControlModifier)) {
                                let arr = root.selectedPaths.slice();
                                const idx = arr.indexOf(modelData.path);
                                if (idx >= 0) arr.splice(idx, 1);
                                else arr.push(modelData.path);
                                root.selectedPaths = arr;
                            } else {
                                root.selectedPaths = [modelData.path];
                            }
                        }
                        onDoubleClicked: {
                            if (modelData.isDir) {
                                root.navigate(modelData.path);
                            } else {
                                root.selectedPaths = [modelData.path];
                                root.confirmSelection();
                            }
                        }
                    }
                }
            }

            // Save filename bar (Save mode only)
            Rectangle {
                visible: root.pickerMode === "save"
                Layout.fillWidth: true
                implicitHeight: 42
                radius: 10
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: 1
                border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.3)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10
                    StyledText { text: "File name:"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.small }
                    TextInput {
                        Layout.fillWidth: true
                        color: Appearance.m3colors.m3onSurface
                        text: root.saveFileName
                        onTextChanged: root.saveFileName = text
                        Keys.onReturnPressed: root.confirmSelection()
                    }
                }
            }

            // Bottom Action Bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Item { Layout.fillWidth: true }
                RippleButtonWithIcon {
                    implicitWidth: 100
                    implicitHeight: 38
                    buttonRadius: 10
                    materialIcon: "close"
                    mainText: "Cancel"
                    onClicked: root.finishCancelled()
                }
                RippleButtonWithIcon {
                    implicitWidth: 112
                    implicitHeight: 38
                    buttonRadius: 10
                    materialIcon: "check"
                    mainText: root.pickerMode === "save" ? "Save" : "Open"
                    colBackground: Appearance.colors.colPrimary
                    onClicked: root.confirmSelection()
                }
            }
        }
    }
}
