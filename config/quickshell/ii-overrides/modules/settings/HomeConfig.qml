import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

Flickable {
    id: root
    anchors.fill: parent
    contentHeight: contentCol.implicitHeight + 48
    clip: true
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    signal openPageRequested(int pageIndex)

    property string diskUsed: "..."
    property string diskTotal: "..."
    property string hostName: "Kanso"

    Component.onCompleted: sysProc.running = true

    Process {
        id: sysProc
        command: ["sh", "-c", "hostname; df -BG --output=used,size / | tail -n 1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 1 && lines[0].trim()) root.hostName = lines[0].trim();
                if (lines.length >= 2) {
                    const parts = lines[1].trim().split(/\s+/);
                    if (parts.length >= 2) {
                        root.diskUsed = parts[0].replace("G", " GB");
                        root.diskTotal = parts[1].replace("G", " GB");
                    }
                }
            }
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        // Top Device Summary Header
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroRow.implicitHeight + 28
            radius: Theme.radiusCard
            color: Theme.surfaceContainerHigh

            RowLayout {
                id: heroRow
                anchors.fill: parent
                anchors.margins: 16
                spacing: 18

                Rectangle {
                    width: 108
                    height: 68
                    radius: 12
                    color: Theme.surfaceContainerHighest
                    border.width: 2
                    border.color: Theme.outlineVariant
                    clip: true

                    Image {
                        anchors.fill: parent
                        anchors.margins: 2
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        source: Config.options.background.wallpaperPath
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: root.hostName
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.titleLarge
                        font.weight: Font.Bold
                        color: Theme.onSurface
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: (SystemInfo.distroName || "Fedora Linux").replace(/\s*\(KansoDE\)/i, "")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodyMedium
                        color: Theme.onSurfaceVariant
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: Translation.tr("System info")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodySmall
                        font.weight: Font.Medium
                        color: Theme.primary
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPageRequested(13)
                        }
                    }
                }

                RowLayout {
                    spacing: 10

                    Rectangle {
                        implicitWidth: wifiChipRow.implicitWidth + 24
                        implicitHeight: 46
                        radius: 23
                        color: wifiChipMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surface
                        RowLayout {
                            id: wifiChipRow
                            anchors.centerIn: parent
                            spacing: 8
                            MaterialSymbol { text: Network.materialSymbol; iconSize: 20; color: Theme.primary }
                            ColumnLayout {
                                spacing: 0
                                Text { text: Translation.tr("Wi-Fi"); font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.onSurface }
                                Text {
                                    text: Network.wifiEnabled ? (Network.networkName.length > 0 ? Network.networkName : Translation.tr("Ready")) : Translation.tr("Off")
                                    font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.onSurfaceVariant
                                }
                            }
                        }
                        MouseArea {
                            id: wifiChipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPageRequested(1)
                        }
                    }

                    Rectangle {
                        implicitWidth: updChipRow.implicitWidth + 24
                        implicitHeight: 46
                        radius: 23
                        color: updChipMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surface
                        RowLayout {
                            id: updChipRow
                            anchors.centerIn: parent
                            spacing: 8
                            MaterialSymbol { text: "system_update"; iconSize: 20; color: Theme.primary }
                            ColumnLayout {
                                spacing: 0
                                Text { text: Translation.tr("Updates"); font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.onSurface }
                                Text { text: Translation.tr("Check updates"); font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.onSurfaceVariant }
                            }
                        }
                        MouseArea {
                            id: updChipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openPageRequested(12)
                        }
                    }
                }
            }
        }

        // System Overview Preference Group
        KansoPreferenceGroup {
            title: Translation.tr("System & Appearance")

            Repeater {
                model: [
                    { title: Translation.tr("Display"), sub: Translation.tr("Monitors, resolution, 120 Hz, night light, scale"), icon: "monitor", page: 3, cmd: "" },
                    { title: Translation.tr("Network & Wi-Fi"), sub: Translation.tr("Wi-Fi networks, active connection, Ethernet"), icon: "wifi", page: 1, cmd: "" },
                    { title: Translation.tr("Bluetooth"), sub: Translation.tr("Paired devices, audio peripherals, scanning"), icon: "bluetooth", page: 2, cmd: "" },
                    { title: Translation.tr("Personalization"), sub: Translation.tr("Wallpapers, live HCT palette, dark/light/pastel mode"), icon: "palette", page: 7, cmd: "" },
                    { title: Translation.tr("Power & battery"), sub: Translation.tr("Power profiles, battery status & suspend timeouts"), icon: "battery_charging_full", page: 4, cmd: "" },
                    { title: Translation.tr("Time & language"), sub: Translation.tr("Timezone, 24h clock format, keyboard layout"), icon: "translate", page: 5, cmd: "" },
                    { title: Translation.tr("Topbar & desktop"), sub: Translation.tr("Topbar, desktop widgets & dock configuration"), icon: "dock_to_bottom", page: 6, cmd: "" },
                    { title: Translation.tr("Apps & packages"), sub: Translation.tr("Installed RPM, Flatpak & Snap packages"), icon: "apps", page: -1, cmd: "/home/lex/.local/bin/kanso-software" },
                    { title: Translation.tr("Storage"), sub: root.diskUsed + " / " + root.diskTotal + " — " + Translation.tr("drives & partitions"), icon: "storage", page: -1, cmd: "/home/lex/.local/bin/kanso-disks" }
                ]
                delegate: KansoActionRow {
                    required property var modelData
                    clickable: true
                    showChevron: true
                    iconName: modelData.icon
                    title: modelData.title
                    subtitle: modelData.sub
                    onClicked: {
                        if (modelData.page >= 0) root.openPageRequested(modelData.page);
                        else if (modelData.cmd) Quickshell.execDetached([modelData.cmd]);
                    }
                }
            }
        }
    }
}
