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
    appTitle: "Kanso Mermaid"
    showNavRail: false

    property string codeText: "flowchart LR\n  A[Start] --> B{Decision}\n  B -->|Yes| C[Done]\n  B -->|No| D[Retry]"
    property string statusText: "Ready"
    property real canvasZoom: 1.0

    Process {
        id: exportProc
        property string payload: ""
        command: ["python3", "-c",
            "import sys, os, html\n" +
            "code = html.escape(sys.argv[1])\n" +
            "js_path = '/home/lex/Desktop/Kanso/assets/mermaid/mermaid.min.js'\n" +
            "js_tag = f'<script>{open(js_path).read()}</script>' if os.path.exists(js_path) else '<script src=\"https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js\"></script>'\n" +
            "out = f'''<!doctype html><html><body style=\"background:#2e3440;color:#eceff4;display:flex;justify-content:center;align-items:center;min-height:100vh;margin:0;padding:24px;\"><pre class=\"mermaid\">{code}</pre>{js_tag}<script>mermaid.initialize({{startOnLoad:true,theme:'dark'}});</script></body></html>'''\n" +
            "p = '/tmp/kanso-mermaid-preview.html'\n" +
            "open(p,'w').write(out)\n" +
            "print(p)\n",
            payload
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p) { Quickshell.execDetached(["xdg-open", p]); root.statusText = "Exported offline HTML: " + p; }
            }
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 12

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text {
                        text: "Mermaid Diagram Studio"
                        font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium
                        color: Theme.onSurface; Layout.fillWidth: true
                    }
                    KansoPillButton {
                        text: "Copy Code"
                        materialIcon: "content_copy"
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: { Quickshell.clipboardText = root.codeText; root.statusText = "Copied Mermaid source"; }
                    }
                    KansoPillButton {
                        text: "Export HTML"
                        materialIcon: "open_in_new"
                        variant: KansoPillButton.Variant.Filled
                        onClicked: { exportProc.payload = root.codeText; exportProc.running = false; exportProc.running = true; }
                    }
                }

                // Real Split-View (Editor Left + Live Canvas Preview Right)
                RowLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 12

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                        radius: Theme.radiusCard; color: Theme.surfaceContainer
                        ScrollView {
                            anchors.fill: parent; anchors.margins: 14
                            TextArea {
                                text: root.codeText
                                onTextChanged: { root.codeText = text; previewCanvas.requestPaint(); }
                                color: Theme.onSurface
                                selectionColor: Qt.alpha(Theme.primary, 0.35)
                                font.family: Theme.monoFont; font.pixelSize: 13
                                wrapMode: TextEdit.Wrap; background: null
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1
                        radius: Theme.radiusCard; color: Theme.surfaceContainerHigh
                        clip: true

                        Canvas {
                            id: previewCanvas
                            anchors.fill: parent
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.reset();
                                ctx.save();
                                ctx.translate(width / 2, height / 2);
                                ctx.scale(root.canvasZoom, root.canvasZoom);
                                ctx.translate(-width / 2, -height / 2);

                                const rawLines = root.codeText.split("\n").map(l => l.trim()).filter(Boolean);
                                const isTD = rawLines.length > 0 && /\b(TD|TB)\b/i.test(rawLines[0]);
                                const lines = rawLines.filter(l => !l.startsWith("flowchart") && !l.startsWith("graph") && !l.startsWith("%%"));

                                let nodes = [];
                                let seen = {};
                                let edges = [];
                                function ensureNode(id, rectLbl, roundLbl, diamLbl) {
                                    const shape = diamLbl ? "diamond" : (roundLbl ? "round" : "rect");
                                    const lbl = rectLbl || roundLbl || diamLbl || id;
                                    if (seen[id] === undefined) {
                                        seen[id] = nodes.length;
                                        nodes.push({ id: id, label: lbl, shape: shape, layer: 0 });
                                    } else {
                                        if (rectLbl || roundLbl || diamLbl) {
                                            nodes[seen[id]].label = lbl;
                                            nodes[seen[id]].shape = shape;
                                        }
                                    }
                                    return seen[id];
                                }

                                for (const ln of lines) {
                                    const m = ln.match(/([A-Za-z0-9_]+)(?:\[([^\]]+)\]|\(([^\)]+)\)|\{([^\}]+)\})?\s*[-=.]+>\s*(?:\|([^\|]+)\|)?\s*([A-Za-z0-9_]+)(?:\[([^\]]+)\]|\(([^\)]+)\)|\{([^\}]+)\})?/);
                                    if (m) {
                                        const u = ensureNode(m[1], m[2], m[3], m[4]);
                                        const v = ensureNode(m[6], m[7], m[8], m[9]);
                                        edges.push({ from: u, to: v, label: m[5] || "" });
                                    }
                                }

                                // Compute topological layers (BFS relaxation)
                                for (let step = 0; step < nodes.length; step++) {
                                    for (const ed of edges) {
                                        if (nodes[ed.to].layer <= nodes[ed.from].layer) {
                                            nodes[ed.to].layer = nodes[ed.from].layer + 1;
                                        }
                                    }
                                }

                                let byLayer = {};
                                let maxLayer = 0;
                                for (let i = 0; i < nodes.length; i++) {
                                    const ly = nodes[i].layer;
                                    if (ly > maxLayer) maxLayer = ly;
                                    if (!byLayer[ly]) byLayer[ly] = [];
                                    byLayer[ly].push(i);
                                }

                                const boxW = 122, boxH = 44, gapX = 56, gapY = 44;
                                const pos = new Array(nodes.length);
                                for (let ly = 0; ly <= maxLayer; ly++) {
                                    const group = byLayer[ly] || [];
                                    for (let k = 0; k < group.length; k++) {
                                        const idx = group[k];
                                        if (isTD) {
                                            const totalW = group.length * boxW + (group.length - 1) * gapX;
                                            const sx = (width - totalW) / 2;
                                            const sy = 56 + ly * (boxH + gapY);
                                            pos[idx] = { x: sx + k * (boxW + gapX), y: sy };
                                        } else {
                                            const totalW = (maxLayer + 1) * boxW + maxLayer * gapX;
                                            const sx = Math.max(24, (width - totalW) / 2) + ly * (boxW + gapX);
                                            const totalH = group.length * boxH + (group.length - 1) * gapY;
                                            const sy = Math.max(36, (height - totalH) / 2) + k * (boxH + gapY);
                                            pos[idx] = { x: sx, y: sy };
                                        }
                                    }
                                }

                                // Draw edges + arrowheads + labels
                                ctx.lineWidth = 2;
                                ctx.font = "600 11px sans-serif";
                                ctx.textAlign = "center"; ctx.textBaseline = "middle";
                                for (const ed of edges) {
                                    const p1 = pos[ed.from], p2 = pos[ed.to];
                                    const x1 = p1.x + (isTD ? boxW / 2 : boxW);
                                    const y1 = p1.y + (isTD ? boxH : boxH / 2);
                                    const x2 = p2.x + (isTD ? boxW / 2 : 0);
                                    const y2 = p2.y + (isTD ? 0 : boxH / 2);

                                    ctx.strokeStyle = Theme.primary.toString();
                                    ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke();

                                    // Arrowhead
                                    const ang = Math.atan2(y2 - y1, x2 - x1);
                                    const al = 8;
                                    ctx.fillStyle = Theme.primary.toString();
                                    ctx.beginPath();
                                    ctx.moveTo(x2, y2);
                                    ctx.lineTo(x2 - al * Math.cos(ang - 0.45), y2 - al * Math.sin(ang - 0.45));
                                    ctx.lineTo(x2 - al * Math.cos(ang + 0.45), y2 - al * Math.sin(ang + 0.45));
                                    ctx.closePath(); ctx.fill();

                                    if (ed.label) {
                                        const mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
                                        ctx.fillStyle = Theme.surfaceContainerHigh.toString();
                                        ctx.fillRect(mx - 18, my - 10, 36, 20);
                                        ctx.fillStyle = Theme.onSurfaceVariant.toString();
                                        ctx.fillText(ed.label, mx, my);
                                    }
                                }

                                // Draw nodes
                                ctx.font = "600 12px sans-serif";
                                for (let i = 0; i < nodes.length; i++) {
                                    const nd = nodes[i], p = pos[i];
                                    ctx.fillStyle = Theme.secondaryContainer.toString();
                                    ctx.strokeStyle = Theme.primary.toString();
                                    ctx.lineWidth = 1.5;
                                    if (nd.shape === "diamond") {
                                        const cx = p.x + boxW / 2, cy = p.y + boxH / 2;
                                        ctx.beginPath();
                                        ctx.moveTo(cx, p.y - 4);
                                        ctx.lineTo(p.x + boxW + 4, cy);
                                        ctx.lineTo(cx, p.y + boxH + 4);
                                        ctx.lineTo(p.x - 4, cy);
                                        ctx.closePath();
                                        ctx.fill(); ctx.stroke();
                                    } else {
                                        const r = nd.shape === "round" ? boxH / 2 : 12;
                                        ctx.beginPath(); ctx.roundedRect(p.x, p.y, boxW, boxH, r, r);
                                        ctx.fill(); ctx.stroke();
                                    }
                                    ctx.fillStyle = Theme.onSecondaryContainer.toString();
                                    ctx.fillText(nd.label, p.x + boxW / 2, p.y + boxH / 2);
                                }
                                ctx.restore();
                            }
                        }

                        // Zoom controls pill
                        Rectangle {
                            anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 12
                            implicitWidth: zRow.implicitWidth + 14; height: 36; radius: 18
                            color: Theme.surfaceContainerHighest
                            RowLayout {
                                id: zRow; anchors.centerIn: parent; spacing: 2
                                KansoIconButton {
                                    implicitWidth: 28; implicitHeight: 28; materialIcon: "remove"
                                    onClicked: { root.canvasZoom = Math.max(0.5, root.canvasZoom - 0.15); previewCanvas.requestPaint(); }
                                }
                                Text { text: Math.round(root.canvasZoom * 100) + "%"; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurface }
                                KansoIconButton {
                                    implicitWidth: 28; implicitHeight: 28; materialIcon: "add"
                                    onClicked: { root.canvasZoom = Math.min(2.0, root.canvasZoom + 0.15); previewCanvas.requestPaint(); }
                                }
                                KansoIconButton {
                                    implicitWidth: 28; implicitHeight: 28; materialIcon: "restart_alt"
                                    tooltip: "Reset Zoom"
                                    onClicked: { root.canvasZoom = 1.0; previewCanvas.requestPaint(); }
                                }
                            }
                        }
                    }
                }

                Text { text: root.statusText; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant; font.pixelSize: 12 }
            }
        }
    }
}
