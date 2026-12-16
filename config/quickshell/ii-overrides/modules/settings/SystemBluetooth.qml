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

    property bool btPowered: false
    property bool scanning: false
    property var pairedDevices: []
    property var nearbyDevices: []
    property string statusFeedback: ""

    Process {
        id: btStateProc
        command: ["bash", "-c", "bluetoothctl show | grep -q 'Powered: yes' && echo on || echo off"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.btPowered = text.trim() === "on"
        }
    }

    Process {
        id: btDevProc
        command: ["bash", "-c",
            "for d in $(bluetoothctl devices | awk '{print $2}'); do " +
            "info=$(bluetoothctl info \"$d\" 2>/dev/null); " +
            "name=$(printf '%s\n' \"$info\" | sed -n 's/.*Name: //p' | head -n 1); " +
            "conn=$(printf '%s\n' \"$info\" | grep -q 'Connected: yes' && echo 1 || echo 0); " +
            "paired=$(printf '%s\n' \"$info\" | grep -q 'Paired: yes' && echo 1 || echo 0); " +
            "icon=$(printf '%s\n' \"$info\" | sed -n 's/.*Icon: //p' | head -n 1); " +
            "echo \"$d|$conn|$paired|$icon|$name\"; done"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const paired = [];
                const nearby = [];
                for (const line of text.trim().split("\n")) {
                    if (!line) continue;
                    const parts = line.split("|");
                    if (parts.length >= 5) {
                        const obj = {
                            mac: parts[0],
                            connected: parts[1] === "1",
                            paired: parts[2] === "1",
                            iconType: parts[3],
                            name: parts.slice(4).join("|") || parts[0]
                        };
                        if (obj.paired) paired.push(obj);
                        else nearby.push(obj);
                    }
                }
                paired.sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0));
                root.pairedDevices = paired;
                root.nearbyDevices = nearby;
            }
        }
    }

    function iconForBt(iconType, connected) {
        const t = (iconType || "").toLowerCase();
        if (t.includes("audio") || t.includes("head")) return "headphones";
        if (t.includes("keyboard")) return "keyboard";
        if (t.includes("mouse")) return "mouse";
        if (t.includes("phone")) return "smartphone";
        return connected ? "bluetooth_connected" : "bluetooth";
    }

    Timer {
        id: btRefresh
        interval: 2200
        onTriggered: {
            root.scanning = false;
            root.statusFeedback = "";
            btStateProc.running = true;
            btDevProc.running = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Bluetooth")
            description: Translation.tr("Manage Bluetooth adapter power and discover nearby peripherals.")

            KansoActionRow {
                iconName: "bluetooth"
                title: Translation.tr("Bluetooth Power")
                subtitle: root.btPowered ? Translation.tr("Adapter is powered on") : Translation.tr("Adapter is turned off")
                KansoSwitch {
                    checked: root.btPowered
                    onToggled: (c) => {
                        root.btPowered = c;
                        Quickshell.execDetached(["bluetoothctl", "power", c ? "on" : "off"]);
                        btRefresh.restart();
                    }
                }
            }

            KansoActionRow {
                iconName: "bluetooth_searching"
                title: Translation.tr("Device Discovery")
                subtitle: root.statusFeedback || (root.scanning ? Translation.tr("Scanning for nearby devices...") : Translation.tr("Scan for new Bluetooth accessories"))
                KansoPillButton {
                    text: root.scanning ? Translation.tr("Scanning...") : Translation.tr("Scan Devices")
                    materialIcon: "refresh"
                    variant: KansoPillButton.Variant.Tonal
                    enabled: !root.scanning && root.btPowered
                    onClicked: {
                        root.scanning = true;
                        Quickshell.execDetached(["bash", "-c", "timeout 6 bluetoothctl scan on >/dev/null 2>&1"]);
                        btRefresh.restart();
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Paired Devices")

            KansoStatusPage {
                visible: root.pairedDevices.length === 0
                Layout.fillWidth: true
                implicitHeight: 160
                iconName: "devices"
                title: Translation.tr("No Paired Devices")
                description: Translation.tr("Pair a headset, speaker, keyboard, or controller to see it here.")
            }

            Repeater {
                model: root.pairedDevices
                delegate: KansoActionRow {
                    required property var modelData
                    iconName: root.iconForBt(modelData.iconType, modelData.connected)
                    title: modelData.name
                    subtitle: modelData.connected ? Translation.tr("Connected  •  ") + modelData.mac : Translation.tr("Paired  •  ") + modelData.mac

                    KansoPillButton {
                        text: modelData.connected ? Translation.tr("Disconnect") : Translation.tr("Connect")
                        variant: modelData.connected ? KansoPillButton.Variant.Outlined : KansoPillButton.Variant.Filled
                        onClicked: {
                            const cmd = modelData.connected ? "disconnect" : "connect";
                            root.statusFeedback = (modelData.connected ? "Disconnecting " : "Connecting to ") + modelData.name + "...";
                            Quickshell.execDetached(["bluetoothctl", cmd, modelData.mac]);
                            btRefresh.restart();
                        }
                    }
                }
            }
        }

        KansoPreferenceGroup {
            visible: root.nearbyDevices.length > 0
            title: Translation.tr("Nearby Unpaired Devices")

            Repeater {
                model: root.nearbyDevices
                delegate: KansoActionRow {
                    required property var modelData
                    iconName: root.iconForBt(modelData.iconType, false)
                    title: modelData.name
                    subtitle: modelData.mac

                    KansoPillButton {
                        text: Translation.tr("Pair & Connect")
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: {
                            root.statusFeedback = "Pairing " + modelData.name + "...";
                            Quickshell.execDetached(["bash", "-c", `bluetoothctl pair "${modelData.mac}" && bluetoothctl trust "${modelData.mac}" && bluetoothctl connect "${modelData.mac}"`]);
                            btRefresh.restart();
                        }
                    }
                }
            }
        }
    }
}
