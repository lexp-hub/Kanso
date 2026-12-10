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
    appTitle: "Kanso Problem Reporting"
    currentPage: 0

    property string reportText: "Collecting diagnostics..."
    property bool copied: false

    Component.onCompleted: repProc.running = true

    Process {
        id: repProc
        command: ["bash", "-c", "echo '=== SYSTEM ==='; uname -a; echo ''; echo '=== HYPRLAND ==='; hyprctl version 2>/dev/null | head -n 4; echo ''; echo '=== RECENT ERRORS ==='; journalctl -p err -n 30 --no-pager 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: root.reportText = text.trim()
        }
    }

    pages: [
        { name: "Diagnostics", icon: "bug_report", component: repComp }
    ]

    Component {
        id: repComp
        Item {
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    StyledText { text: "System Diagnostics & Recent Errors"; font.weight: Font.Bold; Layout.fillWidth: true }
                    RippleButton {
                        implicitHeight: 34; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.colors.colPrimary
                        onClicked: {
                            Quickshell.clipboardText = root.reportText;
                            root.copied = true;
                        }
                        contentItem: StyledText { text: root.copied ? "Copied!" : "Copy Report"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    StyledFlickable {
                        anchors.fill: parent; anchors.margins: 12; clip: true
                        contentHeight: rTxt.implicitHeight
                        StyledText {
                            id: rTxt
                            width: parent.width
                            text: root.reportText
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                }
            }
        }
    }
}
