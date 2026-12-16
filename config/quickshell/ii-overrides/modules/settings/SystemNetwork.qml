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

    property bool wifiEnabled: true
    property var networks: []
    property string statusText: "Checking network..."
    property string selectedSsid: ""
    property string connectFeedback: ""
    property bool forceRescan: false

    function signalIcon(sig) {
        if (sig >= 70) return "network_wifi";
        if (sig >= 40) return "network_wifi_3_bar";
        if (sig >= 20) return "network_wifi_2_bar";
        return "network_wifi_1_bar";
    }

    Process {
        id: statusProc
        command: ["bash", "-c", "nmcli radio wifi; echo '---'; nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev | grep -v '^lo:' | grep -v 'wifi-p2p' | head -n 5"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length > 0) root.wifiEnabled = lines[0].trim() === "enabled";
                const sepIdx = lines.indexOf("---");
                if (sepIdx !== -1) {
                    const active = lines.slice(sepIdx + 1).filter(l => l.length > 0);
                    root.statusText = active.length > 0 ? active.map(l => l.replace(/:/g, "  •  ")).join("   |   ") : "Disconnected";
                }
            }
        }
    }

    Process {
        id: scanProc
        command: ["bash", "-c", `nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan ${root.forceRescan ? "yes" : "no"} | head -n 30`]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.forceRescan = false;
                const bySsid = new Map();
                for (const line of text.trim().split("\n")) {
                    if (!line) continue;
                    const parts = line.split(":");
                    const inUse = parts[0].trim() === "*";
                    const ssid = (parts[1] || "").trim();
                    if (!ssid) continue;
                    const sig = parseInt(parts[2] || "0", 10) || 0;
                    const sec = (parts[3] || "").trim() || "Open";
                    const existing = bySsid.get(ssid);
                    if (!existing || (inUse && !existing.inUse) || (!existing.inUse && sig > existing.signal)) {
                        bySsid.set(ssid, { inUse: inUse, ssid: ssid, signal: sig, security: sec });
                    }
                }
                const list = Array.from(bySsid.values());
                list.sort((a, b) => (b.inUse ? 1 : 0) - (a.inUse ? 1 : 0) || b.signal - a.signal);
                root.networks = list;
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 2000
        onTriggered: {
            root.connectFeedback = "";
            statusProc.running = true;
            scanProc.running = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Wi-Fi & Network")
            description: Translation.tr("Manage wireless radio and inspect active network interfaces.")

            KansoActionRow {
                iconName: "wifi"
                title: Translation.tr("Wi-Fi Radio")
                subtitle: root.wifiEnabled ? Translation.tr("Wireless adapter is enabled") : Translation.tr("Wireless adapter is turned off")
                KansoSwitch {
                    checked: root.wifiEnabled
                    onToggled: (c) => {
                        root.wifiEnabled = c;
                        Quickshell.execDetached(["nmcli", "radio", "wifi", c ? "on" : "off"]);
                        refreshTimer.restart();
                    }
                }
            }

            KansoActionRow {
                iconName: "lan"
                title: Translation.tr("Active Interfaces")
                subtitle: root.statusText
            }
        }

        // Password Dialog Card when connecting to a secured Wi-Fi network
        KansoPreferenceGroup {
            visible: root.selectedSsid.length > 0
            title: Translation.tr("Connect to ") + root.selectedSsid

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 46
                radius: 14
                color: Theme.surface
                border.width: 1
                border.color: Theme.primary

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 10
                    MaterialSymbol { text: "lock"; iconSize: 18; color: Theme.primary }
                    TextInput {
                        id: passField
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        color: Theme.onSurface
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodyMedium
                        clip: true
                        onAccepted: {
                            root.connectFeedback = "Connecting to " + root.selectedSsid + "...";
                            Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", root.selectedSsid, "password", text]);
                            text = "";
                            root.selectedSsid = "";
                            refreshTimer.restart();
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Enter Wi-Fi password...")
                            color: Theme.onSurfaceVariant
                            font: parent.font
                            visible: !parent.text
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8
                Item { Layout.fillWidth: true }
                KansoPillButton {
                    text: Translation.tr("Cancel")
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: { passField.text = ""; root.selectedSsid = ""; }
                }
                KansoPillButton {
                    text: Translation.tr("Connect")
                    materialIcon: "wifi"
                    variant: KansoPillButton.Variant.Filled
                    enabled: passField.text.length > 0
                    onClicked: {
                        root.connectFeedback = "Connecting to " + root.selectedSsid + "...";
                        Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", root.selectedSsid, "password", passField.text]);
                        passField.text = "";
                        root.selectedSsid = "";
                        refreshTimer.restart();
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                spacing: 10
                Text {
                    text: Translation.tr("Available Wi-Fi Networks")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.titleMedium
                    font.weight: Font.Bold
                    color: Theme.onSurface
                    Layout.fillWidth: true
                }
                Text {
                    visible: root.connectFeedback.length > 0
                    text: root.connectFeedback
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.bodySmall
                    color: Theme.primary
                }
                KansoPillButton {
                    text: scanProc.running ? Translation.tr("Scanning...") : Translation.tr("Rescan")
                    materialIcon: "refresh"
                    variant: KansoPillButton.Variant.Tonal
                    enabled: !scanProc.running
                    onClicked: {
                        root.forceRescan = true;
                        scanProc.running = true;
                        statusProc.running = true;
                    }
                }
            }

            KansoPreferenceGroup {
                KansoStatusPage {
                    visible: root.networks.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 200
                    iconName: root.wifiEnabled ? "wifi_find" : "wifi_off"
                    title: root.wifiEnabled ? Translation.tr("No Networks Found") : Translation.tr("Wi-Fi is Off")
                    description: root.wifiEnabled ? Translation.tr("Click Rescan to search for nearby wireless networks.") : Translation.tr("Enable Wi-Fi Radio above to scan.")
                }

                Repeater {
                    model: root.networks
                    delegate: KansoActionRow {
                        required property var modelData
                        clickable: true
                        iconName: modelData.inUse ? "check_circle" : root.signalIcon(modelData.signal)
                        title: modelData.ssid
                        subtitle: `${modelData.signal}%  •  ${modelData.security}`
                        onClicked: {
                            if (modelData.inUse) return;
                            if (modelData.security === "Open" || modelData.security === "--") {
                                root.connectFeedback = "Connecting to " + modelData.ssid + "...";
                                Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", modelData.ssid]);
                                refreshTimer.restart();
                            } else {
                                root.selectedSsid = modelData.ssid;
                                passField.forceActiveFocus();
                            }
                        }

                        KansoPillButton {
                            visible: modelData.inUse
                            text: Translation.tr("Connected")
                            variant: KansoPillButton.Variant.Tonal
                            onClicked: {
                                root.connectFeedback = "Disconnecting " + modelData.ssid + "...";
                                Quickshell.execDetached(["nmcli", "con", "down", modelData.ssid]);
                                refreshTimer.restart();
                            }
                        }
                        MaterialSymbol {
                            visible: !modelData.inUse && modelData.security !== "Open" && modelData.security !== "--"
                            text: "lock"
                            iconSize: 16
                            color: Theme.onSurfaceVariant
                        }
                    }
                }
            }
        }
    }
}
