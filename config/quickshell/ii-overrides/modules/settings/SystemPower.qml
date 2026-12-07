import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    property string currentProfile: "balanced"
    property string currentLayout: "it"
    property string sysInfo: "Loading system information..."

    Process {
        id: profProc
        command: ["bash", "-c", "gdbus call --system --dest net.hadess.PowerProfiles --object-path /net/hadess/PowerProfiles --method org.freedesktop.DBus.Properties.Get net.hadess.PowerProfiles ActiveProfile | sed -n \"s/.*'\\(.*\\)'.*/\\1/p\""]
        running: true
        stdout: StdioCollector {
            onStreamFinished: currentProfile = text.trim() || "balanced"
        }
    }

    Process {
        id: sysProc
        command: ["bash", "-c", "echo \"Host: $(hostname)  •  Kernel: $(uname -r)\"; echo \"Uptime: $(uptime -p)\""]
        running: true
        stdout: StdioCollector {
            onStreamFinished: sysInfo = text.trim()
        }
    }

    ContentSection {
        icon: "bolt"
        title: "Power & Battery"
        Layout.fillWidth: true

        StyledText {
            visible: Battery.available
            text: `Battery: ${Math.round(Battery.percentage * 100)}%  ${Battery.isCharging ? "(Charging)" : "(On Battery)"}`
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colPrimary
        }

        ContentSubsection {
            title: "Power Mode"
            ConfigSelectionArray {
                currentValue: currentProfile
                onSelected: newValue => {
                    currentProfile = newValue;
                    Quickshell.execDetached(["gdbus", "call", "--system", "--dest", "net.hadess.PowerProfiles", "--object-path", "/net/hadess/PowerProfiles", "--method", "org.freedesktop.DBus.Properties.Set", "net.hadess.PowerProfiles", "ActiveProfile", `<'${newValue}'>`]);
                }
                options: [
                    { displayName: "Power Saver", icon: "eco", value: "power-saver" },
                    { displayName: "Balanced", icon: "balance", value: "balanced" },
                    { displayName: "Performance", icon: "speed", value: "performance" }
                ]
            }
        }
    }

    ContentSection {
        icon: "keyboard"
        title: "Keyboard & Input"
        Layout.fillWidth: true

        ContentSubsection {
            title: "Keyboard Layout"
            StyledComboBox {
                buttonIcon: "keyboard"
                textRole: "displayName"
                model: [
                    { displayName: "Italian (IT)", value: "it" },
                    { displayName: "English (US)", value: "us" },
                    { displayName: "English (UK)", value: "gb" },
                    { displayName: "French (FR)", value: "fr" },
                    { displayName: "German (DE)", value: "de" },
                    { displayName: "Spanish (ES)", value: "es" }
                ]
                currentIndex: {
                    const idx = model.findIndex(i => i.value === currentLayout);
                    return idx !== -1 ? idx : 0;
                }
                onActivated: index => {
                    currentLayout = model[index].value;
                    Quickshell.execDetached(["hyprctl", "keyword", "input:kb_layout", currentLayout]);
                }
            }
        }
    }

    ContentSection {
        icon: "computer"
        title: "System & Utilities"
        Layout.fillWidth: true

        StyledText {
            Layout.fillWidth: true
            text: sysInfo
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            RippleButtonWithIcon {
                Layout.fillWidth: true
                buttonRadius: Appearance.rounding.small
                materialIcon: "monitoring"
                mainText: "System Monitor"
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-monitor"])
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                buttonRadius: Appearance.rounding.small
                materialIcon: "hard_drive"
                mainText: "Disks"
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-disks"])
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                buttonRadius: Appearance.rounding.small
                materialIcon: "article"
                mainText: "Logs"
                onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-logs"])
            }
        }
    }
}
