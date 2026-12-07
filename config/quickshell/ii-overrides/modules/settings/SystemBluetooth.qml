import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    property bool btPowered: false
    property bool scanning: false
    property var devices: []

    Process {
        id: btStateProc
        command: ["bash", "-c", "bluetoothctl show | grep -q 'Powered: yes' && echo on || echo off"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: btPowered = text.trim() === "on"
        }
    }

    Process {
        id: btDevProc
        command: ["bash", "-c", "for d in $(bluetoothctl devices | awk '{print $2}'); do name=$(bluetoothctl info \"$d\" | sed -n 's/.*Name: //p'); conn=$(bluetoothctl info \"$d\" | grep -q 'Connected: yes' && echo 1 || echo 0); echo \"$d|$conn|$name\"; done"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const line of text.trim().split("\n")) {
                    if (!line) continue;
                    const parts = line.split("|");
                    if (parts.length >= 3) {
                        list.push({ mac: parts[0], connected: parts[1] === "1", name: parts.slice(2).join("|") || parts[0] });
                    }
                }
                list.sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0));
                devices = list;
            }
        }
    }

    ContentSection {
        icon: "bluetooth"
        title: "Bluetooth"
        Layout.fillWidth: true

        ConfigSwitch {
            buttonIcon: "bluetooth"
            text: "Bluetooth Power"
            checked: btPowered
            onCheckedChanged: {
                Quickshell.execDetached(["bluetoothctl", "power", checked ? "on" : "off"]);
                btRefresh.restart();
            }
        }

        RippleButtonWithIcon {
            implicitWidth: 165
            buttonRadius: Appearance.rounding.small
            materialIcon: "bluetooth_searching"
            mainText: scanning ? "Scanning..." : "Scan Devices"
            enabled: !scanning
            onClicked: {
                scanning = true;
                Quickshell.execDetached(["bash", "-c", "timeout 6 bluetoothctl scan on >/dev/null 2>&1"]);
                btRefresh.restart();
            }
        }
    }

    ContentSection {
        icon: "devices"
        title: "Paired & Nearby Devices"
        Layout.fillWidth: true

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: devices
                delegate: RippleButton {
                    id: devRow
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 44
                    buttonRadius: Appearance.rounding.small
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundToggled: Appearance.colors.colPrimary
                    colBackgroundToggledHover: Appearance.colors.colPrimaryHover
                    toggled: modelData.connected
                    onClicked: {
                        const cmd = modelData.connected ? "disconnect" : "connect";
                        Quickshell.execDetached(["bluetoothctl", cmd, modelData.mac]);
                        btRefresh.restart();
                    }
                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10
                        MaterialSymbol {
                            text: devRow.modelData.connected ? "bluetooth_connected" : "bluetooth"
                            iconSize: 18
                            color: devRow.modelData.connected ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: devRow.modelData.name
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: devRow.modelData.connected ? Font.DemiBold : Font.Normal
                            color: devRow.modelData.connected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0
                        }
                        StyledText {
                            text: devRow.modelData.connected ? "Connected" : "Click to connect"
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: devRow.modelData.connected ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: btRefresh
        interval: 2200
        onTriggered: {
            scanning = false;
            btStateProc.running = true;
            btDevProc.running = true;
        }
    }
}
