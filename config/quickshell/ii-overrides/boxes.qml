//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Boxes"
    currentPage: 0

    property var vms: []
    property var containers: []
    property bool hasGnomeBoxes: false
    property bool hasVirtManager: false

    function refreshAll() {
        vmProc.running = true;
        podProc.running = true;
        toolsProc.running = true;
    }

    Component.onCompleted: refreshAll()

    Process {
        id: toolsProc
        command: ["bash", "-c", "echo \"$(command -v gnome-boxes >/dev/null && echo 1 || echo 0)|$(command -v virt-manager >/dev/null && echo 1 || echo 0)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|");
                root.hasGnomeBoxes = parts[0] === "1";
                root.hasVirtManager = parts[1] === "1";
            }
        }
    }

    Process {
        id: vmProc
        command: ["bash", "-c", "command -v virsh >/dev/null && virsh list --all --name | grep -v '^$' | while read n; do st=$(virsh domstate \"$n\" 2>/dev/null); echo \"$n|$st\"; done || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const l of text.trim().split("\n")) {
                    if (!l.includes("|")) continue;
                    const [name, state] = l.split("|");
                    out.push({ name: name.trim(), state: (state || "unknown").trim() });
                }
                root.vms = out;
            }
        }
    }

    Process {
        id: podProc
        command: ["bash", "-c", "command -v podman >/dev/null && podman ps -a --format '{{.Names}}|{{.State}}|{{.Image}}' || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const l of text.trim().split("\n")) {
                    if (!l.includes("|")) continue;
                    const [name, state, image] = l.split("|");
                    out.push({ name: name.trim(), state: (state || "").trim(), image: (image || "").trim() });
                }
                root.containers = out;
            }
        }
    }

    Process {
        id: actProc
        property var cmd: ["true"]
        command: cmd
        onExited: root.refreshAll()
    }

    pages: [
        { name: "Virtual Machines", icon: "dns", component: vmPage },
        { name: "Containers", icon: "deployed_code", component: contPage }
    ]

    Component {
        id: vmPage
        ContentPage {
            forceWidth: true

            ContentSection {
                icon: "dns"
                title: "Virtual Machines"
                card: false

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButtonWithIcon {
                        implicitWidth: 112
                        implicitHeight: 36
                        buttonRadius: 10
                        materialIcon: "refresh"
                        mainText: "Refresh"
                        onClicked: root.refreshAll()
                    }

                    RippleButtonWithIcon {
                        visible: root.hasVirtManager
                        implicitWidth: 150
                        implicitHeight: 36
                        buttonRadius: 10
                        materialIcon: "desktop_windows"
                        mainText: "Virt-Manager"
                        onClicked: Quickshell.execDetached(["virt-manager"])
                    }

                    RippleButtonWithIcon {
                        visible: root.hasGnomeBoxes
                        implicitWidth: 150
                        implicitHeight: 36
                        buttonRadius: 10
                        materialIcon: "deployed_code"
                        mainText: "GNOME Boxes"
                        onClicked: Quickshell.execDetached(["gnome-boxes"])
                    }

                    Item { Layout.fillWidth: true }
                }

                Rectangle {
                    visible: root.vms.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 68
                    radius: 10
                    color: Appearance.m3colors.m3surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 12
                        MaterialSymbol { text: "info"; iconSize: 20; color: Appearance.colors.colPrimary }
                        StyledText {
                            Layout.fillWidth: true
                            text: "No libvirt VMs found. Create or manage VMs with Virt-Manager, GNOME Boxes, or virsh."
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Repeater {
                    model: root.vms
                    delegate: Rectangle {
                        id: vmCard
                        required property var modelData
                        readonly property bool isRunning: modelData.state === "running"
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: 10
                        color: vmHover.hovered ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        HoverHandler { id: vmHover }

                        Rectangle {
                            width: 3
                            height: (vmCard.isRunning || vmHover.hovered) ? 24 : 0
                            radius: 2
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: Appearance.colors.colPrimary
                            opacity: (vmCard.isRunning || vmHover.hovered) ? 1 : 0
                            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 14
                            spacing: 12

                            MaterialSymbol { text: "computer"; iconSize: 22; color: Appearance.colors.colPrimary }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "State: " + modelData.state
                                    color: Appearance.colors.colSubtext
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    elide: Text.ElideRight
                                }
                            }

                            RippleButtonWithIcon {
                                visible: vmCard.isRunning
                                implicitWidth: 112
                                implicitHeight: 34
                                buttonRadius: 10
                                materialIcon: "tv"
                                mainText: "Console"
                                onClicked: Quickshell.execDetached(["virt-viewer", modelData.name])
                            }

                            RippleButtonWithIcon {
                                implicitWidth: 96
                                implicitHeight: 34
                                buttonRadius: 10
                                materialIcon: vmCard.isRunning ? "stop" : "play_arrow"
                                mainText: vmCard.isRunning ? "Stop" : "Start"
                                onClicked: {
                                    actProc.cmd = vmCard.isRunning ? ["virsh", "shutdown", modelData.name] : ["virsh", "start", modelData.name];
                                    actProc.running = true;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: contPage
        ContentPage {
            forceWidth: true

            ContentSection {
                icon: "deployed_code"
                title: "Podman Containers"
                card: false

                RippleButtonWithIcon {
                    implicitWidth: 112
                    implicitHeight: 36
                    buttonRadius: 10
                    materialIcon: "refresh"
                    mainText: "Refresh"
                    onClicked: root.refreshAll()
                }

                Rectangle {
                    visible: root.containers.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 58
                    radius: 10
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    StyledText {
                        anchors.centerIn: parent
                        text: "No Podman containers found."
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.small
                    }
                }

                Repeater {
                    model: root.containers
                    delegate: Rectangle {
                        id: podCard
                        required property var modelData
                        readonly property bool isRunning: modelData.state === "running"
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: 10
                        color: podHover.hovered ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        HoverHandler { id: podHover }

                        Rectangle {
                            width: 3
                            height: (podCard.isRunning || podHover.hovered) ? 24 : 0
                            radius: 2
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: Appearance.colors.colPrimary
                            opacity: (podCard.isRunning || podHover.hovered) ? 1 : 0
                            Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 14
                            spacing: 12

                            MaterialSymbol { text: "deployed_code"; iconSize: 22; color: Appearance.colors.colPrimary }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                StyledText { Layout.fillWidth: true; text: modelData.name; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                StyledText { Layout.fillWidth: true; text: `${modelData.state} • ${modelData.image}`; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; elide: Text.ElideRight }
                            }

                            RippleButtonWithIcon {
                                implicitWidth: 96
                                implicitHeight: 34
                                buttonRadius: 10
                                materialIcon: podCard.isRunning ? "stop" : "play_arrow"
                                mainText: podCard.isRunning ? "Stop" : "Start"
                                onClicked: {
                                    actProc.cmd = podCard.isRunning ? ["podman", "stop", modelData.name] : ["podman", "start", modelData.name];
                                    actProc.running = true;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
