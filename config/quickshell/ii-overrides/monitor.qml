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
    appTitle: "Kanso System Monitor"
    currentPage: 0

    // Persistent 60-point history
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

    property var processes: []
    property string procFilter: ""
    property int selectedPid: -1
    property string selectedName: ""
    property string procStatus: ""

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
            procProc.running = false;
            procProc.running = true;
        }
    }

    property var filesystems: []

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

    // Load saved history on startup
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
                }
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

                const fmt = a => a.map(v => v.toFixed(2)).join(",");
                histSaveProc.payload = `${fmt(root.cpuHist)}\n${fmt(root.memHist)}\n${fmt(root.swapHist)}\n${fmt(root.rxHist)}\n${fmt(root.txHist)}\n`;
                histSaveProc.running = true;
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
                        const tot = parseFloat(p[2]) || 1;
                        const used = parseFloat(p[3]) || 0;
                        const avail = parseFloat(p[4]) || 0;
                        out.push({
                            dev: p[0],
                            fstype: p[1],
                            totalGb: tot,
                            usedGb: used,
                            availGb: avail,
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

    // Smooth Chart Component
    component SmoothChart: Canvas {
        id: chart
        property var series: [] // [{ data: [], color: "#88c0d0" }]
        property real maxVal: 100
        property real hoverX: -1

        onSeriesChanged: requestPaint()
        onMaxValChanged: requestPaint()

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: (m) => { chart.hoverX = m.x; chart.requestPaint(); }
            onExited: { chart.hoverX = -1; chart.requestPaint(); }
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const pad = 6;
            const pw = Math.max(10, width - pad * 2);
            const ph = Math.max(10, height - pad * 2);

            // Subtle horizontal grid
            ctx.strokeStyle = Qt.rgba(0.85, 0.87, 0.91, 0.08);
            ctx.lineWidth = 1;
            for (let g = 1; g <= 3; g++) {
                const gy = pad + (ph * g) / 4;
                ctx.beginPath();
                ctx.moveTo(pad, gy);
                ctx.lineTo(pad + pw, gy);
                ctx.stroke();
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

                // Area fill
                const grad = ctx.createLinearGradient(0, pad, 0, pad + ph);
                grad.addColorStop(0, Qt.alpha(s.color, 0.30));
                grad.addColorStop(1, Qt.alpha(s.color, 0.02));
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

                // Stroke line
                ctx.beginPath();
                ctx.moveTo(pts[0].x, pts[0].y);
                for (let i = 0; i < pts.length - 1; i++) {
                    const cx = (pts[i].x + pts[i + 1].x) * 0.5;
                    ctx.bezierCurveTo(cx, pts[i].y, cx, pts[i + 1].y, pts[i + 1].x, pts[i + 1].y);
                }
                ctx.strokeStyle = s.color;
                ctx.lineWidth = 2;
                ctx.stroke();
            }
        }
    }

    Component {
        id: resPageComp
        ContentPage {
            forceWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // CPU Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 230
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            MaterialSymbol { text: "memory"; iconSize: 20; color: Appearance.colors.colPrimary }
                            StyledText { text: "CPU"; font.weight: Font.DemiBold; font.pixelSize: Appearance.font.pixelSize.normal; Layout.fillWidth: true; elide: Text.ElideRight }
                            StyledText { text: root.cpuPct.toFixed(1) + "%"; font.weight: Font.Bold; color: Appearance.colors.colPrimary }
                        }
                        SmoothChart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            maxVal: 100
                            series: [{ data: root.cpuHist, color: Appearance.colors.colPrimary }]
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: "Total CPU utilization: " + root.cpuPct.toFixed(1) + "%"
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // Memory Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 230
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            MaterialSymbol { text: "memory_alt"; iconSize: 20; color: Appearance.m3colors.m3tertiary }
                            StyledText { text: "Memory"; font.weight: Font.DemiBold; font.pixelSize: Appearance.font.pixelSize.normal; Layout.fillWidth: true; elide: Text.ElideRight }
                            StyledText { text: root.memText; font.weight: Font.Bold; color: Appearance.m3colors.m3tertiary; elide: Text.ElideRight }
                        }
                        SmoothChart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            maxVal: 100
                            series: [
                                { data: root.memHist, color: Appearance.m3colors.m3tertiary },
                                { data: root.swapHist, color: "#ebcb8b" }
                            ]
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: root.memSub
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }

            // Network Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 220
                radius: 12
                color: Appearance.m3colors.m3surfaceContainerHigh
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        MaterialSymbol { text: "lan"; iconSize: 20; color: "#a3be8c" }
                        StyledText { text: "Network"; font.weight: Font.DemiBold; font.pixelSize: Appearance.font.pixelSize.normal; Layout.fillWidth: true; elide: Text.ElideRight }
                        StyledText { text: root.netText; font.weight: Font.Bold; color: "#a3be8c"; elide: Text.ElideRight }
                    }
                    SmoothChart {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        maxVal: {
                            let m = 1024;
                            for (const v of root.rxHist) if (v > m) m = v;
                            for (const v of root.txHist) if (v > m) m = v;
                            return m * 1.15;
                        }
                        series: [
                            { data: root.rxHist, color: "#a3be8c" },
                            { data: root.txHist, color: "#ebcb8b" }
                        ]
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.netSub
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }

    Component {
        id: procPageComp
        Item {
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 38
                        radius: Appearance.rounding.full
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8
                            MaterialSymbol { text: "search"; iconSize: 18; color: Appearance.colors.colSubtext }
                            TextInput {
                                id: procSearch
                                Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.small
                                text: root.procFilter
                                onTextChanged: root.procFilter = text
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search processes..."
                                    color: Appearance.colors.colSubtext
                                    font: parent.font
                                    visible: !parent.text
                                }
                            }
                        }
                    }

                    // Clear selection / feedback pill
                    Rectangle {
                        Layout.preferredHeight: 38
                        Layout.preferredWidth: Math.min(280, selText.implicitWidth + 24)
                        radius: 10
                        color: root.procStatus.length > 0
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                            : (root.selectedPid > 0 ? Qt.alpha(Appearance.colors.colPrimary, 0.16) : Appearance.m3colors.m3surfaceContainer)
                        border.width: root.selectedPid > 0 ? 1 : 0
                        border.color: Appearance.colors.colPrimary

                        StyledText {
                            id: selText
                            anchors.centerIn: parent
                            width: parent.width - 16
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: root.selectedPid > 0 ? Font.DemiBold : Font.Normal
                            color: root.selectedPid > 0 || root.procStatus.length > 0
                                ? Appearance.colors.colOnLayer0
                                : Appearance.colors.colSubtext
                            text: root.procStatus.length > 0
                                ? root.procStatus
                                : (root.selectedPid > 0
                                    ? ("Selected: " + root.selectedName + " (" + root.selectedPid + ")")
                                    : "Click a process to select")
                        }
                    }

                    // Solid flat End Process button
                    Rectangle {
                        id: endBtn
                        implicitWidth: 118
                        implicitHeight: 38
                        radius: 10
                        opacity: root.selectedPid > 0 ? 1.0 : 0.45
                        color: root.selectedPid <= 0
                            ? Appearance.m3colors.m3surfaceContainerHigh
                            : (endMouse.pressed ? "#3b4252" : (endMouse.containsMouse ? "#5e6a82" : "#4c566a"))

                        StyledText {
                            anchors.centerIn: parent
                            text: "End Process"
                            color: root.selectedPid > 0 ? "#eceff4" : Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: endMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.selectedPid > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.sendSignal("TERM", "Ended")
                        }
                    }

                    // Solid flat Kill button (no weird border/glow)
                    Rectangle {
                        id: killBtn
                        implicitWidth: 88
                        implicitHeight: 38
                        radius: 10
                        opacity: root.selectedPid > 0 ? 1.0 : 0.45
                        color: root.selectedPid <= 0
                            ? Appearance.m3colors.m3surfaceContainerHigh
                            : (killMouse.pressed ? "#a44d56" : (killMouse.containsMouse ? "#d07079" : "#bf616a"))

                        StyledText {
                            anchors.centerIn: parent
                            text: "Kill"
                            color: root.selectedPid > 0 ? "#eceff4" : Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                        }

                        MouseArea {
                            id: killMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.selectedPid > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.sendSignal("KILL", "Killed")
                        }
                    }
                }

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 16
                    Layout.rightMargin: 12
                    StyledText { text: "Process"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.fillWidth: true }
                    StyledText { text: "PID"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.preferredWidth: 70 }
                    StyledText { text: "State"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.preferredWidth: 50 }
                    StyledText { text: "% CPU"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.preferredWidth: 70 }
                    StyledText { text: "Memory"; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; Layout.preferredWidth: 85 }
                }

                ListView {
                    id: procListView
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    property real savedY: 0
                    onContentYChanged: {
                        if (!rebuilding) savedY = contentY;
                    }
                    property bool rebuilding: false
                    onModelChanged: {
                        rebuilding = true;
                        contentY = Math.min(savedY, Math.max(0, contentHeight - height));
                        rebuilding = false;
                    }
                    model: root.processes.filter(p => {
                        const q = root.procFilter.trim().toLowerCase();
                        return !q || p.name.toLowerCase().includes(q) || String(p.pid).includes(q);
                    })
                    delegate: Rectangle {
                        id: procRow
                        required property var modelData
                        readonly property bool isSelected: root.selectedPid === modelData.pid
                        width: ListView.view.width
                        height: 38
                        radius: 8
                        color: isSelected
                            ? Qt.alpha(Appearance.colors.colPrimary, 0.26)
                            : (rowMouse.containsMouse ? Qt.alpha(Appearance.colors.colOnLayer0, 0.06) : "transparent")
                        border.width: isSelected ? 1.5 : 0
                        border.color: isSelected ? Appearance.colors.colPrimary : "transparent"

                        Rectangle {
                            anchors {
                                left: parent.left
                                top: parent.top
                                bottom: parent.bottom
                                topMargin: 6
                                bottomMargin: 6
                                leftMargin: 4
                            }
                            width: 4
                            radius: 2
                            color: Appearance.colors.colPrimary
                            visible: procRow.isSelected
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 12
                            spacing: 6
                            MaterialSymbol {
                                text: "check_circle"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                                visible: procRow.isSelected
                            }
                            StyledText {
                                text: modelData.name
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.weight: procRow.isSelected ? Font.Bold : Font.Normal
                                color: procRow.isSelected ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                            }
                            StyledText { text: String(modelData.pid); color: Appearance.colors.colSubtext; Layout.preferredWidth: 70 }
                            StyledText { text: modelData.state; color: Appearance.colors.colSubtext; Layout.preferredWidth: 50 }
                            StyledText { text: modelData.cpu.toFixed(1) + "%"; color: Appearance.colors.colPrimary; font.weight: Font.DemiBold; Layout.preferredWidth: 70 }
                            StyledText { text: modelData.memMb.toFixed(1) + " MB"; color: Appearance.colors.colSubtext; Layout.preferredWidth: 85 }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.selectedPid === modelData.pid) {
                                    root.selectedPid = -1;
                                    root.selectedName = "";
                                } else {
                                    root.selectedPid = modelData.pid;
                                    root.selectedName = modelData.name;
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
        ContentPage {
            forceWidth: false
            ContentSection {
                icon: "hard_drive"
                title: "Mounted File Systems"
                Repeater {
                    model: root.filesystems
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 74
                        radius: Appearance.rounding.normal
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                StyledText { text: `${modelData.mount}  (${modelData.dev})`; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                StyledText {
                                    text: `${modelData.usedGb.toFixed(1)} / ${modelData.totalGb.toFixed(1)} GiB (${modelData.availGb.toFixed(1)} GiB free • ${modelData.fstype})`
                                    color: Appearance.colors.colPrimary
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 8
                                radius: Appearance.rounding.full
                                color: Appearance.m3colors.m3surfaceContainerHighest
                                Rectangle {
                                    height: parent.height
                                    radius: Appearance.rounding.full
                                    color: Appearance.colors.colPrimary
                                    width: parent.width * Math.min(1, modelData.usedGb / Math.max(1, modelData.totalGb))
                                    Behavior on width {
                                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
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
