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

    property bool checking: false
    property bool updatingFlatpak: false
    property var dnfUpdates: []
    property var flatpakUpdates: []
    property string statusText: "Click \"Check for Updates\" to scan system & Flatpak packages."

    Process {
        id: checkProc
        command: [
            "bash", "-c",
            "echo '===DNF==='; dnf -q check-update 2>/dev/null | awk 'NF>=3 && $1 !~ /^Last/ && $1 !~ /^Obsoleting/ {print $1 \" \" $2}' | head -n 60; echo '===FLATPAK==='; flatpak remote-ls --updates --columns=application,version 2>/dev/null | head -n 40"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.checking = false;
                const lines = text.split("\n");
                let mode = "";
                const dnfs = [];
                const fps = [];
                for (const raw of lines) {
                    const line = raw.trim();
                    if (!line) continue;
                    if (line === "===DNF===") { mode = "dnf"; continue; }
                    if (line === "===FLATPAK===") { mode = "fp"; continue; }
                    if (mode === "dnf") dnfs.push(line);
                    else if (mode === "fp") fps.push(line);
                }
                root.dnfUpdates = dnfs;
                root.flatpakUpdates = fps;
                const total = dnfs.length + fps.length;
                const now = new Date().toLocaleString();
                Config.options.updates.lastChecked = now;
                root.statusText = total === 0
                    ? `System is up to date! (Checked ${now})`
                    : `${total} update${total === 1 ? "" : "s"} available (${dnfs.length} system, ${fps.length} Flatpak)`;
            }
        }
    }

    Process {
        id: flatpakUpdateProc
        command: ["flatpak", "update", "-y"]
        onExited: {
            root.updatingFlatpak = false;
            root.checking = true;
            checkProc.running = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Software & System Updates")

            KansoActionRow {
                iconName: root.checking ? "sync" : ((root.dnfUpdates.length + root.flatpakUpdates.length) > 0 ? "download" : "check_circle")
                title: root.checking ? Translation.tr("Checking for updates...") : root.statusText
                subtitle: Config.options.updates.lastChecked ? ("Last checked: " + Config.options.updates.lastChecked) : ""

                RowLayout {
                    spacing: 8
                    KansoPillButton {
                        text: root.checking ? Translation.tr("Checking...") : Translation.tr("Check Again")
                        materialIcon: "refresh"
                        variant: KansoPillButton.Variant.Tonal
                        enabled: !root.checking
                        onClicked: { root.checking = true; checkProc.running = true; }
                    }
                    KansoPillButton {
                        text: Translation.tr("Update All")
                        materialIcon: "download"
                        variant: KansoPillButton.Variant.Filled
                        onClicked: Quickshell.execDetached(["ghostty", "-e", "bash", "-c", "sudo dnf upgrade --refresh && flatpak update; echo; read -p 'Done! Press Enter to close...'"])
                    }
                }
            }

            KansoActionRow {
                iconName: "notifications"
                title: Translation.tr("Update Reminders")
                subtitle: Translation.tr("Notify when RPM or Flatpak updates are available")
                KansoSwitch {
                    checked: Config.options.updates.remindEnable
                    onToggled: (c) => {
                        Config.options.updates.remindEnable = c;
                        Quickshell.execDetached(["systemctl", "--user", c ? "enable" : "disable", "--now", "kanso-update-notifier.timer"]);
                    }
                }
            }
        }
    }
}
