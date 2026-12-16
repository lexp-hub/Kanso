//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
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

    function launchCreate() {
        if (currentPage === 1) {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", "echo 'Create Podman Container (e.g. podman run -it alpine)'; podman --version 2>/dev/null; exec bash"]);
        } else if (hasGnomeBoxes) {
            Quickshell.execDetached(["gnome-boxes"]);
        } else if (hasVirtManager) {
            Quickshell.execDetached(["virt-manager"]);
        } else {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", "virsh list --all 2>/dev/null; exec bash"]);
        }
    }

    Component.onCompleted: refreshAll()

    extraHeaderContent: RowLayout {
        spacing: 8
        KansoPillButton {
            variant: KansoPillButton.Variant.Tonal
            text: "Refresh"
            materialIcon: "refresh"
            onClicked: root.refreshAll()
        }
        KansoPillButton {
            variant: KansoPillButton.Variant.Filled
            text: "New"
            materialIcon: "add"
            onClicked: root.launchCreate()
        }
    }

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
        Item {
            KansoStatusPage {
                visible: root.vms.length === 0
                anchors.fill: parent
                iconName: "dns"
                title: "No Virtual Machines"
                description: "Create or import a libvirt virtual machine using Virt-Manager, GNOME Boxes, or virsh."
                actionText: "New Virtual Machine"
                actionIcon: "add"
                onActionTriggered: root.launchCreate()
            }

            GridView {
                id: vmGrid
                visible: root.vms.length > 0
                anchors.fill: parent
                anchors.margins: 16
                clip: true
                readonly property int cols: Math.max(1, Math.floor(width / 320))
                cellWidth: Math.floor(width / cols)
                cellHeight: 136
                model: root.vms
                delegate: Item {
                    required property var modelData
                    readonly property bool isRunning: modelData.state === "running"
                    width: vmGrid.cellWidth; height: vmGrid.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 6; radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                MaterialSymbol { text: "computer"; iconSize: 22; color: Theme.primary }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: modelData.name; font.family: Theme.fontFamily; font.weight: Font.Bold; color: Theme.onSurface; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Text { text: "State: " + modelData.state; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                                }
                            }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Item { Layout.fillWidth: true }
                                KansoPillButton {
                                    visible: isRunning
                                    variant: KansoPillButton.Variant.Tonal
                                    text: "Console"
                                    materialIcon: "tv"
                                    onClicked: Quickshell.execDetached(["virt-viewer", modelData.name])
                                }
                                KansoPillButton {
                                    variant: isRunning ? KansoPillButton.Variant.Outlined : KansoPillButton.Variant.Filled
                                    text: isRunning ? "Stop" : "Start"
                                    materialIcon: isRunning ? "stop" : "play_arrow"
                                    onClicked: {
                                        actProc.cmd = isRunning ? ["virsh", "shutdown", modelData.name] : ["virsh", "start", modelData.name];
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

    Component {
        id: contPage
        Item {
            KansoStatusPage {
                visible: root.containers.length === 0
                anchors.fill: parent
                iconName: "deployed_code"
                title: "No Containers"
                description: "Create a Podman container or pull an OCI image to manage it here."
                actionText: "New Container"
                actionIcon: "add"
                onActionTriggered: root.launchCreate()
            }

            GridView {
                id: podGrid
                visible: root.containers.length > 0
                anchors.fill: parent
                anchors.margins: 16
                clip: true
                readonly property int cols: Math.max(1, Math.floor(width / 320))
                cellWidth: Math.floor(width / cols)
                cellHeight: 136
                model: root.containers
                delegate: Item {
                    required property var modelData
                    readonly property bool isRunning: modelData.state.toLowerCase() === "running"
                    width: podGrid.cellWidth; height: podGrid.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 6; radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 14; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                MaterialSymbol { text: "deployed_code"; iconSize: 22; color: Theme.primary }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: modelData.name; font.family: Theme.fontFamily; font.weight: Font.Bold; color: Theme.onSurface; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Text { text: `${modelData.state} • ${modelData.image}`; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                            }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Item { Layout.fillWidth: true }
                                KansoPillButton {
                                    visible: isRunning
                                    variant: KansoPillButton.Variant.Tonal
                                    text: "Shell"
                                    materialIcon: "terminal"
                                    onClicked: Quickshell.execDetached(["ghostty", "-e", "podman", "exec", "-it", modelData.name, "sh"])
                                }
                                KansoPillButton {
                                    variant: isRunning ? KansoPillButton.Variant.Outlined : KansoPillButton.Variant.Filled
                                    text: isRunning ? "Stop" : "Start"
                                    materialIcon: isRunning ? "stop" : "play_arrow"
                                    onClicked: {
                                        actProc.cmd = ["podman", isRunning ? "stop" : "start", modelData.name];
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
}
