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
    appTitle: currentTab && currentTab.path ? `Kanso Documents — ${currentTab.title}` : "Kanso Documents"
    showNavRail: false

    property string initialFile: Quickshell.env("KANSO_DOCS_FILE") || ""
    property var tabs: []
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || { path: "", title: "No document", pages: [], currentPage: 0, zoom: 1.0, rotation: 0 }

    property bool showSidebar: true
    property bool showOpenBar: initialFile === ""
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
        if (tabs.length === 0) {
            showOpenBar = true;
            activeTab = 0;
        } else if (activeTab >= tabs.length) {
            activeTab = tabs.length - 1;
        }
    }

    Component.onCompleted: {
        if (initialFile) openDoc(initialFile);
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
                } else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_W && root.tabs.length > 0) {
                    root.closeTab(root.activeTab);
                    e.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 8

                // Tab bar
                RowLayout {
                    visible: root.tabs.length > 0
                    Layout.fillWidth: true; spacing: 6
                    StyledFlickable {
                        Layout.fillWidth: true; implicitHeight: 34
                        contentWidth: docTabRow.implicitWidth; contentHeight: 34; clip: true
                        RowLayout {
                            id: docTabRow; spacing: 6
                            Repeater {
                                model: root.tabs
                                Rectangle {
                                    required property int index
                                    required property var modelData
                                    implicitHeight: 32; implicitWidth: dtIn.implicitWidth + 18
                                    radius: 16
                                    color: index === root.activeTab ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                    RowLayout {
                                        id: dtIn; anchors.centerIn: parent; spacing: 6
                                        MouseArea {
                                            Layout.preferredWidth: dtLbl.implicitWidth + 6; Layout.preferredHeight: 28
                                            onClicked: root.activeTab = index
                                            StyledText { id: dtLbl; anchors.centerIn: parent; text: modelData.title; color: index === root.activeTab ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface; font.weight: index === root.activeTab ? Font.Bold : Font.Medium }
                                        }
                                        RippleButton {
                                            implicitWidth: 18; implicitHeight: 18; buttonRadius: 9
                                            colBackground: "transparent"
                                            onClicked: root.closeTab(index)
                                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 12 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Toolbar
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: 23
                    color: Appearance.m3colors.m3surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: root.showSidebar ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : "transparent"
                            onClicked: root.showSidebar = !root.showSidebar
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "dock_to_right"; iconSize: 18; color: root.showSidebar ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurface }
                            StyledToolTip { text: "Toggle Thumbnails" }
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: "transparent"
                            enabled: root.currentTab.currentPage > 0
                            onClicked: root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage - 1 })
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 19 }
                        }
                        StyledText {
                            text: root.currentTab.pages.length > 0 ? `Page ${root.currentTab.currentPage + 1} / ${root.currentTab.pages.length}` : "No document"
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.m3colors.m3onSurface
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: "transparent"
                            enabled: root.currentTab.currentPage < root.currentTab.pages.length - 1
                            onClicked: root.updateTab(root.activeTab, { currentPage: root.currentTab.currentPage + 1 })
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 19 }
                        }

                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: "transparent"
                            onClicked: root.updateTab(root.activeTab, { zoom: Math.max(0.5, root.currentTab.zoom - 0.2) })
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "zoom_out"; iconSize: 18 }
                        }
                        StyledText {
                            text: Math.round(root.currentTab.zoom * 100) + "%"
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colPrimary
                            font.weight: Font.DemiBold
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: "transparent"
                            onClicked: root.updateTab(root.activeTab, { zoom: Math.min(3.0, root.currentTab.zoom + 0.2) })
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "zoom_in"; iconSize: 18 }
                        }
                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: "transparent"
                            onClicked: root.updateTab(root.activeTab, { rotation: (root.currentTab.rotation + 90) % 360 })
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "rotate_right"; iconSize: 18 }
                        }

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            implicitWidth: 34; implicitHeight: 34; buttonRadius: 10
                            colBackground: root.showSearchBar ? Qt.alpha(Appearance.colors.colPrimary, 0.22) : "transparent"
                            onClicked: root.showSearchBar = !root.showSearchBar
                            contentItem: MaterialSymbol { anchors.centerIn: parent; text: "search"; iconSize: 18; color: root.showSearchBar ? Appearance.colors.colPrimary : Appearance.m3colors.m3onSurface }
                            StyledToolTip { text: "Search in PDF (Ctrl+F)" }
                        }
                        RippleButtonWithIcon {
                            implicitWidth: 112
                            implicitHeight: 34
                            buttonRadius: 10
                            materialIcon: "folder_open"
                            mainText: "Open PDF"
                            onClicked: root.showOpenBar = !root.showOpenBar
                        }
                    }
                }

                // Open PDF bar
                Rectangle {
                    visible: root.showOpenBar
                    Layout.fillWidth: true; implicitHeight: 40
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        TextInput {
                            id: docInput; Layout.fillWidth: true; color: Appearance.colors.colOnLayer0
                            onAccepted: { root.openDoc(text.trim()); root.showOpenBar = false; }
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Enter PDF path..."; color: Appearance.colors.colSubtext; visible: !parent.text }
                        }
                        RippleButton {
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: { root.openDoc(docInput.text.trim()); root.showOpenBar = false; }
                            contentItem: StyledText { text: "Open"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                        }
                    }
                }

                // Search in PDF bar
                Rectangle {
                    visible: root.showSearchBar && root.currentTab.path !== ""
                    Layout.fillWidth: true; implicitHeight: 40
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        TextInput {
                            Layout.preferredWidth: 220; color: Appearance.colors.colOnLayer0
                            onAccepted: {
                                searchProc.targetPath = root.currentTab.path;
                                searchProc.query = text.trim();
                                searchProc.running = true;
                            }
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Search text & press Enter..."; color: Appearance.colors.colSubtext; visible: !parent.text }
                        }
                        StyledText {
                            text: root.searchHits.length > 0 ? "Matches on pages:" : "No matches"
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        Repeater {
                            model: root.searchHits.slice(0, 8)
                            RippleButton {
                                required property int modelData
                                implicitHeight: 26; buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.m3colors.m3surfaceContainerHighest
                                onClicked: root.updateTab(root.activeTab, { currentPage: modelData })
                                contentItem: StyledText { text: "p." + (modelData + 1); font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }

                // Main Split: Thumbnails Sidebar + Page Viewport
                RowLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10

                    Rectangle {
                        visible: root.showSidebar && root.currentTab.pages.length > 0
                        Layout.fillHeight: true; Layout.preferredWidth: 150
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        ListView {
                            anchors.fill: parent; anchors.margins: 8; clip: true; spacing: 8
                            model: root.currentTab.pages
                            delegate: RippleButton {
                                required property int index
                                required property string modelData
                                width: ListView.view.width; height: 156
                                buttonRadius: Appearance.rounding.small
                                colBackground: index === root.currentTab.currentPage ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : "transparent"
                                onClicked: root.updateTab(root.activeTab, { currentPage: index })
                                contentItem: ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 6; spacing: 4
                                    Image {
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        source: "file://" + modelData
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        sourceSize.width: 140
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: String(index + 1)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: index === root.currentTab.currentPage ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerLowest
                        clip: true

                        StyledText {
                            anchors.centerIn: parent
                            visible: root.currentTab.pages.length === 0
                            text: root.statusText || "Open a PDF document to view"
                            color: Appearance.colors.colSubtext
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
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                width: (docView.width - 24) * root.currentTab.zoom
                                height: (docView.height - 24) * root.currentTab.zoom
                                rotation: root.currentTab.rotation
                            }
                        }
                    }
                }
            }
        }
    }
}
