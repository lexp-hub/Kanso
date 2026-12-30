import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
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

    property var monitors: []
    property string selectedMonitorName: ""
    property string applyError: ""
    property var _pendingApply: null

    readonly property int selectedMonitorIndex: {
        if (monitors.length === 0) return 0;
        const idx = monitors.findIndex(m => m.name === selectedMonitorName);
        return idx >= 0 ? idx : 0;
    }

    readonly property var activeMon: (monitors.length > 0 && selectedMonitorIndex < monitors.length)
        ? monitors[selectedMonitorIndex] : null

    readonly property string monitorName: activeMon?.name ?? ""
    readonly property string currentRes: activeMon ? `${activeMon.width}x${activeMon.height}` : ""
    readonly property real currentRefreshRate: activeMon?.refreshRate ?? 60.0
    readonly property real currentScale: activeMon?.scale ?? 1.0
    readonly property int currentTransform: activeMon?.transform ?? 0
    readonly property bool currentVrr: !!(activeMon?.vrr)
    readonly property bool currentDisabled: !!(activeMon?.disabled)
    readonly property bool currentIsInternal: activeMon ? activeMon.isInternal : true
    readonly property int enabledMonitorCount: monitors.filter(m => !m.disabled).length
    readonly property bool isLastEnabledMonitor: !!(activeMon && !activeMon.disabled && enabledMonitorCount <= 1)

    property int brightnessPct: 100
    property int externalBrightnessPct: 100
    property bool brightnessLoaded: false

    readonly property var scalePresets: [
        { displayName: Translation.tr("Auto"), value: "auto" },
        { displayName: "75%", value: 0.75 },
        { displayName: "100%", value: 1.0 },
        { displayName: "125%", value: 1.25 },
        { displayName: "150%", value: 1.5 },
        { displayName: "160%", value: 1.6 },
        { displayName: "175%", value: 1.75 },
        { displayName: "200%", value: 2.0 },
        { displayName: "225%", value: 2.25 },
        { displayName: "250%", value: 2.5 },
        { displayName: "300%", value: 3.0 }
    ]

    readonly property var scaleOptions: {
        const list = root.scalePresets.slice();
        if (root.activeMon && !root.activeMon.disabled) {
            const cur = Number(root.currentScale);
            const matched = list.some(opt => typeof opt.value === "number" && Math.abs(opt.value - cur) < 0.02);
            if (!matched && isFinite(cur) && cur > 0) {
                list.push({ displayName: `${Math.round(cur * 100)}% (${Translation.tr("Active")})`, value: cur });
                list.sort((a, b) => {
                    if (a.value === "auto") return -1;
                    if (b.value === "auto") return 1;
                    return Number(a.value) - Number(b.value);
                });
            }
        }
        return list;
    }

    readonly property int scaleDropdownIndex: {
        if (!root.activeMon) return 0;
        const cur = Number(root.currentScale);
        let idx = root.scaleOptions.findIndex(opt => typeof opt.value === "number" && Math.abs(opt.value - cur) < 0.02);
        return idx >= 0 ? idx : 0;
    }

    readonly property var resolutionOptions: {
        if (!activeMon) return [];
        const map = new Map();
        for (const m of (activeMon.modes || [])) {
            if (!map.has(m.res)) {
                map.set(m.res, { res: m.res, w: m.w, h: m.h });
            }
        }
        const arr = Array.from(map.values());
        arr.sort((a, b) => (b.w * b.h) - (a.w * a.h) || (b.w - a.w));
        return arr.map(r => ({ displayName: `${r.w} × ${r.h}`, value: r.res }));
    }

    readonly property int resolutionDropdownIndex: {
        const idx = root.resolutionOptions.findIndex(opt => opt.value === root.currentRes);
        return idx >= 0 ? idx : 0;
    }

    readonly property var hzOptions: {
        if (!activeMon) return [];
        const seen = new Set();
        const out = [];
        for (const m of (activeMon.modes || [])) {
            if (m.res !== root.currentRes) continue;
            if (seen.has(m.rateStr)) continue;
            seen.add(m.rateStr);
            const label = formatHz(m.rateNum) + " Hz";
            out.push({ displayName: label, value: m.rateStr, rateNum: m.rateNum });
        }
        out.sort((a, b) => b.rateNum - a.rateNum);
        return out;
    }

    readonly property string currentRateStr: {
        if (!activeMon || hzOptions.length === 0) return currentRefreshRate.toFixed(2);
        let best = hzOptions[0];
        let bestDiff = Math.abs(best.rateNum - currentRefreshRate);
        for (const opt of hzOptions) {
            const diff = Math.abs(opt.rateNum - currentRefreshRate);
            if (diff < bestDiff) {
                best = opt;
                bestDiff = diff;
            }
        }
        return best.value;
    }

    readonly property int hzDropdownIndex: {
        const idx = root.hzOptions.findIndex(opt => opt.value === root.currentRateStr);
        return idx >= 0 ? idx : 0;
    }

    readonly property string logicalResolutionText: {
        if (!activeMon) return "";
        const rotated = (activeMon.transform % 2) === 1;
        const rawW = rotated ? activeMon.height : activeMon.width;
        const rawH = rotated ? activeMon.width : activeMon.height;
        const s = Math.max(0.1, Number(activeMon.scale) || 1.0);
        const lw = Math.round(rawW / s);
        const lh = Math.round(rawH / s);
        return `${lw} × ${lh} (${Math.round(s * 100)}%)`;
    }

    readonly property var layoutTargetMon: {
        if (monitors.length < 2) return null;
        if (activeMon) {
            const anchor = findAnchorMonitor(activeMon.name);
            if (anchor && !activeMon.isInternal) return activeMon;
        }
        const firstOther = monitors.find(m => !m.isInternal);
        if (firstOther) return firstOther;
        if (activeMon) {
            const other = monitors.find(m => m.name !== activeMon.name);
            if (other) return other;
        }
        return monitors[1];
    }

    readonly property var layoutAnchorMon: {
        if (!layoutTargetMon) return null;
        return findAnchorMonitor(layoutTargetMon.name);
    }

    readonly property string activeLayoutMode: {
        if (!layoutTargetMon || layoutTargetMon.disabled) return "";
        if (layoutTargetMon.mirrorOf) return "mirror";
        return inferPosition(layoutTargetMon);
    }

    function formatHz(num) {
        const n = Number(num) || 0;
        if (Math.abs(n - Math.round(n)) < 0.01) return String(Math.round(n));
        return n.toFixed(2).replace(/\.?0+$/, "");
    }

    function logicalRect(mon) {
        const rotated = (mon.transform % 2) === 1;
        const rawW = rotated ? mon.height : mon.width;
        const rawH = rotated ? mon.width : mon.height;
        const s = Math.max(0.1, Number(mon.scale) || 1.0);
        return {
            x: Number(mon.x) || 0,
            y: Number(mon.y) || 0,
            w: rawW / s,
            h: rawH / s
        };
    }

    function findAnchorMonitor(excludeName) {
        const candidates = monitors.filter(m => m.name !== excludeName && !m.disabled && !m.mirrorOf);
        if (candidates.length === 0) return null;
        const internal = candidates.find(m => m.isInternal);
        if (internal) return internal;
        const atOrigin = candidates.find(m => m.x === 0 && m.y === 0);
        if (atOrigin) return atOrigin;
        return candidates[0];
    }

    function inferPosition(mon) {
        if (!mon) return "auto";
        if (mon.mirrorOf) return "auto";
        const anchor = findAnchorMonitor(mon.name);
        if (!anchor) return "auto";

        const mr = logicalRect(mon);
        const ar = logicalRect(anchor);
        const monRight = mr.x + mr.w;
        const monBottom = mr.y + mr.h;
        const anchorRight = ar.x + ar.w;
        const anchorBottom = ar.y + ar.h;

        if (monRight <= ar.x + 2) return "auto-left";
        if (mr.x >= anchorRight - 2) return "auto-right";
        if (monBottom <= ar.y + 2) return "auto-up";
        if (mr.y >= anchorBottom - 2) return "auto-down";

        const savedPos = DisplayService.getSavedPosition(mon.name);
        if (savedPos) return savedPos;
        return "auto";
    }

    function bestRateForResolution(mon, targetRes, preferredRateNum) {
        const candidates = (mon?.modes || []).filter(m => m.res === targetRes);
        if (candidates.length === 0) return String(Math.round(preferredRateNum) || 60);
        let closeMatch = null;
        let closeDiff = 9999;
        let highest = candidates[0];
        for (const c of candidates) {
            const diff = Math.abs(c.rateNum - preferredRateNum);
            if (diff < closeDiff) {
                closeDiff = diff;
                closeMatch = c;
            }
            if (c.rateNum > highest.rateNum) {
                highest = c;
            }
        }
        return (closeMatch && closeDiff <= 0.5) ? closeMatch.rateStr : highest.rateStr;
    }

    function _buildSpecFromMonitor(mon, overrides) {
        const opts = overrides || {};
        const targetRes = opts.res !== undefined ? opts.res : `${mon.width}x${mon.height}`;
        const targetRateStr = opts.rateStr !== undefined
            ? opts.rateStr
            : bestRateForResolution(mon, targetRes, mon.refreshRate);
        const mirrorVal = opts.mirror !== undefined ? opts.mirror : (mon.mirrorOf || "");
        const posVal = opts.position !== undefined
            ? opts.position
            : (mirrorVal ? "auto" : inferPosition(mon));
        const scaleVal = opts.scale !== undefined ? opts.scale : mon.scale;
        const transformVal = opts.transform !== undefined ? opts.transform : mon.transform;
        const vrrVal = opts.vrr !== undefined ? opts.vrr : (mon.vrr ? 1 : 0);
        const sdrVal = opts.sdrbrightness !== undefined ? opts.sdrbrightness : mon.sdrBrightness;

        return {
            output: mon.name,
            disabled: false,
            mode: opts.mode !== undefined ? opts.mode : `${targetRes}@${targetRateStr}`,
            position: posVal,
            scale: scaleVal,
            transform: transformVal,
            mirror: mirrorVal,
            includeVrr: !!mon.vrrCapable,
            vrr: vrrVal,
            sdrbrightness: sdrVal
        };
    }

    function applyMonitorSpec(mon, spec, opts) {
        if (!mon || !spec) return;
        const options = opts || {};
        const lua = DisplayService.buildMonitorLua(spec);
        if (!lua) return;

        root.applyError = "";
        root._pendingApply = {
            name: mon.name,
            description: mon.description || "",
            spec: spec,
            clearProfile: options.clearProfile === true,
            settleRefresh: options.settleRefresh === true
        };
        applyProc.command = ["hyprctl", "-i", "0", "eval", lua];
        applyProc.running = false;
        applyProc.running = true;
    }

    function applyActiveUpdate(overrides) {
        if (!activeMon || activeMon.disabled) return;
        const spec = _buildSpecFromMonitor(activeMon, overrides);
        applyMonitorSpec(activeMon, spec);
    }

    function applyLayout(layoutMode) {
        const target = root.layoutTargetMon;
        const anchor = root.layoutAnchorMon;
        if (!target || !anchor || target.disabled) return;

        if (layoutMode === "mirror") {
            const spec = _buildSpecFromMonitor(target, { mirror: anchor.name, position: "auto" });
            applyMonitorSpec(target, spec, { settleRefresh: true });
        } else {
            const spec = _buildSpecFromMonitor(target, { mirror: "", position: layoutMode });
            applyMonitorSpec(target, spec, { settleRefresh: !!target.mirrorOf });
        }
    }

    function toggleMonitorEnabled(enabled) {
        if (!activeMon) return;
        if (!enabled) {
            if (isLastEnabledMonitor) return;
            applyMonitorSpec(activeMon, { output: activeMon.name, disabled: true });
        } else {
            const saved = DisplayService.getSavedProfile(activeMon.name);
            const anchor = findAnchorMonitor(activeMon.name);
            const spec = (saved && !saved.disabled && saved.description === activeMon.description)
                ? {
                    output: activeMon.name,
                    disabled: false,
                    mode: saved.mode || "preferred",
                    position: saved.position || (anchor ? "auto-right" : "auto"),
                    scale: saved.scale !== undefined ? saved.scale : "auto",
                    transform: saved.transform ?? 0,
                    mirror: saved.mirror || "",
                    includeVrr: !!activeMon.vrrCapable,
                    vrr: saved.vrr ?? 0,
                    sdrbrightness: saved.sdrbrightness ?? 1.0
                }
                : {
                    output: activeMon.name,
                    disabled: false,
                    mode: "preferred",
                    position: anchor ? "auto-right" : "auto",
                    scale: activeMon.isInternal ? 1.5 : "auto",
                    transform: 0,
                    mirror: "",
                    includeVrr: !!activeMon.vrrCapable,
                    vrr: 0,
                    sdrbrightness: 1.0
                };
            applyMonitorSpec(activeMon, spec, { settleRefresh: true });
        }
    }

    function resetActiveMonitor() {
        if (!activeMon) return;
        const spec = {
            output: activeMon.name,
            disabled: false,
            mode: "preferred",
            position: "auto",
            scale: activeMon.isInternal ? 1.5 : "auto",
            transform: 0,
            mirror: "",
            includeVrr: !!activeMon.vrrCapable,
            vrr: 0,
            sdrbrightness: 1.0
        };
        applyMonitorSpec(activeMon, spec, { clearProfile: true, settleRefresh: true });
    }

    function refreshAll() {
        DisplayService.refreshProfiles();
        monProc.running = false;
        monProc.running = true;
        brightReadProc.running = false;
        brightReadProc.running = true;
    }

    onActiveMonChanged: {
        if (activeMon) {
            const pct = Math.round(Math.max(0.25, Math.min(1.0, activeMon.sdrBrightness)) * 100);
            root.externalBrightnessPct = pct;
        }
    }

    Component.onCompleted: {
        DisplayService.refreshProfiles();
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitoradded" || event.name === "monitoraddedv2"
                || event.name === "monitorremoved" || event.name === "monitorremovedv2"
                || event.name === "configreloaded") {
                monRefresh.restart();
            }
        }
    }

    Process {
        id: brightReadProc
        command: ["brightnessctl", "--class", "backlight", "-m"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(",");
                if (parts.length >= 4) {
                    const pct = parseInt(parts[3].replace("%", "")) || 100;
                    root.brightnessPct = Math.max(5, Math.min(100, pct));
                }
                root.brightnessLoaded = true;
            }
        }
    }

    Timer {
        id: brightDebounce
        interval: 40
        property int targetPct: 100
        onTriggered: Quickshell.execDetached(["brightnessctl", "--class", "backlight", "set", `${targetPct}%`])
    }

    Timer {
        id: sdrBrightDebounce
        interval: 120
        property int targetPct: 100
        onTriggered: {
            if (!root.activeMon || root.activeMon.disabled || root.activeMon.isInternal) return;
            const val = Math.round(Math.max(25, Math.min(100, targetPct))) / 100.0;
            root.applyActiveUpdate({ sdrbrightness: val });
        }
    }

    Process {
        id: monProc
        command: ["hyprctl", "-i", "0", "-j", "monitors", "all"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (!Array.isArray(parsed)) return;

                    const idToName = {};
                    for (const m of parsed) {
                        if (m.id !== undefined && m.name) {
                            idToName[String(m.id)] = m.name;
                        }
                    }

                    const list = [];
                    for (const m of parsed) {
                        const refreshRate = Number(m.refreshRate) || 60.0;
                        const hz = Math.round(refreshRate);
                        const activeRes = `${m.width || 0}x${m.height || 0}`;
                        const activeRateStr = refreshRate.toFixed(2);
                        const seen = new Set();
                        const modes = [];

                        for (const raw of (m.availableModes || [])) {
                            const cleaned = String(raw).trim().replace(/Hz$/i, "");
                            const parts = cleaned.split("@");
                            if (parts.length < 2) continue;
                            const resPart = parts[0].trim();
                            const ratePart = parts[1].trim();
                            const dimParts = resPart.split("x");
                            const w = parseInt(dimParts[0]) || 0;
                            const h = parseInt(dimParts[1]) || 0;
                            const rateNum = parseFloat(ratePart);
                            if (w <= 0 || h <= 0 || !isFinite(rateNum) || rateNum <= 0) continue;
                            const normRate = rateNum.toFixed(2);
                            const key = `${resPart}@${normRate}`;
                            if (seen.has(key)) continue;
                            seen.add(key);
                            modes.push({
                                res: resPart,
                                w: w,
                                h: h,
                                rateStr: normRate,
                                rateNum: rateNum,
                                modeStr: key
                            });
                        }

                        const activeKey = `${activeRes}@${activeRateStr}`;
                        if ((m.width || 0) > 0 && (m.height || 0) > 0 && !seen.has(activeKey)) {
                            modes.unshift({
                                res: activeRes,
                                w: m.width,
                                h: m.height,
                                rateStr: activeRateStr,
                                rateNum: refreshRate,
                                modeStr: activeKey
                            });
                        }

                        const rawMirror = (m.mirrorOf && m.mirrorOf !== "none") ? String(m.mirrorOf) : "";
                        const resolvedMirror = rawMirror ? (idToName[rawMirror] || rawMirror) : "";
                        const name = m.name || "";

                        list.push({
                            id: Number(m.id ?? 0),
                            name: name,
                            description: (m.description || "").trim(),
                            width: Number(m.width) || 0,
                            height: Number(m.height) || 0,
                            x: Number(m.x) || 0,
                            y: Number(m.y) || 0,
                            refreshRate: refreshRate,
                            hz: hz,
                            scale: Number(m.scale) || 1.0,
                            transform: Number(m.transform) || 0,
                            vrr: m.vrr === true || Number(m.vrr) > 0,
                            vrrCapable: !!(m.hardwareDetails && m.hardwareDetails.vrrCapable),
                            disabled: !!m.disabled,
                            mirrorOf: resolvedMirror,
                            sdrBrightness: Number(m.sdrBrightness) || 1.0,
                            isInternal: /^(eDP|LVDS|DSI)/i.test(name),
                            modes: modes
                        });
                    }

                    root.monitors = list;
                    root.applyError = "";
                    if (list.length > 0 && !list.some(m => m.name === root.selectedMonitorName)) {
                        root.selectedMonitorName = list[0].name;
                    }
                    if (root.activeMon) {
                        root.externalBrightnessPct = Math.round(
                            Math.max(0.25, Math.min(1.0, root.activeMon.sdrBrightness)) * 100
                        );
                    }
                } catch (e) {
                    root.applyError = Translation.tr("Failed to parse monitor list from Hyprland.");
                }
            }
        }
    }

    Process {
        id: applyProc
        property string _stdout: ""
        property string _stderr: ""

        onStarted: {
            _stdout = "";
            _stderr = "";
        }

        stdout: StdioCollector {
            onStreamFinished: applyProc._stdout = text.trim()
        }

        stderr: StdioCollector {
            onStreamFinished: applyProc._stderr = text.trim()
        }

        onExited: (exitCode) => {
            const out = applyProc._stdout;
            const err = applyProc._stderr;
            const hasErrText = /error|invalid|unknown/i.test(out) || err.length > 0;
            const failed = exitCode !== 0 || (out.length > 0 && out !== "ok") || hasErrText;

            const pending = root._pendingApply;
            root._pendingApply = null;

            if (failed) {
                root.applyError = err || out || `hyprctl eval failed (exit code ${exitCode})`;
            } else if (pending) {
                if (pending.clearProfile) {
                    DisplayService.clearProfile(pending.name);
                } else {
                    DisplayService.saveProfile(pending.name, pending.description, pending.spec);
                }
                if (pending.settleRefresh) {
                    settleRefresh.restart();
                }
            }
            monRefresh.restart();
        }
    }

    Timer {
        id: monRefresh
        interval: 350
        repeat: false
        onTriggered: {
            monProc.running = false;
            monProc.running = true;
        }
    }

    Timer {
        id: settleRefresh
        interval: 950
        repeat: false
        onTriggered: {
            monProc.running = false;
            monProc.running = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        // Error Banner (shown only if Hyprland reports an error)
        Rectangle {
            visible: root.applyError.length > 0
            Layout.fillWidth: true
            implicitHeight: errRow.implicitHeight + 20
            radius: Theme.radiusCard
            color: Theme.errorContainer

            RowLayout {
                id: errRow
                anchors.fill: parent
                anchors.margins: 10
                anchors.leftMargin: 16
                spacing: 12

                MaterialSymbol {
                    text: "error"
                    iconSize: 20
                    color: Theme.onErrorContainer
                }

                Text {
                    Layout.fillWidth: true
                    text: root.applyError
                    wrapMode: Text.WordWrap
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.bodyMedium
                    color: Theme.onErrorContainer
                }

                KansoIconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    materialIcon: "close"
                    onClicked: root.applyError = ""
                }
            }
        }

        // Visual Monitor Arrangement Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: cardInner.implicitHeight + 32
            radius: Theme.radiusCard
            color: Theme.surfaceContainerHigh

            RowLayout {
                id: cardInner
                anchors.fill: parent
                anchors.margins: 16
                spacing: 14

                Flow {
                    Layout.fillWidth: true
                    spacing: 12

                    Repeater {
                        model: root.monitors
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool selected: modelData.name === root.selectedMonitorName
                            width: 196
                            height: 112
                            radius: 14
                            opacity: modelData.disabled ? 0.58 : 1.0
                            color: selected ? Theme.secondaryContainer : Theme.surface
                            border.width: 2
                            border.color: selected ? Theme.primary : Theme.outlineVariant

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 16
                                spacing: 4
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.disabled
                                        ? "desktop_access_disabled"
                                        : (modelData.mirrorOf ? "cast" : "monitor")
                                    iconSize: 28
                                    color: selected ? Theme.onSecondaryContainer : Theme.primary
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: modelData.name
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: selected ? Theme.onSecondaryContainer : Theme.onSurface
                                }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: modelData.disabled
                                        ? Translation.tr("Disabled")
                                        : (modelData.mirrorOf
                                            ? `${Translation.tr("Mirrors")} ${modelData.mirrorOf}`
                                            : `${modelData.width}×${modelData.height} • ${root.formatHz(modelData.refreshRate)} Hz • ${Math.round(modelData.scale * 100)}%`)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: selected ? Qt.alpha(Theme.onSecondaryContainer, 0.85) : Theme.onSurfaceVariant
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedMonitorName = modelData.name
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignTop
                    spacing: 8

                    KansoPillButton {
                        Layout.fillWidth: true
                        text: Translation.tr("Refresh")
                        materialIcon: "refresh"
                        variant: KansoPillButton.Variant.Tonal
                        onClicked: root.refreshAll()
                    }

                    KansoPillButton {
                        Layout.fillWidth: true
                        enabled: !!root.activeMon
                        text: Translation.tr("Reset to Auto")
                        materialIcon: "restart_alt"
                        variant: KansoPillButton.Variant.Outlined
                        onClicked: root.resetActiveMonitor()
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Display Configuration")
            description: root.activeMon ? (root.activeMon.description || root.monitorName) : ""

            KansoActionRow {
                visible: root.monitors.length > 1
                iconName: "power_settings_new"
                title: Translation.tr("Enabled")
                subtitle: root.isLastEnabledMonitor
                    ? Translation.tr("Cannot disable the only active display")
                    : (root.currentDisabled
                        ? Translation.tr("Display is currently turned off")
                        : Translation.tr("Turn this display on or off"))
                KansoSwitch {
                    checked: !root.currentDisabled
                    enabled: !root.isLastEnabledMonitor
                    onToggled: (c) => root.toggleMonitorEnabled(c)
                }
            }

            KansoActionRow {
                iconName: "aspect_ratio"
                title: Translation.tr("Resolution")
                subtitle: Translation.tr("Display pixel dimensions")
                KansoDropdown {
                    controlled: true
                    enabled: !!(root.activeMon && !root.currentDisabled && root.resolutionOptions.length > 0)
                    model: root.resolutionOptions
                    currentIndex: root.resolutionDropdownIndex
                    onSelected: (idx, val) => {
                        if (!root.activeMon || !val) return;
                        const nextRate = root.bestRateForResolution(root.activeMon, val, root.currentRefreshRate);
                        root.applyActiveUpdate({ res: val, rateStr: nextRate });
                    }
                }
            }

            KansoActionRow {
                iconName: "speed"
                title: Translation.tr("Refresh Rate")
                subtitle: Translation.tr("Higher refresh rates make motion smoother")
                RowLayout {
                    spacing: 6
                    visible: root.hzOptions.length <= 4
                    Repeater {
                        model: root.hzOptions
                        KansoPillButton {
                            required property var modelData
                            enabled: !!(root.activeMon && !root.currentDisabled)
                            text: modelData.displayName
                            variant: modelData.value === root.currentRateStr ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyActiveUpdate({ rateStr: modelData.value })
                        }
                    }
                }
                KansoDropdown {
                    visible: root.hzOptions.length > 4
                    controlled: true
                    enabled: !!(root.activeMon && !root.currentDisabled)
                    model: root.hzOptions
                    currentIndex: root.hzDropdownIndex
                    onSelected: (idx, val) => {
                        if (!val) return;
                        root.applyActiveUpdate({ rateStr: val });
                    }
                }
            }

            KansoActionRow {
                iconName: "zoom_in"
                title: Translation.tr("Scale")
                subtitle: root.logicalResolutionText
                    ? `${Translation.tr("Effective workspace")}: ${root.logicalResolutionText}`
                    : Translation.tr("Adjust UI & text scaling on HiDPI screens")
                KansoDropdown {
                    controlled: true
                    enabled: !!(root.activeMon && !root.currentDisabled)
                    model: root.scaleOptions
                    currentIndex: root.scaleDropdownIndex
                    onSelected: (idx, val) => {
                        if (val === null || val === undefined) return;
                        root.applyActiveUpdate({ scale: val });
                    }
                }
            }

            KansoActionRow {
                iconName: "screen_rotation"
                title: Translation.tr("Orientation")
                KansoDropdown {
                    controlled: true
                    enabled: !!(root.activeMon && !root.currentDisabled)
                    model: [
                        { displayName: Translation.tr("Landscape (Normal)"), value: 0 },
                        { displayName: Translation.tr("Portrait Right (90°)"), value: 1 },
                        { displayName: Translation.tr("Landscape Flipped (180°)"), value: 2 },
                        { displayName: Translation.tr("Portrait Left (270°)"), value: 3 }
                    ]
                    currentIndex: Math.max(0, Math.min(3, root.currentTransform))
                    onSelected: (idx, val) => root.applyActiveUpdate({ transform: val })
                }
            }

            KansoActionRow {
                iconName: "sync"
                title: Translation.tr("Adaptive Sync (VRR)")
                subtitle: (root.activeMon && !root.activeMon.vrrCapable)
                    ? Translation.tr("Not supported by this display")
                    : Translation.tr("Reduce tearing and stutter in fullscreen apps")
                KansoSwitch {
                    checked: root.currentVrr
                    enabled: !!(root.activeMon && !root.currentDisabled && root.activeMon.vrrCapable)
                    onToggled: (c) => root.applyActiveUpdate({ vrr: c ? 1 : 0 })
                }
            }
        }

        KansoPreferenceGroup {
            visible: root.monitors.length > 1 && !!root.layoutTargetMon && !!root.layoutAnchorMon
            title: Translation.tr("Multiple Displays")

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: layoutCol.implicitHeight + 24
                radius: 16
                color: Theme.surfaceContainerHigh

                ColumnLayout {
                    id: layoutCol
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 12
                    anchors.bottomMargin: 12
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        MaterialSymbol {
                            text: "view_column_2"
                            iconSize: 22
                            color: Theme.primary
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: Translation.tr("Display Arrangement")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyLarge - 1
                                font.weight: Font.DemiBold
                                color: Theme.onSurface
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: root.layoutTargetMon && root.layoutAnchorMon
                                    ? (root.layoutTargetMon.mirrorOf
                                        ? `${root.layoutTargetMon.name} ${Translation.tr("mirrors")} ${root.layoutTargetMon.mirrorOf}`
                                        : `${Translation.tr("Position")} ${root.layoutTargetMon.name} ${Translation.tr("relative to")} ${root.layoutAnchorMon.name}`)
                                    : ""
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodySmall
                                color: Theme.onSurfaceVariant
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        KansoPillButton {
                            text: Translation.tr("Extend Right")
                            enabled: !!(root.layoutTargetMon && !root.layoutTargetMon.disabled)
                            variant: root.activeLayoutMode === "auto-right" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyLayout("auto-right")
                        }
                        KansoPillButton {
                            text: Translation.tr("Extend Left")
                            enabled: !!(root.layoutTargetMon && !root.layoutTargetMon.disabled)
                            variant: root.activeLayoutMode === "auto-left" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyLayout("auto-left")
                        }
                        KansoPillButton {
                            text: Translation.tr("Extend Above")
                            enabled: !!(root.layoutTargetMon && !root.layoutTargetMon.disabled)
                            variant: root.activeLayoutMode === "auto-up" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyLayout("auto-up")
                        }
                        KansoPillButton {
                            text: Translation.tr("Extend Below")
                            enabled: !!(root.layoutTargetMon && !root.layoutTargetMon.disabled)
                            variant: root.activeLayoutMode === "auto-down" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyLayout("auto-down")
                        }
                        KansoPillButton {
                            text: Translation.tr("Mirror")
                            enabled: !!(root.layoutTargetMon && !root.layoutTargetMon.disabled)
                            variant: root.activeLayoutMode === "mirror" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyLayout("mirror")
                        }
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Brightness & Night Light")
            description: Translation.tr("Adjust screen backlight and warm color temperature via hyprsunset.")

            KansoActionRow {
                iconName: "brightness_6"
                title: root.currentIsInternal ? Translation.tr("Screen Brightness") : Translation.tr("Software Brightness (SDR)")
                subtitle: root.activeMon
                    ? (root.currentIsInternal
                        ? `${Translation.tr("Built-in display backlight")} (${root.monitorName})`
                        : `${Translation.tr("Software SDR brightness for")} ${root.monitorName}`)
                    : ""
                KansoSlider {
                    from: root.currentIsInternal ? 5 : 25
                    to: 100
                    stepSize: 1
                    suffix: "%"
                    enabled: !!(root.activeMon && !root.currentDisabled)
                    value: root.currentIsInternal ? root.brightnessPct : root.externalBrightnessPct
                    onMoved: (v) => {
                        const pct = Math.round(v);
                        if (root.currentIsInternal) {
                            root.brightnessPct = pct;
                            brightDebounce.targetPct = pct;
                            brightDebounce.restart();
                        } else {
                            root.externalBrightnessPct = pct;
                            sdrBrightDebounce.targetPct = pct;
                            sdrBrightDebounce.restart();
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "nightlight"
                title: Translation.tr("Night Light")
                subtitle: Translation.tr("Shift display colors toward warmer tones")
                KansoSwitch {
                    checked: Hyprsunset.temperatureActive
                    onToggled: (c) => Hyprsunset.toggleTemperature(c)
                }
            }

            KansoActionRow {
                iconName: "thermostat"
                title: Translation.tr("Color Temperature")
                subtitle: Translation.tr("Lower Kelvin values make the screen warmer")
                KansoSlider {
                    from: 2500; to: 6500; stepSize: 100; suffix: "K"
                    value: Config.options.light.night.colorTemperature
                    onMoved: (v) => {
                        const k = Math.round(v);
                        Config.options.light.night.colorTemperature = k;
                        Hyprsunset.colorTemperature = k;
                        if (k >= 6400) Hyprsunset.toggleTemperature(false);
                        else Hyprsunset.toggleTemperature(true);
                    }
                }
            }
        }
    }
}
