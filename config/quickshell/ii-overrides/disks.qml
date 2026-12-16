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

ApplicationWindow {
    id: root
    visible: true
    onClosing: Qt.quit()
    minimumWidth: 780
    minimumHeight: 520
    width: 1080
    height: 700
    color: Theme.surface
    title: "Kanso Disks"

    property var drives: []
    property int selectedIdx: 0
    property int selectedPartIdx: 0
    property bool sidebarCollapsed: false
    property string statusMsg: ""

    readonly property var activeDrive: (selectedIdx >= 0 && selectedIdx < drives.length) ? drives[selectedIdx] : null
    readonly property var activePartitions: {
        if (!activeDrive) return [];
        if (activeDrive.children && activeDrive.children.length > 0) return activeDrive.children;
        return [activeDrive];
    }
    readonly property var selectedPart: (selectedPartIdx >= 0 && selectedPartIdx < activePartitions.length) ? activePartitions[selectedPartIdx] : null

    readonly property real totalDriveBytes: {
        let sum = 0;
        for (let i = 0; i < activePartitions.length; i++) sum += parseSizeBytes(activePartitions[i].size);
        return Math.max(1, sum);
    }

    readonly property var slicePalette: [Theme.primary, Theme.secondary, Theme.tertiary, Theme.success, "#ebcb8b"]

    readonly property var sidebarItems: drives.map(d => ({
        name: d.model || `/dev/${d.name}`,
        subtitle: `${d.size || ""} • /dev/${d.name}`,
        icon: driveIcon(d)
    }))

    function sliceColor(idx) {
        return slicePalette[idx % slicePalette.length];
    }

    function parseSizeBytes(s) {
        if (!s) return 1;
        const m = String(s).trim().match(/^([\d.,]+)\s*([KMGTP]?)/i);
        if (!m) return 1;
        const n = parseFloat(m[1].replace(",", ".")) || 1;
        const unit = m[2].toUpperCase();
        const mult = { "": 1, "K": 1024, "M": 1024**2, "G": 1024**3, "T": 1024**4, "P": 1024**5 };
        return Math.max(1, n * (mult[unit] || 1));
    }

    function partSharePct(part) {
        if (!part) return 0;
        return (parseSizeBytes(part.size) / Math.max(1, totalDriveBytes)) * 100.0;
    }

    function driveIcon(d) {
        if (!d) return "hard_drive";
        const n = (d.name || "").toLowerCase();
        if (n.startsWith("zram")) return "memory";
        if (n.startsWith("nvme")) return "developer_board";
        if (d.rm === true || d.rm === "1" || (d.tran || "") === "usb") return "usb";
        return "hard_drive";
    }

    Component.onCompleted: diskProc.running = true

    Process {
        id: diskProc
        command: ["lsblk", "-J", "-o", "NAME,SIZE,MODEL,FSTYPE,FSUSED,FSAVAIL,FSUSE%,MOUNTPOINT,TYPE,UUID,TRAN,RM"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    const rawDrives = (data.blockdevices || []).filter(d => d.type === "disk" || (d.name || "").startsWith("zram"));
                    rawDrives.sort((a, b) => {
                        const az = (a.name || "").startsWith("zram") ? 1 : 0;
                        const bz = (b.name || "").startsWith("zram") ? 1 : 0;
                        return az - bz;
                    });
                    root.drives = rawDrives;
                    if (root.selectedIdx >= root.drives.length) root.selectedIdx = 0;
                    root.selectedPartIdx = 0;
                } catch (e) {
                    root.drives = [];
                }
            }
        }
    }

    Process {
        id: mountProc
        property var cmd: ["true"]
        command: cmd
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim()) root.statusMsg = text.trim();
                diskProc.running = true;
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 8
        spacing: 8

        KansoSidebar {
            Layout.fillHeight: true
            collapsed: root.sidebarCollapsed
            items: root.sidebarItems
            currentIndex: root.selectedIdx
            onItemSelected: (idx) => { root.selectedIdx = idx; root.selectedPartIdx = 0; }
            onToggleCollapsed: root.sidebarCollapsed = !root.sidebarCollapsed
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceContainerLow
            radius: Theme.radiusLarge
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                KansoHeaderBar {
                    showSidebarToggle: root.sidebarCollapsed
                    onSidebarToggleClicked: root.sidebarCollapsed = false

                    leftContent: Text {
                        visible: Boolean(root.activeDrive)
                        text: root.activeDrive ? (root.activeDrive.model || `/dev/${root.activeDrive.name}`) : ""
                        font.family: Theme.fontFamily; font.pixelSize: Theme.titleMedium; font.weight: Font.Bold
                        color: Theme.onSurface
                    }

                    rightContent: KansoPillButton {
                        text: "Refresh"
                        materialIcon: "refresh"
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: diskProc.running = true
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    KansoStatusPage {
                        visible: !root.activeDrive
                        anchors.fill: parent
                        iconName: "storage"
                        title: "No Drives Detected"
                        description: "Refresh to scan block devices."
                        actionText: "Refresh"
                        actionIcon: "refresh"
                        onActionTriggered: diskProc.running = true
                    }

                    ColumnLayout {
                        visible: Boolean(root.activeDrive)
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 14

                        // Drive overview + Interactive Donut/Pie Partition Chart
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: overviewCol.implicitHeight + 28
                            radius: Theme.radiusCard
                            color: Theme.surfaceContainerHigh

                            ColumnLayout {
                                id: overviewCol
                                anchors.fill: parent
                                anchors.margins: 18
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    MaterialSymbol {
                                        text: root.driveIcon(root.activeDrive)
                                        iconSize: 28
                                        color: Theme.primary
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            text: root.activeDrive ? (root.activeDrive.model || `/dev/${root.activeDrive.name}`) : ""
                                            font.family: Theme.fontFamily; font.pixelSize: Theme.titleMedium; font.weight: Font.Bold
                                            color: Theme.onSurface
                                        }
                                        Text {
                                            text: root.activeDrive ? `/dev/${root.activeDrive.name} • ${root.activeDrive.size || ""}${root.activeDrive.tran ? " • " + root.activeDrive.tran.toUpperCase() : ""}` : ""
                                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall; color: Theme.onSurfaceVariant
                                        }
                                    }
                                    Text {
                                        visible: root.statusMsg.length > 0
                                        text: root.statusMsg
                                        font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall; color: Theme.primary
                                    }
                                }

                                // Side-by-side Interactive Donut Chart & Legend
                                RowLayout {
                                    visible: root.activePartitions.length > 0
                                    Layout.fillWidth: true
                                    spacing: 24

                                    Item {
                                        width: 176
                                        height: 176

                                        Canvas {
                                            id: donutCanvas
                                            anchors.fill: parent

                                            readonly property var parts: root.activePartitions
                                            readonly property int sel: root.selectedPartIdx
                                            readonly property color bgTrack: Theme.surface

                                            onPartsChanged: requestPaint()
                                            onSelChanged: requestPaint()
                                            onBgTrackChanged: requestPaint()

                                            function computeSlices() {
                                                const arr = root.activePartitions || [];
                                                if (arr.length === 0) return [];
                                                // Proportional angles with a small visual minimum so tiny ESP partitions remain clickable
                                                const raw = arr.map(p => root.parseSizeBytes(p.size) / Math.max(1, root.totalDriveBytes));
                                                const minF = arr.length > 1 ? 0.045 : 1.0;
                                                let clamped = raw.map(f => Math.max(minF, f));
                                                const cSum = clamped.reduce((a, b) => a + b, 0);
                                                let cur = -Math.PI / 2;
                                                let out = [];
                                                for (let i = 0; i < arr.length; i++) {
                                                    const span = (clamped[i] / cSum) * Math.PI * 2;
                                                    out.push({ start: cur, end: cur + span, part: arr[i], rawPct: raw[i] * 100 });
                                                    cur += span;
                                                }
                                                return out;
                                            }

                                            onPaint: {
                                                const ctx = getContext("2d");
                                                ctx.clearRect(0, 0, width, height);
                                                const cx = width / 2;
                                                const cy = height / 2;
                                                const slices = computeSlices();
                                                const gap = slices.length > 1 ? 0.032 : 0;

                                                // Subtle base ring
                                                ctx.beginPath();
                                                ctx.arc(cx, cy, 62, 0, Math.PI * 2);
                                                ctx.lineWidth = 24;
                                                ctx.strokeStyle = Qt.alpha(Theme.surface, 0.55);
                                                ctx.stroke();

                                                for (let i = 0; i < slices.length; i++) {
                                                    const s = slices[i];
                                                    const isSel = i === root.selectedPartIdx;
                                                    const rOut = isSel ? 82 : 76;
                                                    const rIn = isSel ? 48 : 52;
                                                    if (slices.length === 1) {
                                                        ctx.beginPath();
                                                        ctx.arc(cx, cy, (rOut + rIn) * 0.5, 0, Math.PI * 2);
                                                        ctx.lineWidth = rOut - rIn;
                                                        ctx.strokeStyle = String(root.sliceColor(i));
                                                        ctx.stroke();
                                                    } else {
                                                        const a0 = s.start + gap;
                                                        const a1 = s.end - gap;
                                                        ctx.beginPath();
                                                        ctx.arc(cx, cy, rOut, a0, a1, false);
                                                        ctx.lineTo(cx + Math.cos(a1) * rIn, cy + Math.sin(a1) * rIn);
                                                        ctx.arc(cx, cy, rIn, a1, a0, true);
                                                        ctx.closePath();
                                                        ctx.fillStyle = String(root.sliceColor(i));
                                                        ctx.fill();
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: (mouse) => {
                                                    const cx = width / 2, cy = height / 2;
                                                    const dx = mouse.x - cx, dy = mouse.y - cy;
                                                    const d = Math.sqrt(dx * dx + dy * dy);
                                                    if (d < 34 || d > 86) return;
                                                    let a = Math.atan2(dy, dx);
                                                    if (a < -Math.PI / 2) a += Math.PI * 2;
                                                    const slices = donutCanvas.computeSlices();
                                                    for (let i = 0; i < slices.length; i++) {
                                                        if (a >= slices[i].start && a <= slices[i].end) {
                                                            root.selectedPartIdx = i;
                                                            break;
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Center typography readout (bold share + regular size)
                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 1
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: root.selectedPart ? (root.partSharePct(root.selectedPart).toFixed(0) + "%") : ""
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 22
                                                font.weight: Font.Bold
                                                color: Theme.onSurface
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: root.selectedPart ? (root.selectedPart.size || "") : ""
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.onSurfaceVariant
                                            }
                                        }
                                    }

                                    // Interactive Legend List
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: root.activePartitions
                                            Rectangle {
                                                required property var modelData
                                                required property int index
                                                readonly property bool isSel: index === root.selectedPartIdx
                                                readonly property bool mounted: Boolean(modelData.mountpoint)
                                                Layout.fillWidth: true
                                                implicitHeight: 42
                                                radius: 12
                                                color: isSel ? Theme.secondaryContainer : (legMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surface)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12; anchors.rightMargin: 12
                                                    spacing: 10

                                                    Rectangle {
                                                        width: 10; height: 10; radius: 5
                                                        color: root.sliceColor(index)
                                                    }

                                                    Text {
                                                        text: `/dev/${modelData.name}`
                                                        font.family: Theme.fontFamily; font.pixelSize: 13
                                                        font.weight: isSel ? Font.Bold : Font.DemiBold
                                                        color: isSel ? Theme.onSecondaryContainer : Theme.onSurface
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: `${modelData.fstype || "unformatted"}${mounted ? " • " + modelData.mountpoint : ""}`
                                                        font.family: Theme.fontFamily; font.pixelSize: 12
                                                        color: isSel ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                                        opacity: isSel ? 0.9 : 0.78
                                                        elide: Text.ElideMiddle
                                                    }

                                                    Text {
                                                        text: `${modelData.size || ""}  (${root.partSharePct(modelData).toFixed(1)}%)`
                                                        font.family: Theme.fontFamily; font.pixelSize: 12
                                                        font.weight: Font.Bold
                                                        color: isSel ? Theme.onSecondaryContainer : Theme.primary
                                                    }
                                                }

                                                MouseArea {
                                                    id: legMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.selectedPartIdx = index
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Partitions & Volumes list (pure tonal cards, zero white borders)
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 10
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            model: root.activePartitions

                            delegate: Rectangle {
                                id: partCard
                                required property var modelData
                                required property int index
                                readonly property bool isSel: index === root.selectedPartIdx
                                readonly property bool mounted: Boolean(modelData.mountpoint)
                                readonly property real usePct: (parseFloat((modelData["fsuse%"] || "0").replace("%", "")) || 0) / 100.0
                                width: ListView.view.width
                                implicitHeight: pCol.implicitHeight + 24
                                radius: 18
                                color: isSel ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                                border.width: 0

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onClicked: root.selectedPartIdx = partCard.index
                                }

                                ColumnLayout {
                                    id: pCol
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: `/dev/${partCard.modelData.name}`
                                                font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.bodyLarge - 1
                                                color: Theme.onSurface
                                            }
                                            Text {
                                                text: `${partCard.modelData.fstype || "unformatted"} • ${partCard.modelData.mountpoint || "Not mounted"}`
                                                font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall; color: Theme.onSurfaceVariant
                                                elide: Text.ElideMiddle; Layout.fillWidth: true
                                            }
                                        }

                                        KansoPillButton {
                                            visible: partCard.mounted && partCard.modelData.mountpoint !== "[SWAP]"
                                            variant: KansoPillButton.Variant.Tonal
                                            text: "Open in Files"
                                            materialIcon: "folder_open"
                                            onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-files", partCard.modelData.mountpoint])
                                        }

                                        KansoPillButton {
                                            visible: Boolean(partCard.modelData.fstype) && partCard.modelData.fstype !== "swap" && partCard.modelData.mountpoint !== "/"
                                            variant: partCard.mounted ? KansoPillButton.Variant.Tonal : KansoPillButton.Variant.Filled
                                            text: partCard.mounted ? "Unmount" : "Mount"
                                            materialIcon: partCard.mounted ? "eject" : "usb"
                                            onClicked: {
                                                const dev = "/dev/" + partCard.modelData.name;
                                                mountProc.cmd = ["udisksctl", partCard.mounted ? "unmount" : "mount", "-b", dev];
                                                mountProc.running = false;
                                                mountProc.running = true;
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 16
                                        Text { text: `Size: ${partCard.modelData.size || "-"}`; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                                        Text { text: `Filesystem: ${partCard.modelData.fstype || "N/A"}`; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                                        Text {
                                            Layout.fillWidth: true
                                            text: `UUID: ${partCard.modelData.uuid || "N/A"}`
                                            font.family: Theme.monoFont; font.pixelSize: 11; color: Theme.onSurfaceVariant
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    ColumnLayout {
                                        visible: partCard.mounted
                                        Layout.fillWidth: true
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: `${partCard.modelData.fsused || "0"} used of ${partCard.modelData.size || ""}`
                                                font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurface; Layout.fillWidth: true
                                            }
                                            Text {
                                                text: partCard.modelData["fsuse%"] || "0%"
                                                font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold
                                                color: partCard.usePct > 0.88 ? Theme.error : Theme.primary
                                            }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 8; radius: 4; color: Theme.surface
                                            Rectangle {
                                                width: Math.max(8, parent.width * Math.min(1, partCard.usePct))
                                                height: parent.height; radius: 4
                                                color: partCard.usePct > 0.88 ? Theme.error : Theme.primary
                                                Behavior on width {
                                                    NumberAnimation {
                                                        duration: KansoMotion.durationNormal
                                                        easing.type: Easing.BezierSpline
                                                        easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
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
            }
        }
    }
}
