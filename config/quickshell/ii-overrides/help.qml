//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Help"
    currentPage: 0

    pages: [
        { name: "Shortcuts", icon: "keyboard", component: shortcutsComp },
        { name: "Applications", icon: "apps", component: appsComp }
    ]

    Component {
        id: shortcutsComp
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "keyboard"
                title: "Hyprland & Kanso Shortcuts"
                Repeater {
                    model: [
                        ["Super + Return", "Open Terminal (Ghostty)"],
                        ["Super + E", "Open Kanso Files"],
                        ["Super + Space / R", "Open App Launcher"],
                        ["Super + Q", "Close active window"],
                        ["Super + F", "Toggle fullscreen"],
                        ["Super + V", "Toggle floating"],
                        ["Super + 1..9", "Switch workspace"],
                        ["Ctrl + T / W (in Files)", "New tab / Close tab"]
                    ]
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: 46
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                            StyledText { text: modelData[0]; color: Appearance.colors.colPrimary; font.weight: Font.Bold; Layout.preferredWidth: 220 }
                            StyledText { text: modelData[1]; Layout.fillWidth: true }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: appsComp
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "apps"
                title: "Native Kanso DE Apps"
                Repeater {
                    model: [
                        ["Kanso Settings", "System, appearance, bar, displays, network, tablet"],
                        ["Kanso Files", "File manager with tabs, breadcrumbs and Ghostty integration"],
                        ["Kanso System Monitor", "Live CPU, Memory, Network graphs & process manager"],
                        ["Kanso Boxes", "Libvirt VMs & Podman containers"],
                        ["Kanso Logs", "Systemd journal viewer"],
                        ["Kanso Disks", "Drives & partitions inspector"]
                    ]
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: 52
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 2
                            StyledText { text: modelData[0]; font.weight: Font.Bold; color: Appearance.colors.colPrimary }
                            StyledText { text: modelData[1]; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller }
                        }
                    }
                }
            }
        }
    }
}
