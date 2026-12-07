import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    property bool wifiEnabled: true
    property var networks: []
    property string statusText: "Checking network..."
    property string selectedSsid: ""
    property string connectFeedback: ""

    Process {
        id: statusProc
        command: ["bash", "-c", "nmcli radio wifi; echo '---'; nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev | grep -v '^lo:' | grep -v 'wifi-p2p' | head -n 5"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length > 0) {
                    wifiEnabled = lines[0].trim() === "enabled";
                }
                const sepIdx = lines.indexOf("---");
                if (sepIdx !== -1) {
                    const active = lines.slice(sepIdx + 1).filter(l => l.length > 0);
                    statusText = active.length > 0 ? active.map(l => l.replace(/:/g, "  •  ")).join("\n") : "Disconnected";
                }
            }
        }
    }

    property bool forceRescan: false

    Process {
        id: scanProc
        command: ["bash", "-c", `nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan ${forceRescan ? "yes" : "no"} | head -n 30`]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                forceRescan = false;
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
                networks = list;
            }
        }
    }

    ContentSection {
        icon: "wifi"
        title: "Wi-Fi & Network"
        Layout.fillWidth: true

        ConfigSwitch {
            buttonIcon: "wifi"
            text: "Wi-Fi Radio"
            checked: wifiEnabled
            onCheckedChanged: {
                const target = checked ? "on" : "off";
                Quickshell.execDetached(["nmcli", "radio", "wifi", target]);
                refreshTimer.restart();
            }
        }

        ContentSubsection {
            title: "Active Interfaces"
            StyledText {
                Layout.fillWidth: true
                text: statusText
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
        }
    }

    ContentSection {
        icon: "cell_tower"
        title: "Available Wi-Fi Networks"
        Layout.fillWidth: true

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            RippleButtonWithIcon {
                implicitWidth: 130
                buttonRadius: Appearance.rounding.small
                materialIcon: "refresh"
                mainText: scanProc.running ? "Scanning..." : "Rescan"
                enabled: !scanProc.running
                onClicked: {
                    forceRescan = true;
                    scanProc.running = true;
                    statusProc.running = true;
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: connectFeedback.length > 0
                text: connectFeedback
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colPrimary
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: selectedSsid.length > 0
            implicitHeight: 42
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2
            border.width: 1
            border.color: Appearance.colors.colPrimary

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8
                MaterialSymbol { text: "lock"; iconSize: 16; color: Appearance.colors.colPrimary }
                TextField {
                    id: passField
                    Layout.fillWidth: true
                    echoMode: TextInput.Password
                    placeholderText: "Password for " + selectedSsid + " (Enter to connect)..."
                    color: Appearance.colors.colOnLayer0
                    placeholderTextColor: Appearance.colors.colSubtext
                    background: Item {}
                    onAccepted: {
                        connectFeedback = "Connecting to " + selectedSsid + "...";
                        Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", selectedSsid, "password", text]);
                        text = "";
                        selectedSsid = "";
                        refreshTimer.restart();
                    }
                }
                RippleButton {
                    implicitWidth: 26
                    implicitHeight: 26
                    buttonRadius: Appearance.rounding.full
                    onClicked: selectedSsid = ""
                    contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 15; color: Appearance.colors.colSubtext }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: networks
                delegate: RippleButton {
                    id: netRow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 44
                    buttonRadius: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colPrimary
                    colBackgroundToggledHover: Appearance.colors.colPrimaryHover
                    toggled: modelData.inUse
                    onClicked: {
                        if (modelData.inUse) {
                            connectFeedback = "Already connected to " + modelData.ssid;
                            return;
                        }
                        if (modelData.security === "Open" || modelData.security === "--") {
                            connectFeedback = "Connecting to " + modelData.ssid + "...";
                            Quickshell.execDetached(["nmcli", "dev", "wifi", "connect", modelData.ssid]);
                            refreshTimer.restart();
                        } else {
                            selectedSsid = modelData.ssid;
                            passField.forceActiveFocus();
                        }
                    }
                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10
                        MaterialSymbol {
                            text: netRow.modelData.inUse ? "check_circle" : "wifi"
                            iconSize: 18
                            color: netRow.modelData.inUse ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: netRow.modelData.ssid
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: netRow.modelData.inUse ? Font.DemiBold : Font.Normal
                            color: netRow.modelData.inUse ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0
                        }
                        StyledText {
                            text: (netRow.modelData.inUse ? "Connected  •  " : "") + netRow.modelData.signal + "%  •  " + netRow.modelData.security
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: netRow.modelData.inUse ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 2000
        onTriggered: {
            connectFeedback = "";
            statusProc.running = true;
            scanProc.running = true;
        }
    }
}
