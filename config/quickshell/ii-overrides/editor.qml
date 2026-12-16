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
    appTitle: currentTab ? `${currentTab.title}${currentTab.dirty ? " •" : ""} — Kanso Text Editor` : "Kanso Text Editor"
    showNavRail: false
    contentPadding: 0

    property string initialFile: Quickshell.env("KANSO_EDITOR_FILE") || ""
    property var tabs: [{ path: "", title: "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1, cursorPos: 0 }]
    property int activeTab: 0
    readonly property var currentTab: tabs[activeTab] || tabs[0]

    property bool showFindBar: false
    property bool wordWrap: true
    property bool showLineNumbers: true
    property int fontSize: 13
    property string findQuery: ""
    property string replaceQuery: ""
    property string statusMsg: "Ready"

    property var _textArea: null
    property bool _syncingText: false

    readonly property int lineCount: Math.max(1, (currentTab.content || "").split("\n").length)
    readonly property int wordCount: {
        const s = (currentTab.content || "").trim();
        return s ? s.split(/\s+/).length : 0;
    }
    readonly property int matchCount: {
        if (!findQuery || !currentTab.content) return 0;
        let count = 0;
        let pos = 0;
        const txt = currentTab.content;
        const step = Math.max(1, findQuery.length);
        while ((pos = txt.indexOf(findQuery, pos)) !== -1) {
            count++;
            pos += step;
        }
        return count;
    }

    onActiveTabChanged: syncFromActiveTab()

    function syncFromActiveTab() {
        if (!_textArea || !currentTab) return;
        _syncingText = true;
        _textArea.text = currentTab.content || "";
        const pos = Math.min(_textArea.text.length, currentTab.cursorPos || 0);
        _textArea.cursorPosition = pos;
        _syncingText = false;
    }

    function updateTab(idx, patch) {
        if (idx < 0 || idx >= tabs.length) return;
        let t = tabs.slice();
        t[idx] = Object.assign({}, t[idx], patch);
        tabs = t;
    }

    function abbreviatedDir(p) {
        if (!p) return "Draft";
        const parts = p.split("/");
        parts.pop();
        const dir = parts.join("/") || "/";
        const home = Quickshell.env("HOME") || "/home/lex";
        if (dir === home) return "~";
        if (dir.startsWith(home + "/")) return "~/" + dir.slice(home.length + 1);
        return dir;
    }

    function newTab() {
        let t = tabs.slice();
        t.push({ path: "", title: "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1, cursorPos: 0 });
        tabs = t;
        activeTab = tabs.length - 1;
        syncFromActiveTab();
        if (_textArea) _textArea.forceActiveFocus();
        statusMsg = "New draft";
    }

    function closeTab(idx) {
        if (tabs.length <= 1) {
            updateTab(0, { path: "", title: "Untitled", content: "", dirty: false, cursorLine: 1, cursorCol: 1, cursorPos: 0 });
            syncFromActiveTab();
            statusMsg = "Cleared";
            return;
        }
        let t = tabs.slice();
        t.splice(idx, 1);
        tabs = t;
        if (activeTab >= tabs.length) activeTab = tabs.length - 1;
        else if (idx < activeTab) activeTab -= 1;
        syncFromActiveTab();
    }

    function loadFile(p) {
        if (!p) return;
        for (let i = 0; i < tabs.length; i++) {
            if (tabs[i].path === p) { activeTab = i; syncFromActiveTab(); return; }
        }
        readProc.running = false;
        readProc.targetPath = p;
        readProc.targetIdx = (currentTab.path === "" && !currentTab.dirty && currentTab.content === "") ? activeTab : -1;
        readProc.running = true;
    }

    function saveFile() {
        if (!currentTab.path) { pickFileSaveAs(); return; }
        saveProc.targetPath = currentTab.path;
        saveProc.targetIdx = activeTab;
        saveProc.payload = currentTab.content;
        saveProc.running = true;
    }

    function findNext(backward) {
        if (!findQuery || !_textArea) return;
        const txt = _textArea.text;
        let hit = -1;
        if (backward) {
            const start = Math.max(0, _textArea.selectionStart - 1);
            hit = _textArea.selectionStart > 0 ? txt.lastIndexOf(findQuery, start) : -1;
            if (hit < 0) hit = txt.lastIndexOf(findQuery);
        } else {
            hit = txt.indexOf(findQuery, _textArea.selectionEnd);
            if (hit < 0) hit = txt.indexOf(findQuery, 0);
        }
        if (hit >= 0) {
            _textArea.select(hit, hit + findQuery.length);
            _textArea.forceActiveFocus();
        }
    }

    function replaceOne() {
        if (!findQuery || !_textArea) return;
        if (_textArea.selectedText === findQuery) {
            const start = _textArea.selectionStart;
            const updated = _textArea.text.slice(0, start) + replaceQuery + _textArea.text.slice(_textArea.selectionEnd);
            _syncingText = true;
            _textArea.text = updated;
            _textArea.cursorPosition = start + replaceQuery.length;
            _syncingText = false;
            updateTab(activeTab, { content: updated, dirty: true, cursorPos: _textArea.cursorPosition });
            findNext(false);
        } else {
            findNext(false);
        }
    }

    function replaceAll() {
        if (!findQuery || !_textArea) return;
        const updated = _textArea.text.split(findQuery).join(replaceQuery);
        if (updated === _textArea.text) return;
        _syncingText = true;
        _textArea.text = updated;
        _syncingText = false;
        updateTab(activeTab, { content: updated, dirty: true, cursorPos: _textArea.cursorPosition });
        statusMsg = "Replaced all matches";
    }

    function detectedSyntax(p) {
        if (!p) return "Plain Text";
        const ext = p.split(".").pop().toLowerCase();
        const map = { rs: "Rust", qml: "QML", py: "Python", js: "JavaScript", ts: "TypeScript", md: "Markdown", json: "JSON", toml: "TOML", yaml: "YAML", yml: "YAML", sh: "Shell", lua: "Lua", html: "HTML", css: "CSS", c: "C", cpp: "C++" };
        return map[ext] || "Plain Text";
    }

    function pickFileOpen() {
        edOpenProc.outPath = "/tmp/kanso-ed-open-" + Date.now() + ".json";
        edOpenProc.running = false;
        edOpenProc.running = true;
    }

    function pickFileSaveAs() {
        edSaveProc.outPath = "/tmp/kanso-ed-save-" + Date.now() + ".json";
        edSaveProc.defaultName = currentTab.title && currentTab.title !== "Untitled" ? currentTab.title : "untitled.txt";
        edSaveProc.running = false;
        edSaveProc.running = true;
    }

    Process {
        id: edOpenProc
        property string outPath: "/tmp/kanso-ed-open.json"
        command: ["bash", "-c", "KANSO_PICKER_MODE=open KANSO_PICKER_TITLE='Open File' KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) root.loadFile(res.uris[0].replace(/^file:\/\//, ""));
                } catch (e) {}
            }
        }
    }

    Process {
        id: edSaveProc
        property string outPath: "/tmp/kanso-ed-save.json"
        property string defaultName: "untitled.txt"
        command: ["bash", "-c", "KANSO_PICKER_MODE=save KANSO_PICKER_TITLE='Save File As' KANSO_PICKER_DEFAULT_NAME=\"$2\" KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath, defaultName]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) {
                        const p = res.uris[0].replace(/^file:\/\//, "");
                        root.updateTab(root.activeTab, { path: p, title: p.split("/").pop() || "Untitled" });
                        root.saveFile();
                    }
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: {
        if (initialFile) loadFile(initialFile);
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
                    root.updateTab(readProc.targetIdx, { path: readProc.targetPath, title: name, content: text, dirty: false, cursorLine: 1, cursorCol: 1, cursorPos: 0 });
                    root.activeTab = readProc.targetIdx;
                } else {
                    let t = root.tabs.slice();
                    t.push({ path: readProc.targetPath, title: name, content: text, dirty: false, cursorLine: 1, cursorCol: 1, cursorPos: 0 });
                    root.tabs = t;
                    root.activeTab = root.tabs.length - 1;
                }
                root.syncFromActiveTab();
                root.statusMsg = "Opened " + name;
                Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "add-recent", readProc.targetPath]);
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
            root.statusMsg = "Saved " + (saveProc.targetPath.split("/").pop() || saveProc.targetPath);
            Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "add-recent", saveProc.targetPath]);
        }
    }

    customBody: Component {
        Item {
            id: bodyRoot
            anchors.fill: parent

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape && root.showFindBar) {
                    root.showFindBar = false;
                    textArea.forceActiveFocus();
                    e.accepted = true;
                } else if (e.modifiers === Qt.ControlModifier) {
                    if (e.key === Qt.Key_T) { root.newTab(); e.accepted = true; }
                    else if (e.key === Qt.Key_W) { root.closeTab(root.activeTab); e.accepted = true; }
                    else if (e.key === Qt.Key_Tab) { root.activeTab = (root.activeTab + 1) % root.tabs.length; e.accepted = true; }
                    else if (e.key === Qt.Key_S) { root.saveFile(); e.accepted = true; }
                    else if (e.key === Qt.Key_O) { root.pickFileOpen(); e.accepted = true; }
                    else if (e.key === Qt.Key_F || e.key === Qt.Key_H) {
                        root.showFindBar = !root.showFindBar;
                        if (root.showFindBar) findInput.forceActiveFocus();
                        else textArea.forceActiveFocus();
                        e.accepted = true;
                    }
                    else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) { root.fontSize = Math.min(28, root.fontSize + 1); e.accepted = true; }
                    else if (e.key === Qt.Key_Minus) { root.fontSize = Math.max(9, root.fontSize - 1); e.accepted = true; }
                    else if (e.key === Qt.Key_0) { root.fontSize = 13; e.accepted = true; }
                } else if (e.modifiers === (Qt.ControlModifier | Qt.ShiftModifier) && e.key === Qt.Key_S) {
                    root.pickFileSaveAs(); e.accepted = true;
                } else if (e.modifiers === Qt.AltModifier && e.key === Qt.Key_Z) {
                    root.wordWrap = !root.wordWrap; e.accepted = true;
                }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // GNOME Text Editor Header Bar
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 54
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12

                    RowLayout {
                        anchors.fill: parent
                        spacing: 8

                        // Left cluster: Open + New
                        RowLayout {
                            spacing: 6
                            Rectangle {
                                implicitWidth: openRow.implicitWidth + 22
                                implicitHeight: 34
                                radius: 10
                                color: openBtnMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: 120 } }
                                RowLayout {
                                    id: openRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol { text: "folder_open"; iconSize: 17; color: Theme.onSurface }
                                    Text {
                                        text: "Open"
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium
                                        color: Theme.onSurface
                                    }
                                }
                                MouseArea {
                                    id: openBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.pickFileOpen()
                                }
                            }
                            KansoIconButton {
                                materialIcon: "add"
                                tooltip: "New Document (Ctrl+T)"
                                onClicked: root.newTab()
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Right cluster: Search + Save + Preferences
                        RowLayout {
                            spacing: 6
                            KansoIconButton {
                                active: root.showFindBar
                                materialIcon: "search"
                                tooltip: "Find & Replace (Ctrl+F)"
                                onClicked: {
                                    root.showFindBar = !root.showFindBar;
                                    if (root.showFindBar) findInput.forceActiveFocus();
                                    else textArea.forceActiveFocus();
                                }
                            }
                            Rectangle {
                                readonly property bool dirtyNow: root.currentTab ? root.currentTab.dirty : false
                                implicitWidth: saveRow.implicitWidth + 22
                                implicitHeight: 34
                                radius: 10
                                color: dirtyNow
                                    ? (saveBtnMouse.containsMouse ? Qt.lighter(Theme.primary, 1.07) : Theme.primary)
                                    : (saveBtnMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                Behavior on color { ColorAnimation { duration: 140 } }
                                RowLayout {
                                    id: saveRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        text: "save"
                                        iconSize: 17
                                        color: parent.parent.dirtyNow ? Theme.onPrimary : Theme.onSurface
                                    }
                                    Text {
                                        text: "Save"
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                                        color: parent.parent.dirtyNow ? Theme.onPrimary : Theme.onSurface
                                    }
                                }
                                MouseArea {
                                    id: saveBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.saveFile()
                                }
                            }
                            KansoIconButton {
                                id: prefsBtn
                                active: prefsPopup.opened
                                materialIcon: "tune"
                                tooltip: "Editor Preferences"
                                onClicked: prefsPopup.opened ? prefsPopup.close() : prefsPopup.open()
                            }
                        }
                    }

                    // Centered document title & path subtitle
                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        width: Math.min(360, parent.width - 340)

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 6
                            Text {
                                text: root.currentTab ? root.currentTab.title : "Untitled"
                                font.family: Theme.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: Theme.onSurface
                                elide: Text.ElideMiddle
                            }
                            Rectangle {
                                visible: root.currentTab ? root.currentTab.dirty : false
                                width: 6; height: 6; radius: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.primary
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.abbreviatedDir(root.currentTab ? root.currentTab.path : "")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.onSurfaceVariant
                            opacity: 0.72
                            elide: Text.ElideMiddle
                        }
                    }
                }

                // Material 3 Preferences Popover
                Popup {
                    id: prefsPopup
                    parent: prefsBtn
                    x: -width + prefsBtn.width
                    y: prefsBtn.height + 6
                    width: 260
                    padding: 12
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                    background: Rectangle {
                        radius: 18
                        color: Theme.surfaceContainerHigh
                        border.width: 0
                    }

                    contentItem: ColumnLayout {
                        spacing: 10

                        // Font size stepper
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Font Size"
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyMedium
                                font.weight: Font.Medium
                                color: Theme.onSurface
                            }
                            KansoIconButton {
                                implicitWidth: 30; implicitHeight: 30
                                tonal: true
                                materialIcon: "remove"
                                enabled: root.fontSize > 9
                                onClicked: root.fontSize = Math.max(9, root.fontSize - 1)
                            }
                            Text {
                                text: root.fontSize + " pt"
                                Layout.preferredWidth: 44
                                horizontalAlignment: Text.AlignHCenter
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyMedium
                                font.weight: Font.DemiBold
                                color: Theme.onSurface
                            }
                            KansoIconButton {
                                implicitWidth: 30; implicitHeight: 30
                                tonal: true
                                materialIcon: "add"
                                enabled: root.fontSize < 28
                                onClicked: root.fontSize = Math.min(28, root.fontSize + 1)
                            }
                        }

                        // Word Wrap toggle
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Word Wrap"
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyMedium
                                font.weight: Font.Medium
                                color: Theme.onSurface
                            }
                            KansoSwitch {
                                checked: root.wordWrap
                                onToggled: (v) => root.wordWrap = v
                            }
                        }

                        // Line Numbers toggle
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Line Numbers"
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyMedium
                                font.weight: Font.Medium
                                color: Theme.onSurface
                            }
                            KansoSwitch {
                                checked: root.showLineNumbers
                                onToggled: (v) => root.showLineNumbers = v
                            }
                        }

                        // Action rows (no hairline divider)
                        Repeater {
                            model: [
                                { icon: "save_as", label: "Save As…", hint: "Ctrl+Shift+S", act: "save_as" },
                                { icon: "tab_new_right", label: "New Tab", hint: "Ctrl+T", act: "new_tab" }
                            ]
                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 36
                                radius: 10
                                color: actMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8; anchors.rightMargin: 8
                                    spacing: 10
                                    MaterialSymbol {
                                        text: modelData.icon
                                        iconSize: 18
                                        color: Theme.onSurfaceVariant
                                    }
                                    Text {
                                        text: modelData.label
                                        Layout.fillWidth: true
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.bodyMedium
                                        color: Theme.onSurface
                                    }
                                    Text {
                                        text: modelData.hint
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.onSurfaceVariant
                                        opacity: 0.7
                                    }
                                }

                                MouseArea {
                                    id: actMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        prefsPopup.close();
                                        if (modelData.act === "save_as") root.pickFileSaveAs();
                                        else root.newTab();
                                    }
                                }
                            }
                        }
                    }
                }

                // Multi-Document Tab Strip (hidden when only 1 tab open)
                Flickable {
                    visible: root.tabs.length > 1
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 8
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
                                implicitWidth: tabIn.implicitWidth + 18
                                radius: 12
                                color: index === root.activeTab ? Theme.secondaryContainer : Theme.surfaceContainerHigh

                                RowLayout {
                                    id: tabIn
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MouseArea {
                                        Layout.preferredWidth: tabLbl.implicitWidth + 4
                                        Layout.preferredHeight: 30
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.activeTab = index
                                        Text {
                                            id: tabLbl
                                            anchors.centerIn: parent
                                            text: modelData.title + (modelData.dirty ? " •" : "")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: index === root.activeTab ? Theme.onSecondaryContainer : Theme.onSurface
                                            font.weight: index === root.activeTab ? Font.DemiBold : Font.Medium
                                        }
                                    }
                                    KansoIconButton {
                                        implicitWidth: 20; implicitHeight: 20
                                        materialIcon: "close"
                                        onClicked: root.closeTab(index)
                                    }
                                }
                            }
                        }
                    }
                }

                // Find & Replace Bar
                Rectangle {
                    visible: root.showFindBar
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 8
                    implicitHeight: 48
                    radius: 16
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: 10
                            color: Theme.surface
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                MaterialSymbol { text: "search"; iconSize: 16; color: Theme.onSurfaceVariant }
                                TextInput {
                                    id: findInput
                                    Layout.fillWidth: true
                                    color: Theme.onSurface
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.bodyMedium
                                    clip: true
                                    onTextChanged: root.findQuery = text
                                    Keys.onReturnPressed: root.findNext(false)
                                    Text {
                                        anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                        text: "Find…"; color: Theme.onSurfaceVariant; opacity: 0.6; font: parent.font
                                        visible: !parent.text
                                    }
                                }
                                Text {
                                    visible: root.findQuery.length > 0
                                    text: root.matchCount === 1 ? "1 match" : `${root.matchCount} matches`
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: root.matchCount > 0 ? Theme.primary : Theme.onSurfaceVariant
                                }
                            }
                        }

                        KansoIconButton {
                            implicitWidth: 30; implicitHeight: 30
                            materialIcon: "keyboard_arrow_up"
                            tooltip: "Previous Match"
                            onClicked: root.findNext(true)
                        }
                        KansoIconButton {
                            implicitWidth: 30; implicitHeight: 30
                            materialIcon: "keyboard_arrow_down"
                            tooltip: "Next Match"
                            onClicked: root.findNext(false)
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 32
                            radius: 10
                            color: Theme.surface
                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                MaterialSymbol { text: "find_replace"; iconSize: 16; color: Theme.onSurfaceVariant }
                                TextInput {
                                    Layout.fillWidth: true
                                    color: Theme.onSurface
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.bodyMedium
                                    clip: true
                                    onTextChanged: root.replaceQuery = text
                                    Keys.onReturnPressed: root.replaceOne()
                                    Text {
                                        anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                        text: "Replace…"; color: Theme.onSurfaceVariant; opacity: 0.6; font: parent.font
                                        visible: !parent.text
                                    }
                                }
                            }
                        }

                        KansoPillButton {
                            text: "Replace"
                            variant: KansoPillButton.Variant.Tonal
                            implicitHeight: 32
                            onClicked: root.replaceOne()
                        }
                        KansoPillButton {
                            text: "All"
                            variant: KansoPillButton.Variant.Tonal
                            implicitHeight: 32
                            onClicked: root.replaceAll()
                        }
                        KansoIconButton {
                            implicitWidth: 30; implicitHeight: 30
                            materialIcon: "close"
                            tooltip: "Close Find (Esc)"
                            onClicked: {
                                root.showFindBar = false;
                                textArea.forceActiveFocus();
                            }
                        }
                    }
                }

                // Calm Nord Slate Document Surface (zero nested dark boxes)
                Rectangle {
                    id: editorCard
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    radius: 18
                    color: Theme.surfaceContainer
                    clip: true

                    readonly property real scrollY: editorScroll.contentItem ? editorScroll.contentItem.contentY : 0
                    readonly property real activeLineY: textArea.cursorRectangle.y - scrollY
                    readonly property real activeLineH: Math.max(fontMetrics.height, textArea.cursorRectangle.height)

                    FontMetrics {
                        id: fontMetrics
                        font.family: Theme.monoFont
                        font.pixelSize: root.fontSize
                    }

                    RowLayout {
                        anchors.fill: parent
                        spacing: 0

                        // Seamless Line-Number Margin (zero extra borders or boxes)
                        Item {
                            visible: root.showLineNumbers
                            Layout.fillHeight: true
                            implicitWidth: 50

                            Rectangle {
                                width: 2
                                height: editorCard.activeLineH
                                x: 0
                                y: editorCard.activeLineY
                                visible: y + height > 0 && y < parent.height
                                color: Theme.primary
                            }

                            Item {
                                anchors.fill: parent
                                clip: true

                                Text {
                                    width: parent.width - 10
                                    y: 14 - editorCard.scrollY
                                    horizontalAlignment: Text.AlignRight
                                    color: Theme.onSurfaceVariant
                                    opacity: 0.45
                                    font.family: Theme.monoFont
                                    font.pixelSize: root.fontSize
                                    text: {
                                        const count = root.lineCount;
                                        let s = "";
                                        for (let i = 1; i <= count; i++) s += i + (i < count ? "\n" : "");
                                        return s;
                                    }
                                }

                                // Active line number in Accent color
                                Rectangle {
                                    x: 4
                                    y: editorCard.activeLineY
                                    width: parent.width - 8
                                    height: editorCard.activeLineH
                                    visible: y + height > 0 && y < parent.height
                                    color: Theme.surfaceContainer
                                    Text {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.currentTab ? root.currentTab.cursorLine : 1
                                        font.family: Theme.monoFont
                                        font.pixelSize: root.fontSize
                                        font.weight: Font.DemiBold
                                        color: Theme.primary
                                    }
                                }
                            }
                        }

                        // Editor Canvas + Unified Active-Line Band
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            // Subtle active-line band using Gray 3 token
                            Rectangle {
                                x: 0
                                y: editorCard.activeLineY
                                width: parent.width
                                height: editorCard.activeLineH
                                visible: y + height > 0 && y < parent.height
                                color: Theme.surfaceContainerHighest
                                opacity: 0.45
                            }

                            // Subtle placeholder when empty
                            Text {
                                x: 16
                                y: 14 - editorCard.scrollY
                                visible: textArea.text.length === 0
                                text: "Start typing, or press Ctrl+O to open a file…"
                                font.family: Theme.monoFont
                                font.pixelSize: root.fontSize
                                color: Theme.onSurfaceVariant
                                opacity: 0.45
                            }

                            ScrollView {
                                id: editorScroll
                                anchors.fill: parent
                                clip: true

                                TextArea {
                                    id: textArea
                                    topPadding: 14
                                    leftPadding: 16
                                    rightPadding: 16
                                    bottomPadding: 20
                                    color: Theme.onSurface
                                    selectionColor: Qt.alpha(Theme.primary, 0.35)
                                    selectedTextColor: Theme.onSurface
                                    font.family: Theme.monoFont
                                    font.pixelSize: root.fontSize
                                    wrapMode: root.wordWrap ? TextEdit.Wrap : TextEdit.NoWrap
                                    background: null
                                    selectByMouse: true

                                    Component.onCompleted: {
                                        root._textArea = textArea;
                                        root.syncFromActiveTab();
                                        textArea.forceActiveFocus();
                                    }

                                    onTextChanged: {
                                        if (root._syncingText) return;
                                        root.updateTab(root.activeTab, { content: text, dirty: true, cursorPos: cursorPosition });
                                    }

                                    onCursorPositionChanged: {
                                        const before = text.substring(0, cursorPosition);
                                        const lines = before.split("\n");
                                        root.updateTab(root.activeTab, {
                                            cursorLine: lines.length,
                                            cursorCol: lines[lines.length - 1].length + 1,
                                            cursorPos: cursorPosition
                                        });
                                    }
                                }
                            }
                        }
                    }
                }

                // Clean Integrated Bottom Status Bar
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16

                    RowLayout {
                        anchors.fill: parent
                        spacing: 12

                        Text {
                            text: `${root.statusMsg}  •  ${root.lineCount} ${root.lineCount === 1 ? "line" : "lines"} · ${root.wordCount} ${root.wordCount === 1 ? "word" : "words"}`
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.onSurfaceVariant
                            opacity: 0.8
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                        }

                        RowLayout {
                            spacing: 12

                            Text {
                                text: `Ln ${root.currentTab.cursorLine}, Col ${root.currentTab.cursorCol}`
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.onSurfaceVariant
                            }

                            Text {
                                text: root.wordWrap ? "Wrap: On" : "Wrap: Off"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: wrapClick.containsMouse ? Theme.onSurface : Theme.onSurfaceVariant
                                MouseArea {
                                    id: wrapClick
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.wordWrap = !root.wordWrap
                                }
                            }

                            Text {
                                text: `${root.fontSize} pt`
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: sizeClick.containsMouse ? Theme.onSurface : Theme.onSurfaceVariant
                                MouseArea {
                                    id: sizeClick
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: prefsPopup.open()
                                }
                            }

                            Text {
                                text: root.detectedSyntax(root.currentTab.path)
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.primary
                            }

                            Text {
                                text: "UTF-8"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.onSurfaceVariant
                                opacity: 0.8
                            }
                        }
                    }
                }
            }
        }
    }
}
