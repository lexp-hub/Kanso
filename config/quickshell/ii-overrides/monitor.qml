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
    appTitle: "Kanso System Monitor"
    currentPage: 0

    property var cpuHist: []
    property var memHist: []
    property var swapHist: []
    property var rxHist: []
    property var txHist: []

    property real cpuPct: 0
    property string memText: "Loading..."
    property string memSub: ""
    property string netText: "↓ 0 B/s   ↑ 0 B/s"
    property string netSub: ""
    property real prevCpuTot: 0
    property real prevCpuIdle: 0
    property real prevRx: 0
    property real prevTx: 0
    property bool histLoaded: false

    property var processes: []
    property string procFilter: ""
    property string sortKey: "cpu" // "name" | "pid" | "state" | "cpu" | "mem"
    property bool sortAsc: false
    property int selectedPid: -1
    property string selectedName: ""
    property string procStatus: ""

    property var filesystems: []

    readonly property var sortedProcesses: {
        const q = procFilter.trim().toLowerCase();
        let arr = processes.filter(p => !q || p.name.toLowerCase().includes(q) || String(p.pid).includes(q));
        const d = sortAsc ? 1 : -1;
        arr.sort((a, b) => {
            if (sortKey === "name") return a.name.toLowerCase().localeCompare(b.name.toLowerCase()) * d;
            if (sortKey === "pid") return (a.pid - b.pid) * d;
            if (sortKey === "state") return a.state.localeCompare(b.state) * d;
            if (sortKey === "mem") return (a.memMb - b.memMb) * d;
            return (a.cpu - b.cpu) * d;
        });
        return arr;
    }

    function toggleSort(key) {
        if (sortKey === key) sortAsc = !sortAsc;
        else { sortKey = key; sortAsc = (key === "name" || key === "pid"); }
    }

    Timer {
        id: procStatusTimer
        interval: 2800
        onTriggered: root.procStatus = ""
    }

    function sendSignal(sig, label) {
        if (root.selectedPid <= 0) return;
        const pid = root.selectedPid;
        const name = root.selectedName || ("PID " + pid);
        Quickshell.execDetached(["kill", "-" + sig, String(pid)]);
        root.procStatus = label + ": " + name + " (" + pid + ")";
        procStatusTimer.restart();
        root.selectedPid = -1;
        root.selectedName = "";
        procRefreshDelay.restart();
    }

    Timer {
        id: procRefreshDelay
        interval: 250
        onTriggered: {
            procsProc.running = false;
            procsProc.running = true;
        }
    }

    function padHist(arr) {
        let a = (arr || []).slice(-60);
        while (a.length < 60) a.unshift(0);
        return a;
    }

    function fmtRate(bps) {
        if (bps >= 1048576) return (bps / 1048576).toFixed(2) + " MB/s";
        if (bps >= 1024) return (bps / 1024).toFixed(1) + " KB/s";
        return Math.round(bps) + " B/s";
    }

    function fmtBytes(b) {
        if (b >= 1073741824) return (b / 1073741824).toFixed(2) + " GiB";
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MiB";
        return Math.round(b / 1024) + " KiB";
    }

    Component.onCompleted: {
        cpuHist = padHist([]);
        memHist = padHist([]);
        swapHist = padHist([]);
        rxHist = padHist([]);
        txHist = padHist([]);
        histLoadProc.running = true;
    }

    Process {
        id: histLoadProc
        command: ["bash", "-c", "cat \"$HOME/.local/state/kanso/monitor_history.dat\" 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 5) {
                    const parseLine = l => l.split(",").map(x => parseFloat(x) || 0);
                    root.cpuHist = root.padHist(parseLine(lines[0]));
                    root.memHist = root.padHist(parseLine(lines[1]));
                    root.swapHist = root.padHist(parseLine(lines[2]));
                    root.rxHist = root.padHist(parseLine(lines[3]));
                    root.txHist = root.padHist(parseLine(lines[4]));
                    if (root.cpuHist.length > 0) root.cpuPct = root.cpuHist[root.cpuHist.length - 1];
                    if (root.rxHist.length > 0 && root.txHist.length > 0) {
                        root.netText = `↓ ${root.fmtRate(root.rxHist[root.rxHist.length - 1])}   ↑ ${root.fmtRate(root.txHist[root.txHist.length - 1])}`;
                    }
                }
                root.histLoaded = true;
            }
        }
    }

    Process {
        id: histSaveProc
        property string payload: ""
        command: ["bash", "-c", "mkdir -p \"$HOME/.local/state/kanso\" && printf '%s' \"$1\" > \"$HOME/.local/state/kanso/monitor_history.dat\"", "sh", payload]
    }

    Process {
        id: statsProc
        command: ["bash", "-c", "head -n1 /proc/stat; grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree):' /proc/meminfo; awk 'NR>2 && $1!=\"lo:\"{rx+=$2; tx+=$10} END{print \"NET\", rx+0, tx+0}' /proc/net/dev"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let memTot = 1, memAvail = 0, swapTot = 0, swapFree = 0;
                for (const line of lines) {
                    if (line.startsWith("cpu ")) {
                        const nums = line.trim().split(/\s+/).slice(1).map(n => parseFloat(n) || 0);
                        const tot = nums.reduce((a, b) => a + b, 0);
                        const idle = (nums[3] || 0) + (nums[4] || 0);
                        if (root.prevCpuTot > 0 && tot > root.prevCpuTot) {
                            const dt = tot - root.prevCpuTot;
                            const di = idle - root.prevCpuIdle;
                            root.cpuPct = Math.max(0, Math.min(100, ((dt - di) / dt) * 100));
                            let ch = root.cpuHist.slice(1); ch.push(root.cpuPct); root.cpuHist = ch;
                        }
                        root.prevCpuTot = tot;
                        root.prevCpuIdle = idle;
                    } else if (line.startsWith("MemTotal:")) {
                        memTot = parseFloat(line.split(/\s+/)[1]) / 1048576.0;
                    } else if (line.startsWith("MemAvailable:")) {
                        memAvail = parseFloat(line.split(/\s+/)[1]) / 1048576.0;
                    } else if (line.startsWith("SwapTotal:")) {
                        swapTot = parseFloat(line.split(/\s+/)[1]) / 1048576.0;
                    } else if (line.startsWith("SwapFree:")) {
                        swapFree = parseFloat(line.split(/\s+/)[1]) / 1048576.0;
                    } else if (line.startsWith("NET ")) {
                        const p = line.trim().split(/\s+/);
                        const rx = parseFloat(p[1]) || 0;
                        const tx = parseFloat(p[2]) || 0;
                        if (root.prevRx > 0) {
                            const drx = Math.max(0, (rx - root.prevRx) / 1.2);
                            const dtx = Math.max(0, (tx - root.prevTx) / 1.2);
                            let rh = root.rxHist.slice(1); rh.push(drx); root.rxHist = rh;
                            let th = root.txHist.slice(1); th.push(dtx); root.txHist = th;
                            root.netText = `↓ ${root.fmtRate(drx)}   ↑ ${root.fmtRate(dtx)}`;
                        }
                        root.prevRx = rx;
                        root.prevTx = tx;
                        root.netSub = `Total Received: ${root.fmtBytes(rx)}  •  Total Sent: ${root.fmtBytes(tx)}`;
                    }
                }
                const mu = Math.max(0, memTot - memAvail);
                const su = Math.max(0, swapTot - swapFree);
                const mp = Math.max(0, Math.min(100, (mu / Math.max(0.1, memTot)) * 100));
                const sp = swapTot > 0 ? Math.max(0, Math.min(100, (su / swapTot) * 100)) : 0;
                let mh = root.memHist.slice(1); mh.push(mp); root.memHist = mh;
                let sh = root.swapHist.slice(1); sh.push(sp); root.swapHist = sh;
                root.memText = `${mu.toFixed(2)} / ${memTot.toFixed(2)} GiB (${mp.toFixed(1)}%)`;
                root.memSub = `Memory: ${mu.toFixed(2)} GiB  •  Swap: ${su.toFixed(2)} / ${swapTot.toFixed(2)} GiB`;

                if (root.histLoaded) {
                    const fmt = a => a.map(v => v.toFixed(2)).join(",");
                    histSaveProc.payload = `${fmt(root.cpuHist)}\n${fmt(root.memHist)}\n${fmt(root.swapHist)}\n${fmt(root.rxHist)}\n${fmt(root.txHist)}\n`;
                    histSaveProc.running = true;
                }
            }
        }
    }

    Process {
        id: procsProc
        command: ["ps", "-eo", "pid=,comm=,stat=,pcpu=,rss=", "--sort=-pcpu"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const line of text.trim().split("\n")) {
                    const parts = line.trim().split(/\s+/);
                    if (parts.length >= 5) {
                        const pid = parseInt(parts[0]) || 0;
                        const rssMb = (parseFloat(parts[4]) || 0) / 1024.0;
                        list.push({
                            pid: pid,
                            name: parts[1],
                            state: parts[2].charAt(0),
                            cpu: parseFloat(parts[3]) || 0,
                            memMb: rssMb
                        });
                        if (list.length >= 90) break;
                    }
                }
                root.processes = list;
            }
        }
    }

    Process {
        id: fsProc
        command: ["df", "-BG", "-T", "-x", "tmpfs", "-x", "devtmpfs", "-x", "squashfs", "-x", "overlay"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                const lines = text.trim().split("\n").slice(1);
                for (const line of lines) {
                    const p = line.trim().split(/\s+/);
                    if (p.length >= 7) {
                        out.push({
                            dev: p[0],
                            fstype: p[1],
                            totalGb: parseFloat(p[2]) || 1,
                            usedGb: parseFloat(p[3]) || 0,
                            availGb: parseFloat(p[4]) || 0,
                            mount: p[6]
                        });
                    }
                }
                root.filesystems = out;
            }
        }
    }

    Timer {
        interval: 1200
        running: true
        repeat: true
        onTriggered: {
            if (!statsProc.running) statsProc.running = true;
            if (!procsProc.running) procsProc.running = true;
        }
    }

    pages: [
        { name: "Resources", icon: "monitoring", component: resPageComp },
        { name: "Processes", icon: "list_alt", component: procPageComp },
        { name: "File Systems", icon: "hard_drive", component: fsPageComp }
    ]

    component SmoothChart: Canvas {
        id: chart
        property var series: []
        property real maxVal: 100

        onSeriesChanged: requestPaint()
        onMaxValChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const pad = 6;
            const pw = Math.max(10, width - pad * 2);
            const ph = Math.max(10, height - pad * 2);

            ctx.strokeStyle = Qt.alpha(Theme.outlineVariant, 0.25);
            ctx.lineWidth = 1;
            for (let g = 1; g <= 3; g++) {
                const gy = pad + (ph * g) / 4;
                ctx.beginPath(); ctx.moveTo(pad, gy); ctx.lineTo(pad + pw, gy); ctx.stroke();
            }

            const maxV = Math.max(1, chart.maxVal);
            for (const s of chart.series) {
                const arr = s.data || [];
                if (arr.length < 2) continue;
                const step = pw / (arr.length - 1);
                const pts = arr.map((v, i) => ({
                    x: pad + i * step,
                    y: pad + ph - (Math.max(0, Math.min(maxV, v)) / maxV) * ph
                }));

                const grad = ctx.createLinearGradient(0, pad, 0, pad + ph);
                grad.addColorStop(0, Qt.alpha(s.color, 0.36));
                grad.addColorStop(1, Qt.alpha(s.color, 0.0));
                ctx.beginPath();
                ctx.moveTo(pts[0].x, pad + ph);
                ctx.lineTo(pts[0].x, pts[0].y);
                for (let i = 0; i < pts.length - 1; i++) {
                    const cx = (pts[i].x + pts[i + 1].x) * 0.5;
                    ctx.bezierCurveTo(cx, pts[i].y, cx, pts[i + 1].y, pts[i + 1].x, pts[i + 1].y);
                }
                ctx.lineTo(pts[pts.length - 1].x, pad + ph);
                ctx.closePath();
                ctx.fillStyle = grad;
                ctx.fill();

                ctx.beginPath();
                ctx.moveTo(pts[0].x, pts[0].y);
                for (let i = 0; i < pts.length - 1; i++) {
                    const cx = (pts[i].x + pts[i + 1].x) * 0.5;
                    ctx.bezierCurveTo(cx, pts[i].y, cx, pts[i + 1].y, pts[i + 1].x, pts[i + 1].y);
                }
                ctx.strokeStyle = s.color;
                ctx.lineWidth = 2.2;
                ctx.stroke();
            }
        }
    }

    Component {
        id: resPageComp
        Flickable {
            anchors.fill: parent
            contentHeight: resCol.implicitHeight + 32
            clip: true
            ColumnLayout {
                id: resCol
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 32
                y: 16
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 240
                        radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 16; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                MaterialSymbol { text: "memory"; iconSize: 20; color: Theme.primary }
                                Text { text: "CPU"; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium; color: Theme.onSurface; Layout.fillWidth: true }
                                Text { text: root.cpuPct.toFixed(1) + "%"; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium; color: Theme.primary }
                            }
                            SmoothChart {
                                Layout.fillWidth: true; Layout.fillHeight: true; maxVal: 100
                                series: [{ data: root.cpuHist, color: Theme.primary }]
                            }
                            Text { text: "Total CPU utilization: " + root.cpuPct.toFixed(1) + "%"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 240
                        radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 16; spacing: 8
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                MaterialSymbol { text: "memory_alt"; iconSize: 20; color: Theme.tertiary }
                                Text { text: "Memory"; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium; color: Theme.onSurface; Layout.fillWidth: true }
                                Text { text: root.memText; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: 13; color: Theme.tertiary }
                            }
                            SmoothChart {
                                Layout.fillWidth: true; Layout.fillHeight: true; maxVal: 100
                                series: [
                                    { data: root.memHist, color: Theme.tertiary },
                                    { data: root.swapHist, color: "#ebcb8b" }
                                ]
                            }
                            Text { text: root.memSub; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 230
                    radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 16; spacing: 8
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            MaterialSymbol { text: "lan"; iconSize: 20; color: Theme.success }
                            Text { text: "Network"; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium; color: Theme.onSurface; Layout.fillWidth: true }
                            Text { text: root.netText; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: 13; color: Theme.success }
                        }
                        SmoothChart {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            maxVal: {
                                let m = 1024;
                                for (const v of root.rxHist) if (v > m) m = v;
                                for (const v of root.txHist) if (v > m) m = v;
                                return m * 1.15;
                            }
                            series: [
                                { data: root.rxHist, color: Theme.success },
                                { data: root.txHist, color: "#ebcb8b" }
                            ]
                        }
                        Text { text: root.netSub; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurfaceVariant }
                    }
                }
            }
        }
    }

    Component {
        id: procPageComp
        Item {
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 12

                RowLayout {
                    Layout.fillWidth: true; spacing: 10

                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 40; radius: 20
                        color: Theme.surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                            MaterialSymbol { text: "search"; iconSize: 18; color: Theme.onSurfaceVariant }
                            TextInput {
                                Layout.fillWidth: true; color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium
                                text: root.procFilter; onTextChanged: root.procFilter = text; clip: true
                                Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "Search processes..."; color: Theme.onSurfaceVariant; font: parent.font; visible: !parent.text }
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 38
                        Layout.preferredWidth: Math.min(260, selText.implicitWidth + 24)
                        radius: 19
                        color: root.selectedPid > 0 || root.procStatus.length > 0 ? Theme.secondaryContainer : Theme.surfaceContainerHigh
                        Text {
                            id: selText
                            anchors.centerIn: parent
                            width: parent.width - 16
                            elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter
                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                            color: root.selectedPid > 0 || root.procStatus.length > 0 ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                            text: root.procStatus.length > 0
                                ? root.procStatus
                                : (root.selectedPid > 0 ? `${root.selectedName} (${root.selectedPid})` : "Select a process")
                        }
                    }

                    KansoPillButton {
                        text: "End Process"
                        variant: KansoPillButton.Variant.Tonal
                        enabled: root.selectedPid > 0
                        onClicked: {
                            confirmOverlay.pendingSig = "TERM";
                            confirmOverlay.pendingLabel = "Ended";
                            confirmOverlay.visible = true;
                        }
                    }

                    KansoPillButton {
                        text: "Kill"
                        variant: KansoPillButton.Variant.Danger
                        enabled: root.selectedPid > 0
                        onClicked: {
                            confirmOverlay.pendingSig = "KILL";
                            confirmOverlay.pendingLabel = "Killed";
                            confirmOverlay.visible = true;
                        }
                    }
                }

                Rectangle {
                    id: confirmOverlay
                    visible: false
                    Layout.fillWidth: true; implicitHeight: 68; radius: 18
                    color: Theme.errorContainer
                    property string pendingSig: "TERM"
                    property string pendingLabel: "Ended"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 12
                        MaterialSymbol { text: "warning"; iconSize: 22; color: Theme.onErrorContainer }
                        Text {
                            Layout.fillWidth: true
                            text: `${confirmOverlay.pendingSig === "KILL" ? "Force kill" : "Terminate"} "${root.selectedName}" (PID ${root.selectedPid})?`
                            font.family: Theme.fontFamily; font.weight: Font.DemiBold; color: Theme.onErrorContainer; elide: Text.ElideRight
                        }
                        KansoPillButton {
                            variant: KansoPillButton.Variant.Tonal; text: "Cancel"
                            onClicked: confirmOverlay.visible = false
                        }
                        KansoPillButton {
                            variant: KansoPillButton.Variant.Danger
                            text: confirmOverlay.pendingSig === "KILL" ? "Kill" : "End Process"
                            onClicked: {
                                confirmOverlay.visible = false;
                                root.sendSignal(confirmOverlay.pendingSig, confirmOverlay.pendingLabel);
                            }
                        }
                    }
                }

                // Clickable Sortable Column Header
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 32; radius: 10; color: Theme.surfaceContainer
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 12; spacing: 8
                        Repeater {
                            model: [
                                { label: "Process", key: "name", w: -1 },
                                { label: "PID", key: "pid", w: 72 },
                                { label: "State", key: "state", w: 54 },
                                { label: "% CPU", key: "cpu", w: 74 },
                                { label: "Memory", key: "mem", w: 88 }
                            ]
                            delegate: MouseArea {
                                required property var modelData
                                Layout.fillWidth: modelData.w < 0
                                Layout.preferredWidth: modelData.w > 0 ? modelData.w : 100
                                Layout.fillHeight: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSort(modelData.key)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label + (root.sortKey === modelData.key ? (root.sortAsc ? " ▲" : " ▼") : "")
                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold
                                    color: root.sortKey === modelData.key ? Theme.primary : Theme.onSurfaceVariant
                                }
                            }
                        }
                    }
                }

                ListView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 4
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    model: root.sortedProcesses
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isSelected: root.selectedPid === modelData.pid
                        width: ListView.view.width; height: 40; radius: 10
                        color: isSelected ? Theme.secondaryContainer : (rowMouse.containsMouse ? Theme.surfaceContainerHigh : "transparent")
                        border.width: isSelected ? 1.5 : 0; border.color: Theme.primary

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 12; spacing: 8
                            Text {
                                text: modelData.name; Layout.fillWidth: true; elide: Text.ElideRight
                                font.family: Theme.fontFamily; font.weight: isSelected ? Font.Bold : Font.Normal
                                color: isSelected ? Theme.onSecondaryContainer : Theme.onSurface
                            }
                            Text { text: String(modelData.pid); font.family: Theme.fontFamily; color: isSelected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant; Layout.preferredWidth: 72 }
                            Text { text: modelData.state; font.family: Theme.fontFamily; color: isSelected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant; Layout.preferredWidth: 54 }
                            Text { text: modelData.cpu.toFixed(1) + "%"; font.family: Theme.fontFamily; color: Theme.primary; font.weight: Font.DemiBold; Layout.preferredWidth: 74 }
                            Text { text: modelData.memMb.toFixed(1) + " MB"; font.family: Theme.fontFamily; color: isSelected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant; Layout.preferredWidth: 88 }
                        }

                        MouseArea {
                            id: rowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.selectedPid === modelData.pid) {
                                    root.selectedPid = -1; root.selectedName = "";
                                } else {
                                    root.selectedPid = modelData.pid; root.selectedName = modelData.name;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: fsPageComp
        Flickable {
            anchors.fill: parent
            contentHeight: fsCol.implicitHeight + 32
            clip: true
            ColumnLayout {
                id: fsCol
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width - 32, 760)
                y: 16
                spacing: 16

                KansoPreferenceGroup {
                    title: "Mounted File Systems"
                    Repeater {
                        model: root.filesystems
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true; implicitHeight: 74; radius: 16
                            color: Theme.surface
                            ColumnLayout {
                                anchors.fill: parent; anchors.margins: 14; spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: `${modelData.mount}  (${modelData.dev})`; font.family: Theme.fontFamily; font.weight: Font.DemiBold; color: Theme.onSurface; Layout.fillWidth: true }
                                    Text {
                                        text: `${modelData.usedGb.toFixed(1)} / ${modelData.totalGb.toFixed(1)} GiB (${modelData.availGb.toFixed(1)} GiB free • ${modelData.fstype})`
                                        font.family: Theme.fontFamily; color: Theme.primary; font.pixelSize: 12
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 8; radius: 4; color: Theme.surfaceContainerHighest
                                    Rectangle {
                                        height: parent.height; radius: 4; color: Theme.primary
                                        width: Math.max(8, parent.width * Math.min(1, modelData.usedGb / Math.max(1, modelData.totalGb)))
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
