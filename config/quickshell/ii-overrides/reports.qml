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
    appTitle: "Kanso Problem Reporting"
    currentPage: 0

    property string reportText: "Collecting diagnostics..."
    property var sections: []
    property bool copied: false

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.copied = false
    }

    function parseSections(raw) {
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
        sections = out;
    }

    Component.onCompleted: repProc.running = true

    Process {
        id: repProc
        command: ["bash", "-c", "echo '=== SYSTEM ==='; uname -a; echo ''; echo '=== HYPRLAND ==='; hyprctl version 2>/dev/null | head -n 4; echo ''; echo '=== RECENT ERRORS ==='; journalctl -p err -n 30 --no-pager 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.reportText = text.trim();
                root.parseSections(root.reportText);
            }
        }
    }

    pages: [
        { name: "Diagnostics", icon: "bug_report", component: repComp }
    ]

    Component {
        id: repComp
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
                        onClicked: { root.copied = false; repProc.running = true; }
                    }
                    KansoPillButton {
                        variant: KansoPillButton.Variant.Filled
                        text: root.copied ? "Copied!" : "Copy Report"
                        materialIcon: root.copied ? "check" : "content_copy"
                        onClicked: {
                            Quickshell.clipboardText = root.reportText;
                            root.copied = true;
                            toastTimer.restart();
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
                            model: root.sections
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
                visible: root.copied
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 24
                implicitWidth: rToast.implicitWidth + 28; height: 38; radius: 19
                color: Theme.secondaryContainer
                Text {
                    id: rToast; anchors.centerIn: parent
                    text: "Diagnostics report copied to clipboard"
                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium
                    color: Theme.onSecondaryContainer
                }
            }
        }
    }
}
