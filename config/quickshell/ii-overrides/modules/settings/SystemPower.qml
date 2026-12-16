import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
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

    property string currentProfile: "balanced"
    property int dimTimeout: 300
    property int lockTimeout: 600
    property int suspendTimeout: 1200

    Process {
        id: profProc
        command: ["bash", "-c", "gdbus call --system --dest net.hadess.PowerProfiles --object-path /net/hadess/PowerProfiles --method org.freedesktop.DBus.Properties.Get net.hadess.PowerProfiles ActiveProfile | sed -n \"s/.*'\\(.*\\)'.*/\\1/p\""]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.currentProfile = text.trim() || "balanced"
        }
    }

    function setPowerProfile(val) {
        currentProfile = val;
        Quickshell.execDetached([
            "gdbus", "call", "--system", "--dest", "net.hadess.PowerProfiles",
            "--object-path", "/net/hadess/PowerProfiles",
            "--method", "org.freedesktop.DBus.Properties.Set",
            "net.hadess.PowerProfiles", "ActiveProfile", `<'${val}'>`
        ]);
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        // Battery Status Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: batCol.implicitHeight + 28
            radius: Theme.radiusCard
            color: Theme.surfaceContainerHigh

            ColumnLayout {
                id: batCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    MaterialSymbol {
                        text: Battery.isCharging ? "battery_charging_full" : "battery_full"
                        iconSize: 28
                        color: Theme.primary
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            text: Battery.available
                                ? `${Math.round(Battery.percentage * 100)}%  —  ${Battery.isCharging ? Translation.tr("Charging") : Translation.tr("On Battery")}`
                                : Translation.tr("AC Power Connected")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.titleMedium
                            font.weight: Font.Bold
                            color: Theme.onSurface
                        }
                        Text {
                            text: Battery.available ? Translation.tr("Power supply monitored by UPower") : Translation.tr("Desktop / No battery detected")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.bodySmall
                            color: Theme.onSurfaceVariant
                        }
                    }
                }

                Rectangle {
                    visible: Battery.available
                    Layout.fillWidth: true
                    height: 8
                    radius: 4
                    color: Theme.surfaceContainerHighest
                    Rectangle {
                        width: Math.max(8, parent.width * Math.max(0, Math.min(1, Battery.percentage)))
                        height: parent.height
                        radius: 4
                        color: Battery.percentage < 0.2 && !Battery.isCharging ? Theme.error : Theme.primary
                    }
                }
            }
        }

        // Power Profiles Group
        KansoPreferenceGroup {
            title: Translation.tr("Power Mode")
            description: Translation.tr("Select system performance and energy balance.")

            KansoActionRow {
                iconName: "bolt"
                title: Translation.tr("Active Power Profile")
                subtitle: root.currentProfile === "power-saver" ? Translation.tr("Reduced power draw and brightness")
                    : (root.currentProfile === "performance" ? Translation.tr("Maximum CPU performance") : Translation.tr("Balanced speed and battery life"))

                RowLayout {
                    spacing: 6
                    Repeater {
                        model: [
                            { label: Translation.tr("Power Saver"), icon: "eco", value: "power-saver" },
                            { label: Translation.tr("Balanced"), icon: "balance", value: "balanced" },
                            { label: Translation.tr("Performance"), icon: "speed", value: "performance" }
                        ]
                        KansoPillButton {
                            required property var modelData
                            text: modelData.label
                            materialIcon: modelData.icon
                            variant: root.currentProfile === modelData.value ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.setPowerProfile(modelData.value)
                        }
                    }
                }
            }
        }

        // Screen Blank & Suspend Group
        KansoPreferenceGroup {
            title: Translation.tr("Screen Blank & Suspend")
            description: Translation.tr("Configure automatic idle timeouts and low-battery suspension.")

            KansoActionRow {
                iconName: "bedtime"
                title: Translation.tr("Automatic Suspend on Low Battery")
                subtitle: Translation.tr("Suspend system automatically when battery reaches critical level")
                KansoSwitch {
                    checked: Config.options.battery.automaticSuspend
                    onToggled: (c) => Config.options.battery.automaticSuspend = c
                }
            }

            KansoActionRow {
                iconName: "schedule"
                title: Translation.tr("Screen Dim Timeout")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("2 minutes"), value: 120 },
                        { displayName: Translation.tr("5 minutes"), value: 300 },
                        { displayName: Translation.tr("10 minutes"), value: 600 },
                        { displayName: Translation.tr("Never"), value: 0 }
                    ]
                    currentIndex: 1
                    onSelected: (idx, val) => root.dimTimeout = val
                }
            }

            KansoActionRow {
                iconName: "power_settings_new"
                title: Translation.tr("Automatic Suspend Delay")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("15 minutes"), value: 900 },
                        { displayName: Translation.tr("20 minutes"), value: 1200 },
                        { displayName: Translation.tr("30 minutes"), value: 1800 },
                        { displayName: Translation.tr("Never"), value: 0 }
                    ]
                    currentIndex: 1
                    onSelected: (idx, val) => root.suspendTimeout = val
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Diagnostics & Utilities")

            KansoActionRow {
                iconName: "monitoring"
                title: Translation.tr("Kanso System Monitor")
                subtitle: Translation.tr("Inspect CPU, memory, network and running processes")
                clickable: true; showChevron: true
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-monitor"])
            }
            KansoActionRow {
                iconName: "hard_drive"
                title: Translation.tr("Kanso Disks")
                subtitle: Translation.tr("Manage storage drives, partitions and mount points")
                clickable: true; showChevron: true
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-disks"])
            }
            KansoActionRow {
                iconName: "article"
                title: Translation.tr("Kanso Logs")
                subtitle: Translation.tr("Browse systemd session and kernel journal logs")
                clickable: true; showChevron: true
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-logs"])
            }
        }
    }
}
