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
            title: Translation.tr("Dock")
            description: Translation.tr("Configure the bottom application dock and reveal behavior.")

            KansoActionRow {
                iconName: "bottom_app_bar"
                title: Translation.tr("Enable Dock")
                KansoSwitch {
                    checked: Config.options.dock.enable
                    onToggled: (c) => Config.options.dock.enable = c
                }
            }

            KansoActionRow {
                iconName: "highlight_mouse_cursor"
                title: Translation.tr("Hover to Reveal")
                subtitle: Translation.tr("Slide dock into view when pointer touches bottom screen edge")
                KansoSwitch {
                    checked: Config.options.dock.hoverToReveal
                    onToggled: (c) => Config.options.dock.hoverToReveal = c
                }
            }

            KansoActionRow {
                iconName: "visibility_off"
                title: Translation.tr("Hide Dock by Default")
                subtitle: Translation.tr("Start session with dock unpinned")
                KansoSwitch {
                    checked: !Config.options.dock.pinnedOnStartup
                    onToggled: (c) => {
                        Config.options.dock.pinnedOnStartup = !c;
                        if (c) Config.options.dock.hoverToReveal = true;
                    }
                }
            }

            KansoActionRow {
                iconName: "colors"
                title: Translation.tr("Monochrome App Icons")
                KansoSwitch {
                    checked: Config.options.dock.monochromeIcons
                    onToggled: (c) => Config.options.dock.monochromeIcons = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Lock Screen & Overview")

            KansoActionRow {
                iconName: "lock"
                title: Translation.tr("Use Hyprlock")
                subtitle: Translation.tr("Prefer Hyprlock instead of Quickshell lock overlay")
                KansoSwitch {
                    checked: Config.options.lock.useHyprlock
                    onToggled: (c) => Config.options.lock.useHyprlock = c
                }
            }

            KansoActionRow {
                iconName: "center_focus_weak"
                title: Translation.tr("Center Lock Screen Clock")
                KansoSwitch {
                    checked: Config.options.lock.centerClock
                    onToggled: (c) => Config.options.lock.centerClock = c
                }
            }

            KansoActionRow {
                iconName: "key"
                title: Translation.tr("Unlock Keyring on Login")
                KansoSwitch {
                    checked: Config.options.lock.security.unlockKeyring
                    onToggled: (c) => Config.options.lock.security.unlockKeyring = c
                }
            }

            KansoActionRow {
                iconName: "grid_view"
                title: Translation.tr("Workspace Overview")
                KansoSwitch {
                    checked: Config.options.overview.enable
                    onToggled: (c) => Config.options.overview.enable = c
                }
            }
        }
    }
}
