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
    appTitle: "Kanso Disks & Storage"
    currentPage: 0

    property var drives: []
    property string statusMsg: ""

    Component.onCompleted: diskProc.running = true

    Process {
        id: diskProc
        command: ["lsblk", "-J", "-o", "NAME,SIZE,MODEL,FSTYPE,FSUSED,FSAVAIL,FSUSE%,MOUNTPOINT,TYPE"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.drives = (data.blockdevices || []).filter(d => d.type === "disk");
                } catch (e) {
                    root.drives = [];
                }
            }
        }
    }

    Process {
        id: mountProc
        property var cmd: ["true"]
        command: cmd
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim()) root.statusMsg = text.trim();
                diskProc.running = true;
            }
        }
    }

    pages: [
        { name: "Drives & Partitions", icon: "storage", component: drivesComp }
    ]

    Component {
        id: drivesComp
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "storage"
                title: "Drives & Storage Management"

                RowLayout {
                    Layout.fillWidth: true
                    RippleButtonWithIcon {
                        buttonRadius: Appearance.rounding.full
                        materialIcon: "refresh"
                        mainText: "Refresh"
                        onClicked: diskProc.running = true
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.statusMsg
                        color: Appearance.colors.colPrimary
                        elide: Text.ElideRight
                    }
                }

                Repeater {
                    model: root.drives
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: col.implicitHeight + 28
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        ColumnLayout {
                            id: col
                            anchors.fill: parent; anchors.margins: 14; spacing: 10
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                MaterialSymbol { text: "hard_drive"; iconSize: 22; color: Appearance.colors.colPrimary }
                                StyledText { text: `${modelData.model || "Disk"}  (/dev/${modelData.name})`; font.weight: Font.Bold; Layout.fillWidth: true }
                                StyledText { text: modelData.size || ""; color: Appearance.colors.colPrimary; font.weight: Font.Bold }
                            }
                            Repeater {
                                model: modelData.children || []
                                Rectangle {
                                    id: partCard
                                    required property var modelData
                                    readonly property bool mounted: Boolean(modelData.mountpoint)
                                    readonly property real usePct: (parseFloat((modelData["fsuse%"] || "0").replace("%", "")) || 0) / 100.0
                                    Layout.fillWidth: true
                                    implicitHeight: partCol.implicitHeight + 16
                                    radius: Appearance.rounding.small
                                    color: Appearance.m3colors.m3surfaceContainerLow
                                    ColumnLayout {
                                        id: partCol
                                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                                        spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 10
                                            StyledText { text: `/dev/${partCard.modelData.name}`; font.weight: Font.DemiBold; Layout.preferredWidth: 115 }
                                            StyledText { text: partCard.modelData.fstype || "unformatted"; color: Appearance.colors.colSubtext; Layout.preferredWidth: 85 }
                                            StyledText { text: partCard.modelData.mountpoint || "Not mounted"; color: partCard.mounted ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext; Layout.fillWidth: true; elide: Text.ElideMiddle }
                                            StyledText { text: (partCard.modelData.fsused ? `${partCard.modelData.fsused} / ` : "") + (partCard.modelData.size || ""); color: Appearance.colors.colPrimary }

                                            RippleButton {
                                                visible: partCard.mounted
                                                implicitWidth: 68; implicitHeight: 28; buttonRadius: 14
                                                colBackground: Appearance.m3colors.m3surfaceContainerHighest
                                                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-files", partCard.modelData.mountpoint])
                                                contentItem: StyledText { text: "Open"; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.DemiBold }
                                            }
                                            RippleButton {
                                                visible: Boolean(partCard.modelData.fstype) && partCard.modelData.fstype !== "swap" && partCard.modelData.mountpoint !== "/"
                                                implicitWidth: 82; implicitHeight: 28; buttonRadius: 14
                                                colBackground: partCard.mounted ? "#4c566a" : Appearance.colors.colPrimary
                                                onClicked: {
                                                    const dev = "/dev/" + partCard.modelData.name;
                                                    mountProc.cmd = ["udisksctl", partCard.mounted ? "unmount" : "mount", "-b", dev];
                                                    mountProc.running = false;
                                                    mountProc.running = true;
                                                }
                                                contentItem: StyledText {
                                                    text: partCard.mounted ? "Unmount" : "Mount"
                                                    color: partCard.mounted ? "#eceff4" : "#2e3440"
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }
                                        Rectangle {
                                            visible: partCard.mounted && partCard.usePct > 0
                                            Layout.fillWidth: true; height: 6; radius: 3
                                            color: Appearance.m3colors.m3surfaceContainerHighest
                                            Rectangle {
                                                width: Math.max(6, parent.width * Math.min(1, partCard.usePct))
                                                height: parent.height; radius: 3
                                                color: partCard.usePct > 0.88 ? "#bf616a" : Appearance.colors.colPrimary
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
