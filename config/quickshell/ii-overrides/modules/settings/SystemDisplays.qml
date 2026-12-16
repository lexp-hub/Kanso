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

    property var monitors: []
    property int selectedMonitorIndex: 0
    readonly property var activeMon: (monitors.length > 0 && selectedMonitorIndex < monitors.length)
        ? monitors[selectedMonitorIndex] : null

    readonly property string monitorName: activeMon?.name ?? "eDP-1"
    readonly property string currentRes: activeMon ? `${activeMon.width}x${activeMon.height}` : "2880x1800"
    readonly property int currentHz: activeMon?.hz ?? 120
    readonly property real currentScale: activeMon?.scale ?? 1.5
    readonly property int currentTransform: activeMon?.transform ?? 0
    readonly property int currentVrr: activeMon?.vrr ?? 0

    property int brightnessPct: 100
    property bool brightnessLoaded: false

    readonly property var resolutionOptions: {
        const base = ["2880x1800", "2560x1600", "1920x1200", "1920x1080", "1680x1050", "1440x900", "1280x800", "1280x720"];
        const set = new Set();
        const out = [];
        if (activeMon) {
            for (const m of (activeMon.modes || [])) {
                const res = String(m.value || "").split("@")[0];
                if (res && !set.has(res)) {
                    set.add(res);
                    out.push({ displayName: res.replace("x", " × "), value: res });
                }
            }
        }
        for (const r of base) {
            if (!set.has(r)) {
                set.add(r);
                out.push({ displayName: r.replace("x", " × "), value: r });
            }
        }
        return out;
    }

    readonly property var hzOptions: {
        const base = [120, 90, 60];
        const set = new Set();
        const out = [];
        if (activeMon) {
            for (const m of (activeMon.modes || [])) {
                const parts = String(m.value || "").split("@");
                const hz = parseInt(parts[1] || "0");
                if (hz > 0 && !set.has(hz)) {
                    set.add(hz);
                    out.push({ displayName: `${hz} Hz`, value: hz });
                }
            }
        }
        for (const h of base) {
            if (!set.has(h)) {
                set.add(h);
                out.push({ displayName: `${h} Hz`, value: h });
            }
        }
        out.sort((a, b) => b.value - a.value);
        return out;
    }

    Process {
        id: brightReadProc
        command: ["brightnessctl", "-m"]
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
        onTriggered: Quickshell.execDetached(["brightnessctl", "set", `${targetPct}%`])
    }

    Process {
        id: monProc
        command: ["hyprctl", "-j", "monitors"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (!Array.isArray(parsed)) return;
                    const list = [];
                    for (const m of parsed) {
                        const hz = Math.round(m.refreshRate || 60);
                        const curMode = `${m.width}x${m.height}@${hz}`;
                        const seen = new Set();
                        const modes = [];
                        for (const raw of (m.availableModes || [])) {
                            const norm = String(raw).replace("Hz", "").replace(/\.00$/, "");
                            if (!seen.has(norm)) {
                                seen.add(norm);
                                const parts = norm.split("@");
                                const res = (parts[0] || norm).replace("x", " × ");
                                const rate = parts[1] ? ` (${parts[1]} Hz)` : "";
                                modes.push({ displayName: res + rate, value: norm });
                            }
                        }
                        if (!seen.has(curMode)) {
                            modes.unshift({ displayName: `${m.width} × ${m.height} (${hz} Hz)`, value: curMode });
                        }
                        list.push({
                            name: m.name || "eDP-1",
                            description: (m.description || "").trim(),
                            width: m.width || 2880,
                            height: m.height || 1800,
                            hz: hz,
                            mode: curMode,
                            scale: Number(m.scale) || 1.5,
                            transform: Number(m.transform) || 0,
                            vrr: Number(m.vrr) || 0,
                            modes: modes
                        });
                    }
                    root.monitors = list;
                    if (root.selectedMonitorIndex >= list.length) root.selectedMonitorIndex = 0;
                } catch (e) {}
            }
        }
    }

    Timer {
        id: monRefresh
        interval: 450
        onTriggered: monProc.running = true
    }

    function applyMonitor(res, hz, scale, transform, vrr) {
        const mode = `${res}@${hz}`;
        Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${monitorName},${mode},auto,${scale},transform,${transform}`]);
        Quickshell.execDetached(["hyprctl", "keyword", "misc:vrr", String(vrr)]);
        monRefresh.restart();
    }

    function applyLayout(layoutMode) {
        if (monitors.length < 2) return;
        const m0 = monitors[0].name;
        const m1 = monitors[1].name;
        const mode1 = `${monitors[1].width}x${monitors[1].height}@${monitors[1].hz}`;
        if (layoutMode === "extend-right") Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${m1},${mode1},auto-right,${monitors[1].scale}`]);
        else if (layoutMode === "extend-left") Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${m1},${mode1},auto-left,${monitors[1].scale}`]);
        else if (layoutMode === "mirror") Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${m1},${mode1},auto,${monitors[1].scale},mirror,${m0}`]);
        else if (layoutMode === "single") Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${m1},disable`]);
        monRefresh.restart();
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        // Visual Monitor Arrangement Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 156
            radius: Theme.radiusCard
            color: Theme.surfaceContainerHigh

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 14

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 12
                    Repeater {
                        model: root.monitors
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool selected: index === root.selectedMonitorIndex
                            width: 176
                            height: 112
                            radius: 14
                            color: selected ? Theme.secondaryContainer : Theme.surface
                            border.width: 2
                            border.color: selected ? Theme.primary : Theme.outlineVariant

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 16
                                spacing: 4
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "monitor"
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
                                    text: `${modelData.width}×${modelData.height} • ${modelData.hz} Hz • ${Math.round(modelData.scale * 100)}%`
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: selected ? Qt.alpha(Theme.onSecondaryContainer, 0.85) : Theme.onSurfaceVariant
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedMonitorIndex = index
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                KansoPillButton {
                    text: Translation.tr("Refresh")
                    materialIcon: "refresh"
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: { monProc.running = true; brightReadProc.running = true; }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Display Configuration")
            description: root.activeMon ? (root.activeMon.description || root.monitorName) : ""

            KansoActionRow {
                iconName: "aspect_ratio"
                title: Translation.tr("Resolution")
                subtitle: Translation.tr("Display pixel dimensions")
                KansoDropdown {
                    model: root.resolutionOptions
                    currentIndex: {
                        const idx = root.resolutionOptions.findIndex(m => m.value === root.currentRes);
                        return idx !== -1 ? idx : 0;
                    }
                    onSelected: (idx, val) => root.applyMonitor(val, root.currentHz, root.currentScale, root.currentTransform, root.currentVrr)
                }
            }

            KansoActionRow {
                iconName: "speed"
                title: Translation.tr("Refresh Rate")
                subtitle: Translation.tr("Higher refresh rates make motion smoother")
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: root.hzOptions.slice(0, 4)
                        KansoPillButton {
                            required property var modelData
                            text: modelData.displayName
                            variant: modelData.value === root.currentHz ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyMonitor(root.currentRes, modelData.value, root.currentScale, root.currentTransform, root.currentVrr)
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "zoom_in"
                title: Translation.tr("Scale")
                subtitle: Translation.tr("Adjust UI & text scaling on HiDPI screens")
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: [
                            { label: "100%", val: 1.0 },
                            { label: "125%", val: 1.25 },
                            { label: "150%", val: 1.5 },
                            { label: "175%", val: 1.75 },
                            { label: "200%", val: 2.0 }
                        ]
                        KansoPillButton {
                            required property var modelData
                            text: modelData.label
                            variant: Math.abs(modelData.val - root.currentScale) < 0.05 ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyMonitor(root.currentRes, root.currentHz, modelData.val, root.currentTransform, root.currentVrr)
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "screen_rotation"
                title: Translation.tr("Orientation")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Landscape (Normal)"), value: 0 },
                        { displayName: Translation.tr("Portrait Right (90°)"), value: 1 },
                        { displayName: Translation.tr("Landscape Flipped (180°)"), value: 2 },
                        { displayName: Translation.tr("Portrait Left (270°)"), value: 3 }
                    ]
                    currentIndex: root.currentTransform
                    onSelected: (idx, val) => root.applyMonitor(root.currentRes, root.currentHz, root.currentScale, val, root.currentVrr)
                }
            }

            KansoActionRow {
                iconName: "sync"
                title: Translation.tr("Adaptive Sync (VRR)")
                subtitle: Translation.tr("Reduce tearing and stutter in fullscreen apps")
                KansoSwitch {
                    checked: root.currentVrr > 0
                    onToggled: (c) => root.applyMonitor(root.currentRes, root.currentHz, root.currentScale, root.currentTransform, c ? 1 : 0)
                }
            }
        }

        KansoPreferenceGroup {
            visible: root.monitors.length > 1
            title: Translation.tr("Multiple Displays")

            KansoActionRow {
                iconName: "view_column_2"
                title: Translation.tr("Display Arrangement")
                RowLayout {
                    spacing: 6
                    KansoPillButton { text: Translation.tr("Extend Right"); variant: KansoPillButton.Variant.Tonal; onClicked: root.applyLayout("extend-right") }
                    KansoPillButton { text: Translation.tr("Extend Left"); variant: KansoPillButton.Variant.Tonal; onClicked: root.applyLayout("extend-left") }
                    KansoPillButton { text: Translation.tr("Mirror"); variant: KansoPillButton.Variant.Tonal; onClicked: root.applyLayout("mirror") }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Brightness & Night Light")
            description: Translation.tr("Adjust screen backlight and warm color temperature via hyprsunset.")

            KansoActionRow {
                iconName: "brightness_6"
                title: Translation.tr("Screen Brightness")
                KansoSlider {
                    from: 5; to: 100; stepSize: 1; suffix: "%"
                    value: root.brightnessPct
                    onMoved: (v) => {
                        root.brightnessPct = Math.round(v);
                        brightDebounce.targetPct = root.brightnessPct;
                        brightDebounce.restart();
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
