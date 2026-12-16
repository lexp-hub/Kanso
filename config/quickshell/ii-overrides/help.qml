//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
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

    component ShortcutGroup: KansoPreferenceGroup {
        id: grp
        property var rows: []
        Repeater {
            model: grp.rows
            delegate: KansoActionRow {
                required property var modelData
                implicitHeight: 54
                title: modelData[1]
                Rectangle {
                    implicitWidth: Math.max(120, keyLbl.implicitWidth + 22)
                    implicitHeight: 30
                    radius: 15
                    color: Theme.secondaryContainer
                    Text {
                        id: keyLbl
                        anchors.centerIn: parent
                        text: modelData[0]
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.onSecondaryContainer
                    }
                }
            }
        }
    }

    Component {
        id: shortcutsComp
        Flickable {
            anchors.fill: parent
            contentHeight: scCol.implicitHeight + 32
            clip: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: scCol
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 48, 760)
                y: 16
                spacing: 20

                ShortcutGroup {
                    title: "Window Management"
                    rows: [
                        ["Super + Q", "Close active window"],
                        ["Super + F", "Toggle fullscreen"],
                        ["Super + V", "Toggle floating window"],
                        ["Super + 1..9", "Switch virtual desktop"],
                        ["Super (1x / 2x)", "Overview workspaces / Search bar"]
                    ]
                }

                ShortcutGroup {
                    title: "Kanso Suite"
                    rows: [
                        ["Super + Return", "Open Terminal (Ghostty)"],
                        ["Super + E", "Open Kanso Files"],
                        ["Super + Space / R", "Open App Launcher"],
                        ["Super + I", "Open Kanso Settings"]
                    ]
                }

                ShortcutGroup {
                    title: "File Navigation"
                    rows: [
                        ["Ctrl + T / W", "New tab / Close tab"],
                        ["Ctrl + A", "Select all items"],
                        ["Ctrl + F", "Filter current directory"],
                        ["Ctrl + C / X / V", "Copy / Cut / Paste files"]
                    ]
                }

                ShortcutGroup {
                    title: "Text & Documents"
                    rows: [
                        ["Ctrl + O / S", "Open / Save via Portal"],
                        ["Ctrl + + / -", "Zoom in / out"],
                        ["Alt + Z", "Toggle word wrap"]
                    ]
                }
            }
        }
    }

    Component {
        id: appsComp
        Flickable {
            anchors.fill: parent
            contentHeight: apCol.implicitHeight + 32
            clip: true
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: apCol
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 48, 760)
                y: 16
                spacing: 20

                KansoPreferenceGroup {
                    title: "Native Kanso DE Apps"
                    Repeater {
                        model: [
                            { name: "Kanso Settings", desc: "System, personalization, displays, network, tablet", icon: "settings", bin: "/home/lex/.local/bin/kanso-settings-ui" },
                            { name: "Kanso Files", desc: "Material You file manager with tabs, multi-file DnD and Portal", icon: "folder", bin: "/home/lex/.local/bin/kanso-files" },
                            { name: "Kanso System Monitor", desc: "Live CPU, Memory, Network graphs & sortable process manager", icon: "monitoring", bin: "/home/lex/.local/bin/kanso-monitor" },
                            { name: "Kanso Boxes", desc: "Libvirt virtual machines & Podman containers", icon: "dns", bin: "/home/lex/.local/bin/kanso-boxes" },
                            { name: "Kanso Logs", desc: "Systemd journal viewer with severity badges & export", icon: "article", bin: "/home/lex/.local/bin/kanso-logs" },
                            { name: "Kanso Disks", desc: "Drives, interactive partition map & udisks2 mount management", icon: "hard_drive", bin: "/home/lex/.local/bin/kanso-disks" }
                        ]
                        delegate: KansoActionRow {
                            required property var modelData
                            clickable: true; showChevron: true
                            iconName: modelData.icon
                            title: modelData.name
                            subtitle: modelData.desc
                            onClicked: Quickshell.execDetached([modelData.bin])
                        }
                    }
                }
            }
        }
    }
}
