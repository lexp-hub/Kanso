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
    appTitle: "Kanso Logs"
    currentPage: 0

    property var logLines: []
    property string filterText: ""
    property int expandedIdx: -1
    property string toastMsg: ""

    property string reportText: "Collecting diagnostics..."
    property var reportSections: []

    readonly property var filteredLogs: logLines.filter(l => !filterText || l.toLowerCase().includes(filterText.toLowerCase()))

    Timer {
        id: toastTimer
        interval: 2400
        onTriggered: root.toastMsg = ""
    }

    function showToast(msg) {
        toastMsg = msg;
        toastTimer.restart();
    }

    function severityOf(line) {
        const l = line.toLowerCase();
        if (l.includes("error") || l.includes("failed") || l.includes("fatal") || l.includes("crit")) return "ERROR";
        if (l.includes("warn") || l.includes("deprecated")) return "WARN";
        return "INFO";
    }

    function parseReportSections(raw) {
        const markers = ["=== SYSTEM ===", "=== HYPRLAND ===", "=== RECENT ERRORS ==="];
        let out = [];
        for (let i = 0; i < markers.length; i++) {
            const start = raw.indexOf(markers[i]);
            if (start < 0) continue;
            const bodyStart = start + markers[i].length;
            let end = raw.length;
            for (let j = i + 1; j < markers.length; j++) {
                const nxt = raw.indexOf(markers[j], bodyStart);
                if (nxt >= 0) { end = nxt; break; }
            }
            const title = markers[i].replace(/===/g, "").trim();
            const content = raw.slice(bodyStart, end).trim() || "No data";
            out.push({ title: title, content: content });
        }
        if (out.length === 0) out.push({ title: "DIAGNOSTICS", content: raw });
        reportSections = out;
    }

    function loadLogs(modeIdx) {
        if (modeIdx === 4) {
            repProc.running = false;
            repProc.running = true;
            return;
        }
        const cmds = [
            ["journalctl", "--user", "-n", "120", "--no-pager"],
            ["journalctl", "-p", "err", "-n", "120", "--no-pager"],
            ["journalctl", "-b", "-n", "120", "--no-pager"],
            ["journalctl", "-k", "-n", "120", "--no-pager"]
        ];
        root.expandedIdx = -1;
        logProc.running = false;
        logProc.cmd = cmds[modeIdx] || cmds[0];
        logProc.running = true;
    }

    function exportLogs() {
        exportProc.payload = root.filteredLogs.join("\n");
        exportProc.running = false;
        exportProc.running = true;
    }

    Component.onCompleted: {
        loadLogs(0);
        repProc.running = true;
    }
    onCurrentPageChanged: loadLogs(currentPage)

    Process {
        id: logProc
        property var cmd: ["journalctl", "--user", "-n", "120", "--no-pager"]
        command: cmd
        stdout: StdioCollector {
            onStreamFinished: root.logLines = text.trim() ? text.trim().split("\n") : []
        }
    }

    Process {
        id: repProc
        command: ["bash", "-c", "echo '=== SYSTEM ==='; uname -a; echo ''; echo '=== HYPRLAND ==='; hyprctl version 2>/dev/null | head -n 4; echo ''; echo '=== RECENT ERRORS ==='; journalctl -p err -n 30 --no-pager 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.reportText = text.trim();
                root.parseReportSections(root.reportText);
            }
        }
    }

    Process {
        id: exportProc
        property string payload: ""
        command: ["python3", "-c", "import os,sys,time; p=os.path.expanduser(f'~/kanso-logs-{int(time.time())}.txt'); open(p,'w').write(sys.argv[1]); print(p)", payload]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p) root.showToast("Exported to " + p);
            }
        }
    }

    pages: [
        { name: "User Session", icon: "person", component: logViewComp },
        { name: "Errors", icon: "error", component: logViewComp },
        { name: "Current Boot", icon: "power_settings_new", component: logViewComp },
        { name: "Kernel", icon: "memory", component: logViewComp },
        { name: "System Report", icon: "bug_report", component: reportViewComp }
    ]

    Component {
        id: logViewComp
        Item {
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: 20
                        color: Theme.surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                            MaterialSymbol { text: "search"; iconSize: 18; color: Theme.onSurfaceVariant }
                            TextInput {
                                Layout.fillWidth: true; color: Theme.onSurface
                                font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; clip: true
                                onTextChanged: { root.filterText = text; root.expandedIdx = -1; }
                                Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Filter logs..."; color: Theme.onSurfaceVariant; font: parent.font; visible: !parent.text }
                            }
                        }
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Tonal
                        text: "Refresh"
                        materialIcon: "refresh"
                        onClicked: root.loadLogs(root.currentPage)
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Tonal
                        text: "Copy"
                        materialIcon: "content_copy"
                        onClicked: {
                            Quickshell.clipboardText = root.filteredLogs.join("\n");
                            root.showToast(`Copied ${root.filteredLogs.length} lines`);
                        }
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Filled
                        text: "Export"
                        materialIcon: "download"
                        onClicked: root.exportLogs()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.radiusCard
                    color: Theme.surfaceContainer

                    KansoStatusPage {
                        visible: root.filteredLogs.length === 0
                        anchors.fill: parent
                        iconName: "article"
                        title: "No log entries"
                        description: "No journal entries match the current filter."
                    }

                    ListView {
                        visible: root.filteredLogs.length > 0
                        anchors.fill: parent
                        anchors.margins: 10
                        clip: true
                        spacing: 4
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        model: root.filteredLogs

                        delegate: Rectangle {
                            required property string modelData
                            required property int index
                            readonly property string sev: root.severityOf(modelData)
                            readonly property bool expanded: root.expandedIdx === index
                            width: ListView.view.width
                            implicitHeight: expanded ? Math.max(46, logTxt.implicitHeight + 18) : 36
                            radius: 10
                            color: expanded ? Theme.surfaceContainerHighest : (hov.hovered ? Theme.surfaceContainerHighest : "transparent")

                            HoverHandler { id: hov }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.expandedIdx = expanded ? -1 : index
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10

                                Rectangle {
                                    Layout.alignment: expanded ? Qt.AlignTop : Qt.AlignVCenter
                                    Layout.topMargin: expanded ? 8 : 0
                                    implicitWidth: 54; implicitHeight: 20; radius: 10
                                    color: sev === "ERROR" ? Theme.errorContainer
                                        : (sev === "WARN" ? Theme.tertiaryContainer : Theme.secondaryContainer)
                                    Text {
                                        anchors.centerIn: parent
                                        text: sev
                                        font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.Bold
                                        color: sev === "ERROR" ? Theme.onErrorContainer
                                            : (sev === "WARN" ? Theme.onTertiaryContainer : Theme.onSecondaryContainer)
                                    }
                                }

                                Text {
                                    id: logTxt
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: modelData
                                    font.family: Theme.monoFont
                                    font.pixelSize: 12
                                    maximumLineCount: expanded ? 999 : 1
                                    elide: expanded ? Text.ElideNone : Text.ElideRight
                                    wrapMode: expanded ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                                    color: sev === "ERROR" ? Theme.error : Theme.onSurface
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: root.toastMsg !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 24
                implicitWidth: tLbl.implicitWidth + 28; height: 38; radius: 19
                color: Theme.secondaryContainer
                Text { id: tLbl; anchors.centerIn: parent; text: root.toastMsg; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.onSecondaryContainer }
            }
        }
    }

    // Integrated System Diagnostics Report View
    Component {
        id: reportViewComp
        Item {
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        text: "System Diagnostics & Recent Errors"
                        font.family: Theme.fontFamily; font.pixelSize: Theme.titleMedium; font.weight: Font.Bold
                        color: Theme.onSurface; Layout.fillWidth: true
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Tonal
                        text: "Refresh"
                        materialIcon: "refresh"
                        onClicked: { repProc.running = false; repProc.running = true; }
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Filled
                        text: "Copy Report"
                        materialIcon: "content_copy"
                        onClicked: {
                            Quickshell.clipboardText = root.reportText;
                            root.showToast("Diagnostics report copied to clipboard");
                        }
                    }
                }

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentHeight: secCol.implicitHeight + 12
                    clip: true
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: secCol
                        width: parent.width
                        spacing: 12

                        Repeater {
                            model: root.reportSections
                            Rectangle {
                                id: secCard
                                required property var modelData
                                property bool expanded: true
                                Layout.fillWidth: true
                                implicitHeight: cCol.implicitHeight + 24
                                radius: Theme.radiusCard
                                color: Theme.surfaceContainerHigh

                                ColumnLayout {
                                    id: cCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        radius: 12
                                        color: secHdrMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.06) : "transparent"
                                        MouseArea {
                                            id: secHdrMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: secCard.expanded = !secCard.expanded
                                        }
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                            Text {
                                                text: secCard.modelData.title
                                                font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: 13
                                                color: Theme.primary; Layout.fillWidth: true
                                            }
                                            MaterialSymbol {
                                                text: secCard.expanded ? "expand_less" : "expand_more"
                                                iconSize: 20; color: Theme.onSurfaceVariant
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: secCard.expanded
                                        Layout.fillWidth: true
                                        implicitHeight: sTxt.implicitHeight + 20
                                        radius: 14
                                        color: Theme.surface
                                        Text {
                                            id: sTxt
                                            anchors.fill: parent; anchors.margins: 12
                                            text: secCard.modelData.content
                                            font.family: Theme.monoFont; font.pixelSize: 12
                                            color: Theme.onSurface; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: root.toastMsg !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 24
                implicitWidth: rToastLbl.implicitWidth + 28; height: 38; radius: 19
                color: Theme.secondaryContainer
                Text { id: rToastLbl; anchors.centerIn: parent; text: root.toastMsg; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium; color: Theme.onSecondaryContainer }
            }
        }
    }
}
