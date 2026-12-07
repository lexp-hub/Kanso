import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    forceWidth: true

    property string monitorName: "eDP-1"
    property string currentMode: "2880x1800@120"
    property real currentScale: 1.5
    property int currentTransform: 0
    property bool currentVrr: false
    property int currentNightTemp: 6500
    property string monitorInfo: "Detecting display..."
    property var availableModes: [
        { displayName: "2880 × 1800  (120 Hz)", value: "2880x1800@120" },
        { displayName: "2880 × 1800  (60 Hz)", value: "2880x1800@60" },
        { displayName: "2560 × 1600  (60 Hz)", value: "2560x1600@60" },
        { displayName: "1920 × 1200  (60 Hz)", value: "1920x1200@60" },
        { displayName: "1920 × 1080  (60 Hz)", value: "1920x1080@60" },
        { displayName: "1680 × 1050  (60 Hz)", value: "1680x1050@60" },
        { displayName: "1440 × 900   (60 Hz)", value: "1440x900@60" }
    ]

    Process {
        id: monProc
        command: ["bash", "-c", "hyprctl -j monitors | python3 -c 'import sys,json; m=json.load(sys.stdin)[0]; modes=[x.replace(\"Hz\",\"\") for x in m.get(\"availableModes\",[])]; print(m[\"name\"], m[\"width\"], m[\"height\"], round(m[\"refreshRate\"]), m[\"scale\"], m.get(\"transform\",0), int(bool(m.get(\"vrr\",False))), \",\".join(modes))'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(" ");
                if (p.length >= 7) {
                    monitorName = p[0];
                    currentMode = p[1] + "x" + p[2] + "@" + p[3];
                    currentScale = parseFloat(p[4]) || 1.5;
                    currentTransform = parseInt(p[5], 10) || 0;
                    currentVrr = p[6] === "1";
                    monitorInfo = `${monitorName}  •  ${p[1]}×${p[2]} @ ${p[3]} Hz  •  Scale ${currentScale}x`;

                    const seen = new Set();
                    const merged = [];
                    const hwModes = (p[7] || "").split(",").filter(Boolean);
                    for (const raw of hwModes) {
                        const norm = raw.replace(/\.00$/, "");
                        if (!seen.has(norm)) {
                            seen.add(norm);
                            const parts = norm.split("@");
                            const res = (parts[0] || norm).replace("x", " × ");
                            const hz = parts[1] ? ` (${parts[1]} Hz)` : "";
                            merged.push({ displayName: res + hz, value: norm });
                        }
                    }
                    for (const fallback of [
                        { displayName: "2560 × 1600 (60 Hz)", value: "2560x1600@60" },
                        { displayName: "1920 × 1200 (60 Hz)", value: "1920x1200@60" },
                        { displayName: "1920 × 1080 (60 Hz)", value: "1920x1080@60" },
                        { displayName: "1680 × 1050 (60 Hz)", value: "1680x1050@60" },
                        { displayName: "1440 × 900  (60 Hz)", value: "1440x900@60" }
                    ]) {
                        if (!seen.has(fallback.value)) {
                            seen.add(fallback.value);
                            merged.push(fallback);
                        }
                    }
                    if (merged.length > 0) availableModes = merged;
                }
            }
        }
    }

    function applyMonitor(mode, scale, transform, vrr) {
        currentMode = mode;
        currentScale = scale;
        currentTransform = transform;
        currentVrr = vrr;
        Quickshell.execDetached(["hyprctl", "keyword", "monitor", `${monitorName},${mode},auto,${scale},transform,${transform}`]);
        Quickshell.execDetached(["hyprctl", "keyword", "misc:vrr", vrr ? "1" : "0"]);
        monRefresh.restart();
    }

    ContentSection {
        icon: "monitor"
        title: "Displays"
        Layout.fillWidth: true

        StyledText {
            Layout.fillWidth: true
            text: monitorInfo
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colPrimary
        }

        ConfigRow {
            ContentSubsection {
                title: "Resolution & Refresh Rate"
                Layout.fillWidth: true

                StyledComboBox {
                    buttonIcon: "aspect_ratio"
                    textRole: "displayName"
                    model: availableModes
                    currentIndex: {
                        const idx = availableModes.findIndex(m => m.value === currentMode);
                        return idx !== -1 ? idx : 0;
                    }
                    onActivated: index => applyMonitor(availableModes[index].value, currentScale, currentTransform, currentVrr)
                }
            }

            ContentSubsection {
                title: "Scale"
                Layout.fillWidth: true

                StyledComboBox {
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
                    onActivated: index => applyMonitor(currentMode, model[index].value, currentTransform, currentVrr)
                }
            }
        }

        ConfigRow {
            ContentSubsection {
                title: "Orientation"
                Layout.fillWidth: true

                StyledComboBox {
                    buttonIcon: "screen_rotation"
                    textRole: "displayName"
                    model: [
                        { displayName: "Landscape (Normal)", value: 0 },
                        { displayName: "Portrait Right (90°)", value: 1 },
                        { displayName: "Landscape Flipped (180°)", value: 2 },
                        { displayName: "Portrait Left (270°)", value: 3 }
                    ]
                    currentIndex: currentTransform
                    onActivated: index => applyMonitor(currentMode, currentScale, model[index].value, currentVrr)
                }
            }

            ContentSubsection {
                title: "Adaptive Sync (VRR)"
                Layout.fillWidth: true
                ConfigSwitch {
                    buttonIcon: "speed"
                    text: "Variable Refresh Rate"
                    checked: currentVrr
                    onCheckedChanged: {
                        if (checked !== currentVrr) {
                            applyMonitor(currentMode, currentScale, currentTransform, checked);
                        }
                    }
                }
            }
        }
    }

    ContentSection {
        icon: "nightlight"
        title: "Night Light"
        Layout.fillWidth: true

        ContentSubsection {
            title: "Color Temperature"
            ConfigSelectionArray {
                currentValue: currentNightTemp
                onSelected: newValue => {
                    currentNightTemp = newValue;
                    if (newValue >= 6400) {
                        Quickshell.execDetached(["pkill", "-x", "hyprsunset"]);
                    } else {
                        Quickshell.execDetached(["bash", "-c", `pkill -x hyprsunset || true; hyprsunset -t ${newValue} &`]);
                    }
                }
                options: [
                    { displayName: "Off (6500K)", icon: "wb_sunny", value: 6500 },
                    { displayName: "Warm (4500K)", icon: "wb_twilight", value: 4500 },
                    { displayName: "Night (3400K)", icon: "bedtime", value: 3400 }
                ]
            }
        }
    }

    Timer {
        id: monRefresh
        interval: 600
        onTriggered: monProc.running = true
    }
}
