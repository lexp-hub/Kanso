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
    appTitle: "Kanso Logs"
    currentPage: 0

    property var logLines: []
    property string filterText: ""

    function loadLogs(modeIdx) {
        const cmds = [
            ["journalctl", "--user", "-n", "120", "--no-pager"],
            ["journalctl", "-p", "err", "-n", "120", "--no-pager"],
            ["journalctl", "-b", "-n", "120", "--no-pager"],
            ["journalctl", "-k", "-n", "120", "--no-pager"]
        ];
        logProc.running = false;
        logProc.cmd = cmds[modeIdx] || cmds[0];
        logProc.running = true;
    }

    Component.onCompleted: loadLogs(0)
    onCurrentPageChanged: loadLogs(currentPage)

    Process {
        id: logProc
        property var cmd: ["journalctl", "--user", "-n", "120", "--no-pager"]
        command: cmd
        stdout: StdioCollector {
            onStreamFinished: root.logLines = text.trim().split("\n")
        }
    }

    pages: [
        { name: "User Session", icon: "person", component: logViewComp },
        { name: "Errors", icon: "error", component: logViewComp },
        { name: "Current Boot", icon: "power_settings_new", component: logViewComp },
        { name: "Kernel", icon: "memory", component: logViewComp }
    ]

    Component {
        id: logViewComp
        Item {
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 38
                        radius: Appearance.rounding.full
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 6
                            MaterialSymbol { text: "search"; iconSize: 16; color: Appearance.colors.colSubtext }
                            TextInput {
                                Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                onTextChanged: root.filterText = text
                                Text {
                                    anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                    text: "Filter logs..."; color: Appearance.colors.colSubtext; visible: !parent.text
                                }
                            }
                        }
                    }
                    RippleButton {
                        implicitHeight: 38; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.loadLogs(root.currentPage)
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "refresh"; iconSize: 18 }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    ListView {
                        anchors.fill: parent; anchors.margins: 10; clip: true; spacing: 2
                        model: root.logLines.filter(l => !root.filterText || l.toLowerCase().includes(root.filterText.toLowerCase()))
                        delegate: StyledText {
                            required property string modelData
                            width: ListView.view.width
                            text: modelData
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            wrapMode: Text.WrapAnywhere
                            color: modelData.toLowerCase().includes("error") || modelData.toLowerCase().includes("failed")
                                ? Appearance.m3colors.m3error
                                : Appearance.colors.colOnLayer0
                        }
                    }
                }
            }
        }
    }
}
