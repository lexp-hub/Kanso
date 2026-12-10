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
    appTitle: currentTab ? `${currentTab.title}${currentTab.dirty ? " •" : ""} — Kanso Editor` : "Kanso Editor"
    showNavRail: false

    property string initialFile: Quickshell.env("KANSO_EDITOR_FILE") || ""
    property var tabs: [{ path: initialFile, title: initialFile ? initialFile.split("/").pop() : "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1 }]
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || tabs[0]

    property bool showOpenBar: false
    property bool showFindBar: false
    property bool wordWrap: true
    property int fontSize: 13
    property string findQuery: ""
    property string replaceQuery: ""
    property string statusMsg: "Ready"
    property var recentFiles: []

    function updateTab(idx, patch) {
        let t = tabs.slice();
        t[idx] = Object.assign({}, t[idx], patch);
        tabs = t;
    }

    function newTab() {
        let t = tabs.slice();
        t.push({ path: "", title: "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1 });
        tabs = t;
        activeTab = tabs.length - 1;
        statusMsg = "New document";
    }

    function closeTab(idx) {
        if (tabs.length <= 1) {
            updateTab(0, { path: "", title: "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1 });
            return;
        }
        let t = tabs.slice();
        t.splice(idx, 1);
        tabs = t;
        if (activeTab >= tabs.length) activeTab = tabs.length - 1;
        else if (idx < activeTab) activeTab -= 1;
    }

    function loadFile(p) {
        if (!p) return;
        for (let i = 0; i < tabs.length; i++) {
            if (tabs[i].path === p) { activeTab = i; return; }
        }
        readProc.running = false;
        readProc.targetPath = p;
        readProc.targetIdx = (currentTab.path === "" && !currentTab.dirty && currentTab.content === "") ? activeTab : -1;
        readProc.running = true;
    }

    function saveFile() {
        if (!currentTab.path) { showOpenBar = true; return; }
        saveProc.targetPath = currentTab.path;
        saveProc.targetIdx = activeTab;
        saveProc.payload = currentTab.content;
        saveProc.running = true;
    }

    Component.onCompleted: {
        recentProc.running = true;
        if (initialFile) loadFile(initialFile);
    }

    Process {
        id: recentProc
        command: ["bash", "-c", "ls -1t \"$HOME\"/*.txt \"$HOME\"/*.md \"$HOME/Desktop\"/* \"$HOME/Documents\"/* 2>/dev/null | head -n 10 || true"]
        stdout: StdioCollector {
            onStreamFinished: root.recentFiles = text.trim().split("\n").filter(s => s.length > 0)
        }
    }

    Process {
        id: readProc
        property string targetPath: ""
        property int targetIdx: -1
        command: ["cat", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const name = readProc.targetPath.split("/").pop() || "Untitled";
                if (readProc.targetIdx >= 0) {
                    root.updateTab(readProc.targetIdx, { path: readProc.targetPath, title: name, content: text, dirty: false });
                    root.activeTab = readProc.targetIdx;
                } else {
                    let t = root.tabs.slice();
                    t.push({ path: readProc.targetPath, title: name, content: text, dirty: false, cursorLine: 1, cursorCol: 1 });
                    root.tabs = t;
                    root.activeTab = root.tabs.length - 1;
                }
                root.statusMsg = "Opened " + readProc.targetPath;
            }
        }
    }

    Process {
        id: saveProc
        property string targetPath: ""
        property int targetIdx: 0
        property string payload: ""
        command: ["python3", "-c", "import sys; open(sys.argv[1],'w').write(sys.argv[2])", targetPath, payload]
        onExited: {
            root.updateTab(saveProc.targetIdx, { dirty: false });
            root.statusMsg = "Saved " + saveProc.targetPath;
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent

            Keys.onPressed: (e) => {
                if (e.modifiers === Qt.ControlModifier) {
                    if (e.key === Qt.Key_T) { root.newTab(); e.accepted = true; }
                    else if (e.key === Qt.Key_W) { root.closeTab(root.activeTab); e.accepted = true; }
                    else if (e.key === Qt.Key_Tab) { root.activeTab = (root.activeTab + 1) % root.tabs.length; e.accepted = true; }
                    else if (e.key === Qt.Key_S) { root.saveFile(); e.accepted = true; }
                    else if (e.key === Qt.Key_O) { root.showOpenBar = !root.showOpenBar; e.accepted = true; }
                    else if (e.key === Qt.Key_F || e.key === Qt.Key_H) { root.showFindBar = !root.showFindBar; e.accepted = true; }
                    else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) { root.fontSize = Math.min(28, root.fontSize + 1); e.accepted = true; }
                    else if (e.key === Qt.Key_Minus) { root.fontSize = Math.max(9, root.fontSize - 1); e.accepted = true; }
                    else if (e.key === Qt.Key_0) { root.fontSize = 13; e.accepted = true; }
                } else if (e.modifiers === Qt.AltModifier && e.key === Qt.Key_Z) {
                    root.wordWrap = !root.wordWrap;
                    e.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 8

                // Top Tab Bar + Main Actions
                RowLayout {
                    Layout.fillWidth: true; spacing: 6

                    StyledFlickable {
                        Layout.fillWidth: true; implicitHeight: 36
                        contentWidth: tabRow.implicitWidth; contentHeight: 36; clip: true
                        RowLayout {
                            id: tabRow; spacing: 6
                            Repeater {
                                model: root.tabs
                                Rectangle {
                                    required property int index
                                    required property var modelData
                                    implicitHeight: 34
                                    implicitWidth: tabIn.implicitWidth + 18
                                    radius: 17
                                    color: index === root.activeTab ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                                    RowLayout {
                                        id: tabIn; anchors.centerIn: parent; spacing: 6
                                        MouseArea {
                                            Layout.preferredWidth: tabLbl.implicitWidth + 6; Layout.preferredHeight: 30
                                            onClicked: root.activeTab = index
                                            StyledText {
                                                id: tabLbl; anchors.centerIn: parent
                                                text: modelData.title + (modelData.dirty ? " •" : "")
                                                color: index === root.activeTab ? Appearance.m3colors.m3onSecondaryContainer : Appearance.m3colors.m3onSurface
                                                font.weight: index === root.activeTab ? Font.Bold : Font.Medium
                                            }
                                        }
                                        RippleButton {
                                            implicitWidth: 20; implicitHeight: 20; buttonRadius: 10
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
                        implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.newTab()
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "add"; iconSize: 18 }
                        StyledToolTip { text: "New Tab (Ctrl+T)" }
                    }
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                        colBackground: root.showOpenBar ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.showOpenBar = !root.showOpenBar
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "folder_open"; iconSize: 18 }
                        StyledToolTip { text: "Open / Save As (Ctrl+O)" }
                    }
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                        colBackground: root.showFindBar ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.showFindBar = !root.showFindBar
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "find_replace"; iconSize: 18 }
                        StyledToolTip { text: "Find & Replace (Ctrl+F)" }
                    }
                    RippleButton {
                        implicitWidth: 34; implicitHeight: 34; buttonRadius: 17
                        colBackground: root.wordWrap ? Appearance.m3colors.m3secondaryContainer : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.wordWrap = !root.wordWrap
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "wrap_text"; iconSize: 18 }
                        StyledToolTip { text: "Word Wrap (Alt+Z)" }
                    }
                    RippleButton {
                        implicitWidth: 74; implicitHeight: 34; buttonRadius: 17
                        colBackground: Appearance.m3colors.m3primaryContainer
                        onClicked: root.saveFile()
                        contentItem: StyledText { anchors.centerIn: parent; text: "Save"; color: Appearance.m3colors.m3onPrimaryContainer; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.small }
                    }
                }

                // Open / Save As Bar
                Rectangle {
                    visible: root.showOpenBar
                    Layout.fillWidth: true; implicitHeight: openCol.implicitHeight + 16
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    ColumnLayout {
                        id: openCol; anchors.fill: parent; anchors.margins: 8; spacing: 6
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            StyledText { text: "File path:"; color: Appearance.colors.colPrimary; font.weight: Font.DemiBold }
                            TextInput {
                                id: pathBox; Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0; font.family: Appearance.font.family.main
                                text: root.currentTab.path
                                onAccepted: { root.loadFile(text.trim()); root.showOpenBar = false; }
                            }
                            RippleButton {
                                implicitHeight: 28; buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.m3colors.m3surfaceContainerHighest
                                onClicked: { root.loadFile(pathBox.text.trim()); root.showOpenBar = false; }
                                contentItem: StyledText { text: "Open"; font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                            RippleButton {
                                implicitHeight: 28; buttonRadius: Appearance.rounding.small
                                colBackground: Appearance.colors.colPrimary
                                onClicked: {
                                    const p = pathBox.text.trim();
                                    if (p) {
                                        root.updateTab(root.activeTab, { path: p, title: p.split("/").pop() });
                                        root.saveFile();
                                    }
                                    root.showOpenBar = false;
                                }
                                contentItem: StyledText { text: "Save As"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                            }
                        }
                        RowLayout {
                            visible: root.recentFiles.length > 0
                            Layout.fillWidth: true; spacing: 6
                            StyledText { text: "Recent:"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller }
                            Repeater {
                                model: root.recentFiles.slice(0, 5)
                                RippleButton {
                                    required property string modelData
                                    implicitHeight: 24; buttonRadius: Appearance.rounding.small
                                    colBackground: Appearance.m3colors.m3surfaceContainerLow
                                    onClicked: { root.loadFile(modelData); root.showOpenBar = false; }
                                    contentItem: StyledText { text: modelData.split("/").pop(); font.pixelSize: Appearance.font.pixelSize.smaller }
                                }
                            }
                        }
                    }
                }

                // Find & Replace Bar
                Rectangle {
                    visible: root.showFindBar
                    Layout.fillWidth: true; implicitHeight: 42
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        MaterialSymbol { text: "search"; iconSize: 16; color: Appearance.colors.colPrimary }
                        TextInput {
                            Layout.fillWidth: true; color: Appearance.colors.colOnLayer0
                            onTextChanged: root.findQuery = text
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Find..."; color: Appearance.colors.colSubtext; visible: !parent.text }
                        }
                        TextInput {
                            Layout.fillWidth: true; color: Appearance.colors.colOnLayer0
                            onTextChanged: root.replaceQuery = text
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Replace with..."; color: Appearance.colors.colSubtext; visible: !parent.text }
                        }
                        RippleButton {
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.m3colors.m3surfaceContainerHighest
                            onClicked: {
                                if (!root.findQuery) return;
                                const idx = textArea.text.indexOf(root.findQuery, textArea.cursorPosition);
                                const hit = idx >= 0 ? idx : textArea.text.indexOf(root.findQuery, 0);
                                if (hit >= 0) {
                                    textArea.select(hit, hit + root.findQuery.length);
                                    textArea.forceActiveFocus();
                                }
                            }
                            contentItem: StyledText { text: "Find Next"; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                        RippleButton {
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: {
                                if (!root.findQuery) return;
                                const updated = textArea.text.split(root.findQuery).join(root.replaceQuery);
                                textArea.text = updated;
                                root.updateTab(root.activeTab, { content: updated, dirty: true });
                            }
                            contentItem: StyledText { text: "Replace All"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                    }
                }

                // Editor Area with Tonal Gutter & Line Numbers
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: 20
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    clip: true

                    RowLayout {
                        anchors.fill: parent; anchors.margins: 8; spacing: 10

                        Rectangle {
                            Layout.fillHeight: true
                            implicitWidth: 46
                            radius: 12
                            color: Appearance.m3colors.m3surfaceContainerLow
                            Flickable {
                                anchors.fill: parent
                                contentY: editorScroll.contentItem ? editorScroll.contentItem.contentY : 0
                                interactive: false
                                clip: true
                                Text {
                                    width: parent.width - 6
                                    horizontalAlignment: Text.AlignRight
                                    color: Appearance.colors.colSubtext
                                    opacity: 0.55
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: root.fontSize
                                    text: {
                                        const count = Math.max(1, (root.currentTab.content || "").split("\n").length);
                                        let s = "";
                                        for (let i = 1; i <= count; i++) s += i + (i < count ? "\n" : "");
                                        return s;
                                    }
                                }
                            }
                        }

                        ScrollView {
                            id: editorScroll
                            Layout.fillWidth: true; Layout.fillHeight: true
                            TextArea {
                                id: textArea
                                text: root.currentTab.content
                                onTextChanged: {
                                    if (text !== root.currentTab.content) {
                                        root.updateTab(root.activeTab, { content: text, dirty: true });
                                    }
                                }
                                onCursorPositionChanged: {
                                    const before = text.substring(0, cursorPosition);
                                    const lines = before.split("\n");
                                    root.updateTab(root.activeTab, { cursorLine: lines.length, cursorCol: lines[lines.length - 1].length + 1 });
                                }
                                color: Appearance.colors.colOnLayer0
                                selectionColor: Qt.alpha(Appearance.colors.colPrimary, 0.35)
                                selectedTextColor: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: root.fontSize
                                wrapMode: root.wordWrap ? TextEdit.Wrap : TextEdit.NoWrap
                                background: null
                                selectByMouse: true
                            }
                        }
                    }
                }

                // Bottom Status Bar
                RowLayout {
                    Layout.fillWidth: true; spacing: 12
                    StyledText { text: root.statusMsg; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.fillWidth: true }
                    StyledText {
                        text: `Ln ${root.currentTab.cursorLine}, Col ${root.currentTab.cursorCol}  •  ${Math.max(1, (root.currentTab.content || "").split("\n").length)} lines  •  ${(root.currentTab.content || "").length} chars  •  UTF-8`
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }
        }
    }
}
