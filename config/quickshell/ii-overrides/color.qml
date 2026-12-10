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
    appTitle: "Kanso Color Profiles"
    currentPage: 0

    property string devicesInfo: "Loading color devices..."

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
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "palette"
                title: "Active Kanso Adaptive Palette"
                GridLayout {
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 10
                    rowSpacing: 10
                    Repeater {
                        model: [
                            { name: "Primary", col: Appearance.colors.colPrimary },
                            { name: "Secondary", col: Appearance.m3colors.m3secondary },
                            { name: "Tertiary", col: Appearance.m3colors.m3tertiary },
                            { name: "Background", col: Appearance.m3colors.m3background },
                            { name: "Surface Low", col: Appearance.m3colors.m3surfaceContainerLow },
                            { name: "Surface High", col: Appearance.m3colors.m3surfaceContainerHigh },
                            { name: "Error", col: Appearance.m3colors.m3error },
                            { name: "Success", col: Appearance.m3colors.m3success }
                        ]
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; implicitHeight: 68
                            radius: Appearance.rounding.normal
                            color: Appearance.m3colors.m3surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 10; spacing: 10
                                Rectangle {
                                    width: 36; height: 36; radius: Appearance.rounding.small
                                    color: modelData.col
                                }
                                ColumnLayout {
                                    spacing: 2
                                    StyledText { text: modelData.name; font.weight: Font.DemiBold }
                                    StyledText { text: String(modelData.col); color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: devicesComp
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "monitor"
                title: "colord Devices"
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: txt.implicitHeight + 24
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    StyledText {
                        id: txt
                        anchors.fill: parent; anchors.margins: 12
                        text: root.devicesInfo
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }
}
