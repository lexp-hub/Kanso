import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

Flickable {
    id: root
    anchors.fill: parent
    contentHeight: contentCol.implicitHeight + 48
    clip: true
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Position & Style")
            description: Translation.tr("Control topbar placement, autohide, and corner geometry.")

            KansoActionRow {
                iconName: "toast"
                title: Translation.tr("Bar Position")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Top"), value: 0 },
                        { displayName: Translation.tr("Bottom"), value: 1 },
                        { displayName: Translation.tr("Left"), value: 2 },
                        { displayName: Translation.tr("Right"), value: 3 }
                    ]
                    currentIndex: (Config.options.bar.bottom ? 1 : 0) | (Config.options.bar.vertical ? 2 : 0)
                    onSelected: (idx, val) => {
                        Config.options.bar.bottom = (val & 1) !== 0;
                        Config.options.bar.vertical = (val & 2) !== 0;
                    }
                }
            }

            KansoActionRow {
                iconName: "page_header"
                title: Translation.tr("Corner Style")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Hug"), value: 0 },
                        { displayName: Translation.tr("Float"), value: 1 },
                        { displayName: Translation.tr("Rect"), value: 2 }
                    ]
                    currentIndex: Config.options.bar.cornerStyle
                    onSelected: (idx, val) => Config.options.bar.cornerStyle = val
                }
            }

            KansoActionRow {
                iconName: "visibility_off"
                title: Translation.tr("Automatically Hide Bar")
                subtitle: Translation.tr("Reveal topbar on edge hover or Super key")
                KansoSwitch {
                    checked: Config.options.bar.autoHide.enable
                    onToggled: (c) => Config.options.bar.autoHide.enable = c
                }
            }

            KansoActionRow {
                iconName: "split_scene"
                title: Translation.tr("Borderless Group Style")
                subtitle: Translation.tr("Use clean line-separated items instead of pills")
                KansoSwitch {
                    checked: Config.options.bar.borderless
                    onToggled: (c) => Config.options.bar.borderless = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Workspaces & Tray")

            KansoActionRow {
                iconName: "counter_1"
                title: Translation.tr("Always Show Workspace Numbers")
                KansoSwitch {
                    checked: Config.options.bar.workspaces.alwaysShowNumbers
                    onToggled: (c) => Config.options.bar.workspaces.alwaysShowNumbers = c
                }
            }

            KansoActionRow {
                iconName: "award_star"
                title: Translation.tr("Show App Icons in Workspaces")
                KansoSwitch {
                    checked: Config.options.bar.workspaces.showAppIcons
                    onToggled: (c) => Config.options.bar.workspaces.showAppIcons = c
                }
            }

            KansoActionRow {
                iconName: "colors"
                title: Translation.tr("Monochrome Tray & Workspace Icons")
                KansoSwitch {
                    checked: Config.options.tray.monochromeIcons
                    onToggled: (c) => {
                        Config.options.tray.monochromeIcons = c;
                        Config.options.bar.workspaces.monochromeIcons = c;
                    }
                }
            }

            KansoActionRow {
                iconName: "notifications"
                title: Translation.tr("Show Unread Notification Count")
                KansoSwitch {
                    checked: Config.options.bar.indicators.notifications.showUnreadCount
                    onToggled: (c) => Config.options.bar.indicators.notifications.showUnreadCount = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Utility Buttons & Weather")

            KansoActionRow {
                iconName: "content_cut"
                title: Translation.tr("Screen Snip Button")
                KansoSwitch {
                    checked: Config.options.bar.utilButtons.showScreenSnip
                    onToggled: (c) => Config.options.bar.utilButtons.showScreenSnip = c
                }
            }

            KansoActionRow {
                iconName: "dark_mode"
                title: Translation.tr("Dark / Light Mode Toggle")
                KansoSwitch {
                    checked: Config.options.bar.utilButtons.showDarkModeToggle
                    onToggled: (c) => Config.options.bar.utilButtons.showDarkModeToggle = c
                }
            }

            KansoActionRow {
                iconName: "cloud"
                title: Translation.tr("Topbar Weather Widget")
                subtitle: Config.options.bar.weather.city ? ("City: " + Config.options.bar.weather.city) : Translation.tr("Using GPS / automatic location")
                KansoSwitch {
                    checked: Config.options.bar.weather.enable
                    onToggled: (c) => Config.options.bar.weather.enable = c
                }
            }

            KansoActionRow {
                iconName: "location_city"
                title: Translation.tr("Weather City")
                Rectangle {
                    implicitWidth: 200
                    implicitHeight: 36
                    radius: 18
                    color: Theme.surface
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: Config.options.bar.weather.city
                        color: Theme.onSurface
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodyMedium
                        clip: true
                        onTextEdited: Config.options.bar.weather.city = text
                        Text {
                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                            text: "e.g. Rome, Milan"
                            color: Theme.onSurfaceVariant; font: parent.font
                            visible: !parent.text
                        }
                    }
                }
            }
        }
    }
}
