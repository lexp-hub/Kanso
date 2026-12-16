//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: currentTab && currentTab.path ? `${currentTab.title} — Kanso Documents` : "Kanso Documents"
    showNavRail: false

    property string initialFile: Quickshell.env("KANSO_DOCS_FILE") || ""
    property var tabs: []
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || { path: "", title: "No document", pages: [], currentPage: 0, zoom: 1.0, rotation: 0 }

    property bool showSidebar: true
    property bool showSearchBar: false
    property string searchQuery: ""
    property var searchHits: []
    property string statusText: ""

    function updateTab(idx, patch) {
        let t = tabs.slice();
        t[idx] = Object.assign({}, t[idx], patch);
        tabs = t;
    }

    function openDoc(p) {
        if (!p) return;
        for (let i = 0; i < tabs.length; i++) {
            if (tabs[i].path === p) { activeTab = i; return; }
        }
        const title = p.split("/").pop() || "Document";
        let t = tabs.slice();
        t.push({ path: p, title: title, pages: [], currentPage: 0, zoom: 1.0, rotation: 0 });
        tabs = t;
        const newIdx = tabs.length - 1;
        activeTab = newIdx;
        Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "add-recent", p]);
        statusText = "Rendering PDF...";
        renderProc.running = false;
        renderProc.targetPath = p;
        renderProc.targetIdx = newIdx;
        renderProc.outDir = `/tmp/kanso-docs-${newIdx}-${Date.now()}`;
        renderProc.running = true;
    }

    function closeTab(idx) {
        let t = tabs.slice();
        t.splice(idx, 1);
        tabs = t;
        if (tabs.length === 0) activeTab = 0;
        else if (activeTab >= tabs.length) activeTab = tabs.length - 1;
    }

    function pickPdf() {
        pdfPickerProc.outPath = "/tmp/kanso-docs-pick-" + Date.now() + ".json";
        pdfPickerProc.running = false;
        pdfPickerProc.running = true;
    }

    Component.onCompleted: {
        if (initialFile) openDoc(initialFile);
    }

    Process {
        id: pdfPickerProc
        property string outPath: "/tmp/kanso-docs-pick.json"
        command: ["bash", "-c", "KANSO_PICKER_MODE=open KANSO_PICKER_TITLE='Open PDF Document' KANSO_PICKER_FILTERS='[{\"label\":\"PDF Documents\",\"patterns\":[\"*.pdf\"]},{\"label\":\"All Files\",\"patterns\":[\"*\"]}]' KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) {
                        root.openDoc(res.uris[0].replace(/^file:\/\//, ""));
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: renderProc
        property string targetPath: ""
        property int targetIdx: 0
        property string outDir: "/tmp/kanso-docs-0"
        command: ["bash", "-c", "mkdir -p \"$2\" && pdftoppm -png -r 150 \"$1\" \"$2/p\" && ls -1 \"$2\"/p-*.png | sort -V", "sh", targetPath, outDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const imgs = text.trim().split("\n").filter(s => s.length > 0);
                if (renderProc.targetIdx < root.tabs.length) {
                    root.updateTab(renderProc.targetIdx, { pages: imgs });
                }
                root.statusText = imgs.length > 0 ? `${imgs.length} pages` : "Unable to render document";
            }
        }
    }

    Process {
        id: searchProc
        property string targetPath: ""
        property string query: ""
        command: ["python3", "-c",
            "import subprocess, sys, json\n" +
            "p, q = sys.argv[1], sys.argv[2].lower()\n" +
            "txt = subprocess.check_output(['pdftotext', p, '-'], stderr=subprocess.DEVNULL).decode('utf-8','ignore')\n" +
            "pages = txt.split('\\x0c')\n" +
            "hits = [i for i, pg in enumerate(pages) if q in pg.lower()]\n" +
            "print(json.dumps(hits[:30]))\n",
            targetPath, query
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.searchHits = JSON.parse(text.trim() || "[]"); }
                catch (e) { root.searchHits = []; }
            }
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Left || e.key === Qt.Key_PageUp) {
                    if (root.currentTab.currentPage > 0) root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage - 1 });
                    e.accepted = true;
                } else if (e.key === Qt.Key_Right || e.key === Qt.Key_PageDown) {
                    if (root.currentTab.currentPage < root.currentTab.pages.length - 1) root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage + 1 });
                    e.accepted = true;
                } else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_F) {
                    root.showSearchBar = !root.showSearchBar;
                    e.accepted = true;
                } else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_O) {
                    root.pickPdf();
                    e.accepted = true;
                } else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_W && root.tabs.length > 0) {
                    root.closeTab(root.activeTab);
                    e.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 12; spacing: 8

                // Tab bar
                Flickable {
                    visible: root.tabs.length > 0
                    Layout.fillWidth: true; implicitHeight: 36
                    contentWidth: docTabRow.implicitWidth; contentHeight: 36; clip: true
                    RowLayout {
                        id: docTabRow; spacing: 6
                        Repeater {
                            model: root.tabs
                            Rectangle {
                                required property int index
                                required property var modelData
                                implicitHeight: 32; implicitWidth: dtIn.implicitWidth + 18; radius: 16
                                color: index === root.activeTab ? Theme.secondaryContainer : Theme.surfaceContainerHigh
                                RowLayout {
                                    id: dtIn; anchors.centerIn: parent; spacing: 6
                                    MouseArea {
                                        Layout.preferredWidth: dtLbl.implicitWidth + 6; Layout.preferredHeight: 28
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.activeTab = index
                                        Text {
                                            id: dtLbl; anchors.centerIn: parent; text: modelData.title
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

                // Toolbar (GNOME Papers style)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 48
                    radius: 24
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6

                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "dock_to_right"
                            active: root.showSidebar
                            tooltip: "Toggle Thumbnails"
                            onClicked: root.showSidebar = !root.showSidebar
                        }
                        KansoPillButton {
                            text: "Open"
                            materialIcon: "folder_open"
                            variant: KansoPillButton.Variant.Tonal
                            onClicked: root.pickPdf()
                        }

                        Item { Layout.fillWidth: true }

                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "chevron_left"
                            enabled: root.currentTab.currentPage > 0
                            onClicked: root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage - 1 })
                        }
                        Text {
                            text: root.currentTab.pages.length > 0 ? `${root.currentTab.currentPage + 1} / ${root.currentTab.pages.length}` : "— / —"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; font.weight: Font.DemiBold
                            color: Theme.onSurface
                        }
                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "chevron_right"
                            enabled: root.currentTab.currentPage < root.currentTab.pages.length - 1
                            onClicked: root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage + 1 })
                        }

                        Item { Layout.fillWidth: true }

                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "zoom_out"
                            onClicked: root.updateTab(root.activeTab, { zoom: Math.max(0.5, root.currentTab.zoom - 0.2) })
                        }
                        Text {
                            text: Math.round(root.currentTab.zoom * 100) + "%"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; font.weight: Font.DemiBold
                            color: Theme.primary
                        }
                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "zoom_in"
                            onClicked: root.updateTab(root.activeTab, { zoom: Math.min(3.0, root.currentTab.zoom + 0.2) })
                        }
                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "rotate_right"
                            onClicked: root.updateTab(root.activeTab, { rotation: (root.currentTab.rotation + 90) % 360 })
                        }
                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "search"
                            active: root.showSearchBar
                            tooltip: "Search in PDF (Ctrl+F)"
                            onClicked: root.showSearchBar = !root.showSearchBar
                        }
                    }
                }

                // Search Bar
                Rectangle {
                    visible: root.showSearchBar && root.currentTab.path !== ""
                    Layout.fillWidth: true; implicitHeight: 44
                    radius: 22; color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 12; spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 18; color: Theme.primary }
                        TextInput {
                            Layout.preferredWidth: 220; color: Theme.onSurface
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; clip: true
                            onAccepted: {
                                searchProc.targetPath = root.currentTab.path;
                                searchProc.query = text.trim();
                                searchProc.running = true;
                            }
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Search text & press Enter..."; color: Theme.onSurfaceVariant; font: parent.font; visible: !parent.text }
                        }
                        Text {
                            text: root.searchHits.length > 0 ? "Matches:" : "No matches"
                            font.family: Theme.fontFamily; color: Theme.onSurfaceVariant; font.pixelSize: 12
                        }
                        Repeater {
                            model: root.searchHits.slice(0, 8)
                            KansoPillButton {
                                required property int modelData
                                implicitHeight: 28
                                text: "p." + (modelData + 1)
                                variant: KansoPillButton.Variant.Tonal
                                onClicked: root.updateTab(root.activeTab, { currentPage: modelData })
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }

                // Split: Thumbnails Sidebar + Page Viewport
                RowLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10

                    Rectangle {
                        visible: root.showSidebar && root.currentTab.pages.length > 0
                        Layout.fillHeight: true; Layout.preferredWidth: 160
                        radius: 20; color: Theme.surfaceContainerHigh
                        ListView {
                            anchors.fill: parent; anchors.margins: 8; clip: true; spacing: 8
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            model: root.currentTab.pages
                            delegate: Rectangle {
                                required property int index
                                required property string modelData
                                readonly property bool isCur: index === root.currentTab.currentPage
                                width: ListView.view.width; height: 158; radius: 12
                                color: isCur ? Theme.secondaryContainer : "transparent"
                                border.width: isCur ? 1.5 : 0; border.color: Theme.primary
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.updateTab(root.activeTab, { currentPage: index }) }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 6; spacing: 4
                                    Image {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        source: "file://" + modelData
                                        fillMode: Image.PreserveAspectFit; asynchronous: true; sourceSize.width: 140
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: String(index + 1)
                                        font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: isCur ? Font.Bold : Font.Normal
                                        color: isCur ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        radius: 20; color: Theme.surfaceContainer; clip: true

                        KansoStatusPage {
                            visible: root.currentTab.pages.length === 0
                            anchors.fill: parent
                            iconName: "picture_as_pdf"
                            title: root.statusText === "Rendering PDF..." ? "Rendering PDF..." : "No document open"
                            description: "Open a PDF document to read, search text, zoom, and browse page thumbnails."
                            actionText: root.statusText === "Rendering PDF..." ? "" : "Open PDF..."
                            actionIcon: "folder_open"
                            onActionTriggered: root.pickPdf()
                        }

                        Flickable {
                            id: docView
                            anchors.fill: parent
                            contentWidth: Math.max(width, pageImg.width)
                            contentHeight: Math.max(height, pageImg.height)
                            clip: true
                            Image {
                                id: pageImg
                                anchors.centerIn: parent
                                source: root.currentTab.pages[root.currentTab.currentPage] ? ("file://" + root.currentTab.pages[root.currentTab.currentPage]) : ""
                                fillMode: Image.PreserveAspectFit; smooth: true
                                width: Math.max(10, (docView.width - 24) * root.currentTab.zoom)
                                height: Math.max(10, (docView.height - 24) * root.currentTab.zoom)
                                rotation: root.currentTab.rotation
                            }
                        }
                    }
                }
            }
        }
    }
}
