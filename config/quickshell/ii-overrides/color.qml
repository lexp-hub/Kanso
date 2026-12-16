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
    appTitle: "Kanso Color Profiles"
    currentPage: 0

    property string devicesInfo: "Loading color devices..."
    property string copiedName: ""

    Timer {
        id: toastTimer
        interval: 2000
        onTriggered: root.copiedName = ""
    }

    Component.onCompleted: cmProc.running = true

    Process {
        id: cmProc
        command: ["bash", "-c", "command -v colormgr >/dev/null && colormgr get-devices || echo 'colord / colormgr not installed'"]
        stdout: StdioCollector {
            onStreamFinished: root.devicesInfo = text.trim() || "No color devices found."
        }
    }

    pages: [
        { name: "Theme Palette", icon: "palette", component: paletteComp },
        { name: "Display Profiles", icon: "monitor", component: devicesComp }
    ]

    Component {
        id: paletteComp
        Item {
            Flickable {
                anchors.fill: parent
                contentHeight: palCol.implicitHeight + 32
                clip: true
                ColumnLayout {
                    id: palCol
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 32, 820)
                    y: 16
                    spacing: 16

                    KansoPreferenceGroup {
                        title: "Active Kanso HCT Palette"
                        description: "Click any swatch to copy its hex color code to the clipboard."

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 12
                            rowSpacing: 12

                            Repeater {
                                model: [
                                    { name: "Primary", col: Theme.primary },
                                    { name: "Secondary", col: Theme.secondaryContainer },
                                    { name: "Tertiary", col: Theme.tertiary },
                                    { name: "Surface", col: Theme.surface },
                                    { name: "Surface Cont", col: Theme.surfaceContainer },
                                    { name: "Surface High", col: Theme.surfaceContainerHigh },
                                    { name: "Error", col: Theme.error },
                                    { name: "Success", col: Theme.success }
                                ]
                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 74
                                    radius: 16
                                    color: swMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                                    border.width: 1
                                    border.color: Theme.outlineVariant

                                    MouseArea {
                                        id: swMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Quickshell.clipboardText = String(modelData.col);
                                            root.copiedName = `Copied ${modelData.name} (${String(modelData.col)})`;
                                            toastTimer.restart();
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 12
                                        Rectangle {
                                            width: 40; height: 40; radius: 12
                                            color: modelData.col
                                            border.width: 1
                                            border.color: Theme.outlineVariant
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: modelData.name
                                                font.family: Theme.fontFamily; font.weight: Font.DemiBold; font.pixelSize: 13
                                                color: Theme.onSurface; elide: Text.ElideRight; Layout.fillWidth: true
                                            }
                                            Text {
                                                text: String(modelData.col)
                                                color: Theme.onSurfaceVariant
                                                font.pixelSize: 12
                                                font.family: Theme.monoFont
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Floating Toast
            Rectangle {
                visible: root.copiedName !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 24
                implicitWidth: toastLbl.implicitWidth + 28; height: 38; radius: 19
                color: Theme.secondaryContainer
                Text {
                    id: toastLbl; anchors.centerIn: parent
                    text: root.copiedName
                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Medium
                    color: Theme.onSecondaryContainer
                }
            }
        }
    }

    Component {
        id: devicesComp
        Flickable {
            anchors.fill: parent
            contentHeight: devCol.implicitHeight + 32
            clip: true
            ColumnLayout {
                id: devCol
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 32, 820)
                y: 16
                spacing: 16

                KansoPreferenceGroup {
                    title: "colord Display Profiles"
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: txt.implicitHeight + 28
                        radius: 16
                        color: Theme.surface
                        Text {
                            id: txt
                            anchors.fill: parent; anchors.margins: 14
                            text: root.devicesInfo
                            font.family: Theme.monoFont; font.pixelSize: 12
                            color: Theme.onSurface; wrapMode: Text.WrapAnywhere
                        }
                    }
                }
            }
        }
    }
}
