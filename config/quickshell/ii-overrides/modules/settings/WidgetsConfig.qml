import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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
            title: Translation.tr("Desktop Widgets")
            description: Translation.tr("Choose which floating widgets appear on your desktop canvas.")

            KansoActionRow {
                iconName: "widgets"
                title: Translation.tr("Expand Desktop Widgets Panel")
                KansoSwitch {
                    checked: Config.options.background.widgets.panel.expanded
                    onToggled: (c) => Config.options.background.widgets.panel.expanded = c
                }
            }

            KansoActionRow {
                iconName: "monitoring"
                title: Translation.tr("System Vitals")
                subtitle: Translation.tr("Live CPU, memory, and power indicators")
                KansoSwitch {
                    checked: Config.options.background.widgets.panel.showVitals
                    onToggled: (c) => Config.options.background.widgets.panel.showVitals = c
                }
            }

            KansoActionRow {
                iconName: "music_note"
                title: Translation.tr("Media Player")
                KansoSwitch {
                    checked: Config.options.background.widgets.panel.showMedia
                    onToggled: (c) => Config.options.background.widgets.panel.showMedia = c
                }
            }

            KansoActionRow {
                iconName: "checklist"
                title: Translation.tr("Quick Tasks")
                KansoSwitch {
                    checked: Config.options.background.widgets.panel.showTasks
                    onToggled: (c) => Config.options.background.widgets.panel.showTasks = c
                }
            }

            KansoActionRow {
                iconName: "schedule"
                title: Translation.tr("Desktop Clock")
                KansoSwitch {
                    checked: Config.options.background.widgets.clock.enable
                    onToggled: (c) => Config.options.background.widgets.clock.enable = c
                }
            }

            KansoActionRow {
                iconName: "partly_cloudy_day"
                title: Translation.tr("Desktop Weather")
                KansoSwitch {
                    checked: Config.options.background.widgets.weather.enable
                    onToggled: (c) => Config.options.background.widgets.weather.enable = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Extra Panel & Quick Launchers")

            KansoActionRow {
                iconName: "dock_to_left"
                title: Translation.tr("Enable Extra Panel")
                KansoSwitch {
                    checked: Config.options.background.widgets.extra.enable
                    onToggled: (c) => Config.options.background.widgets.extra.enable = c
                }
            }

            KansoActionRow {
                iconName: "place"
                title: Translation.tr("Panel Position")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Left"), value: "left" },
                        { displayName: Translation.tr("Bottom Left"), value: "bottomLeft" },
                        { displayName: Translation.tr("Bottom Center"), value: "bottomCenter" },
                        { displayName: Translation.tr("Right"), value: "right" }
                    ]
                    currentIndex: {
                        const vals = ["left", "bottomLeft", "bottomCenter", "right"];
                        const idx = vals.indexOf(Config.options.background.widgets.extra.position);
                        return idx >= 0 ? idx : 0;
                    }
                    onSelected: (idx, val) => Config.options.background.widgets.extra.position = val
                }
            }

            KansoActionRow {
                iconName: "hard_drive"
                title: Translation.tr("Storage & Network Card")
                KansoSwitch {
                    checked: Config.options.background.widgets.extra.showStorage
                    onToggled: (c) => Config.options.background.widgets.extra.showStorage = c
                }
            }

            KansoActionRow {
                iconName: "apps"
                title: Translation.tr("Quick Apps Grid")
                KansoSwitch {
                    checked: Config.options.background.widgets.extra.showQuickApps
                    onToggled: (c) => Config.options.background.widgets.extra.showQuickApps = c
                }
            }

            KansoActionRow {
                iconName: "timer"
                title: Translation.tr("Focus Timer & Audio")
                KansoSwitch {
                    checked: Config.options.background.widgets.extra.showFocus
                    onToggled: (c) => Config.options.background.widgets.extra.showFocus = c
                }
            }
        }
    }
}
