import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    property var monitors: []
    property int selectedMonitorIndex: 0
    readonly property var activeMon: (monitors.length > 0 && selectedMonitorIndex < monitors.length)
        ? monitors[selectedMonitorIndex]
        : null

    readonly property string monitorName: activeMon?.name ?? "eDP-1"
    readonly property string currentRes: activeMon ? `${activeMon.width}x${activeMon.height}` : "2880x1800"
    readonly property int currentHz: activeMon?.hz ?? 120
    readonly property real currentScale: activeMon?.scale ?? 1.5
    readonly property int currentTransform: activeMon?.transform ?? 0
    readonly property int currentVrr: activeMon?.vrr ?? 0

    property int brightnessPct: 100
    property bool brightnessLoaded: false

    readonly property var resolutionOptions: {
        const base = [
            "2880x1800",
            "2560x1600",
            "1920x1200",
            "1920x1080",
            "1680x1050",
            "1440x900",
            "1280x800",
            "1280x720"
        ];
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
                    brightnessPct = Math.max(1, Math.min(100, pct));
                }
                brightnessLoaded = true;
            }
        }
    }

    Timer {
        id: brightDebounce
        interval: 40
        property int targetPct: 100
        onTriggered: {
            Quickshell.execDetached(["brightnessctl", "set", `${targetPct}%`]);
        }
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
                            modes.unshift({
                                displayName: `${m.width} × ${m.height} (${hz} Hz)`,
                                value: curMode
                            });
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
                    monitors = list;
                    if (selectedMonitorIndex >= list.length) {
                        selectedMonitorIndex = 0;
                    }
                } catch (e) {
                    console.warn("[SystemDisplays] Failed to parse hyprctl monitors:", e);
                }
            }
        }
    }

    function applyMonitor(res, hz, scale, transform, vrr) {
        const mode = `${res}@${hz}`;
        const luaMonitor = `hl.monitor({ output = "${monitorName}", mode = "${mode}", position = "auto", scale = ${scale}, transform = ${transform} })`;
        const luaVrr = `hl.config({ misc = { vrr = ${vrr} } })`;
        Quickshell.execDetached(["hyprctl", "eval", luaMonitor]);
        Quickshell.execDetached(["hyprctl", "eval", luaVrr]);
        monRefresh.restart();
    }

    function applyLayout(layoutMode) {
        if (monitors.length < 2) return;
        const m0 = monitors[0].name;
        const m1 = monitors[1].name;
        const mode1 = `${monitors[1].width}x${monitors[1].height}@${monitors[1].hz}`;
        let cmd = "";
        if (layoutMode === "extend-right") {
            cmd = `hl.monitor({ output = "${m1}", mode = "${mode1}", position = "auto-right", scale = ${monitors[1].scale} })`;
        } else if (layoutMode === "extend-left") {
            cmd = `hl.monitor({ output = "${m1}", mode = "${mode1}", position = "auto-left", scale = ${monitors[1].scale} })`;
        } else if (layoutMode === "mirror") {
            cmd = `hl.monitor({ output = "${m1}", mode = "${mode1}", position = "auto", scale = ${monitors[1].scale}, mirror = "${m0}" })`;
        } else if (layoutMode === "single") {
            cmd = `hl.monitor({ output = "${m1}", disabled = true })`;
        }
        if (cmd) {
            Quickshell.execDetached(["hyprctl", "eval", cmd]);
            monRefresh.restart();
        }
    }

    ContentSection {
        icon: "monitor"
        title: Translation.tr("Displays")
        Layout.fillWidth: true

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            StyledComboBox {
                visible: monitors.length > 1
                Layout.fillWidth: true
                buttonIcon: "desktop_windows"
                textRole: "label"
                model: monitors.map(m => ({
                    label: m.description ? `${m.name} — ${m.description}` : m.name
                }))
                currentIndex: selectedMonitorIndex
                onActivated: index => selectedMonitorIndex = index
            }

            StyledText {
                visible: monitors.length <= 1
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: activeMon
                    ? `${activeMon.name}  •  ${activeMon.width}×${activeMon.height} @ ${activeMon.hz} Hz  •  ${activeMon.scale}x`
                    : Translation.tr("Detecting display...")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colPrimary
            }

            RippleButtonWithIcon {
                implicitWidth: 115
                buttonRadius: Appearance.rounding.small
                materialIcon: "refresh"
                mainText: Translation.tr("Refresh")
                onClicked: {
                    monProc.running = true;
                    brightReadProc.running = true;
                }
            }
        }

        ConfigRow {
            uniform: true
            ContentSubsection {
                title: Translation.tr("Resolution")
                Layout.fillWidth: true

                StyledComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "aspect_ratio"
                    textRole: "displayName"
                    model: resolutionOptions
                    currentIndex: {
                        const idx = resolutionOptions.findIndex(m => m.value === currentRes);
                        return idx !== -1 ? idx : 0;
                    }
                    onActivated: index => applyMonitor(resolutionOptions[index].value, currentHz, currentScale, currentTransform, currentVrr)
                }
            }

            ContentSubsection {
                title: Translation.tr("Refresh Rate")
                Layout.fillWidth: true

                StyledComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "speed"
                    textRole: "displayName"
                    model: hzOptions
                    currentIndex: {
                        const idx = hzOptions.findIndex(m => m.value === currentHz);
                        return idx !== -1 ? idx : 0;
                    }
                    onActivated: index => applyMonitor(currentRes, hzOptions[index].value, currentScale, currentTransform, currentVrr)
                }
            }
        }

        ConfigRow {
            uniform: true
            ContentSubsection {
                title: Translation.tr("Scale")
                Layout.fillWidth: true

                StyledComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "zoom_in"
                    textRole: "displayName"
                    model: [
                        { displayName: "100%  (1.0x)", value: 1.0 },
                        { displayName: "125%  (1.25x)", value: 1.25 },
                        { displayName: "150%  (1.5x)", value: 1.5 },
                        { displayName: "175%  (1.75x)", value: 1.75 },
                        { displayName: "200%  (2.0x)", value: 2.0 }
                    ]
                    currentIndex: {
                        const idx = model.findIndex(m => Math.abs(m.value - currentScale) < 0.05);
                        return idx !== -1 ? idx : 2;
                    }
                    onActivated: index => applyMonitor(currentRes, currentHz, model[index].value, currentTransform, currentVrr)
                }
            }

            ContentSubsection {
                title: Translation.tr("Orientation")
                Layout.fillWidth: true

                StyledComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "screen_rotation"
                    textRole: "displayName"
                    model: [
                        { displayName: Translation.tr("Landscape (Normal)"), value: 0 },
                        { displayName: Translation.tr("Portrait Right (90°)"), value: 1 },
                        { displayName: Translation.tr("Landscape Flipped (180°)"), value: 2 },
                        { displayName: Translation.tr("Portrait Left (270°)"), value: 3 }
                    ]
                    currentIndex: currentTransform
                    onActivated: index => applyMonitor(currentRes, currentHz, currentScale, model[index].value, currentVrr)
                }
            }
        }

        ContentSubsection {
            visible: monitors.length > 1
            title: Translation.tr("Multiple Displays")
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                RippleButtonWithIcon {
                    Layout.fillWidth: true; buttonRadius: Appearance.rounding.small
                    materialIcon: "view_column_2"; mainText: Translation.tr("Extend Right")
                    onClicked: applyLayout("extend-right")
                }
                RippleButtonWithIcon {
                    Layout.fillWidth: true; buttonRadius: Appearance.rounding.small
                    materialIcon: "view_column"; mainText: Translation.tr("Extend Left")
                    onClicked: applyLayout("extend-left")
                }
                RippleButtonWithIcon {
                    Layout.fillWidth: true; buttonRadius: Appearance.rounding.small
                    materialIcon: "content_copy"; mainText: Translation.tr("Mirror")
                    onClicked: applyLayout("mirror")
                }
                RippleButtonWithIcon {
                    Layout.fillWidth: true; buttonRadius: Appearance.rounding.small
                    materialIcon: "laptop"; mainText: Translation.tr("Primary Only")
                    onClicked: applyLayout("single")
                }
            }
        }

        ContentSubsection {
            title: Translation.tr("Adaptive Sync (VRR)")
            Layout.fillWidth: true

            ConfigSelectionArray {
                currentValue: currentVrr
                onSelected: newValue => applyMonitor(currentRes, currentHz, currentScale, currentTransform, newValue)
                options: [
                    { displayName: Translation.tr("Off"), icon: "sync_disabled", value: 0 },
                    { displayName: Translation.tr("Always On"), icon: "sync", value: 1 },
                    { displayName: Translation.tr("Fullscreen Only"), icon: "fullscreen", value: 2 }
                ]
            }
        }

        ConfigSlider {
            id: brightnessSlider
            text: Translation.tr("Brightness")
            buttonIcon: "brightness_6"
            from: 5
            to: 100
            value: brightnessPct
            usePercentTooltip: false
            onValueChanged: {
                if (brightnessLoaded && Math.abs(value - brightnessPct) >= 1) {
                    brightnessPct = Math.round(value);
                    brightDebounce.targetPct = brightnessPct;
                    brightDebounce.restart();
                }
            }
        }
    }

    ContentSection {
        icon: "nightlight"
        title: Translation.tr("Night Light")
        Layout.fillWidth: true

        ConfigSwitch {
            buttonIcon: "nightlight"
            text: Translation.tr("Enable Night Light")
            checked: Hyprsunset.temperatureActive
            onClicked: {
                const next = !Hyprsunset.temperatureActive;
                checked = Qt.binding(() => Hyprsunset.temperatureActive);
                Hyprsunset.toggleTemperature(next);
            }
        }

        ConfigSwitch {
            buttonIcon: "schedule"
            text: Translation.tr("Automatic Schedule")
            checked: Config.options.light.night.automatic
            onClicked: {
                const next = !Config.options.light.night.automatic;
                checked = Qt.binding(() => Config.options.light.night.automatic);
                Config.options.light.night.automatic = next;
            }
        }

        ContentSubsection {
            title: Translation.tr("Color Temperature")
            ConfigSelectionArray {
                currentValue: Hyprsunset.temperatureActive
                    ? Config.options.light.night.colorTemperature
                    : 6500
                onSelected: newValue => {
                    if (newValue >= 6400) {
                        Hyprsunset.toggleTemperature(false);
                    } else {
                        Config.options.light.night.colorTemperature = newValue;
                        Hyprsunset.colorTemperature = newValue;
                        Hyprsunset.toggleTemperature(true);
                    }
                }
                options: [
                    { displayName: Translation.tr("Off (6500K)"), icon: "wb_sunny", value: 6500 },
                    { displayName: Translation.tr("Warm (4500K)"), icon: "wb_twilight", value: 4500 },
                    { displayName: Translation.tr("Night (3400K)"), icon: "bedtime", value: 3400 },
                    { displayName: Translation.tr("Deep (2700K)"), icon: "dark_mode", value: 2700 }
                ]
            }
        }
    }

    Timer {
        id: monRefresh
        interval: 450
        onTriggered: monProc.running = true
    }
}
