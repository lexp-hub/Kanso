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
            title: Translation.tr("Kanso Desktop Environment")

            KansoActionRow {
                iconName: "desktop_windows"
                title: "Kanso DE"
                subtitle: Translation.tr("Minimal Material You desktop for Hyprland + Quickshell")
                Text {
                    text: "By lexproj"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.bodySmall
                    font.weight: Font.Bold
                    color: Theme.primary
                }
            }

            KansoActionRow {
                iconName: "box"
                title: SystemInfo.distroName || "Fedora Kanso DE"
                subtitle: Translation.tr("Wayland Session  •  Hyprland + Quickshell + Rust")
            }

            KansoActionRow {
                iconName: "palette"
                title: Translation.tr("Color System")
                subtitle: `HCT Dynamic Palette (${Theme.mode})  •  Seed ${Theme.seedHex}`
            }
        }
    }
}
