import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.apps

Flickable {
    id: root
    anchors.fill: parent
    contentHeight: contentCol.implicitHeight + 48
    clip: true
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    property string currentLayout: "it"
    property string currentTimezone: "Europe/Rome"
    property var timezones: [
        "Europe/Rome", "Europe/London", "Europe/Paris", "Europe/Berlin", "Europe/Madrid",
        "America/New_York", "America/Chicago", "America/Los_Angeles", "Asia/Tokyo", "UTC"
    ]

    Process {
        id: tzReadProc
        command: ["bash", "-c", "timedatectl show -p Timezone --value 2>/dev/null || echo 'Europe/Rome'; echo '---'; timedatectl list-timezones 2>/dev/null | head -n 120"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length > 0 && lines[0].trim()) root.currentTimezone = lines[0].trim();
                const sep = lines.indexOf("---");
                if (sep >= 0) {
                    const list = lines.slice(sep + 1).map(s => s.trim()).filter(Boolean);
                    if (list.length > 0) {
                        if (list.indexOf(root.currentTimezone) < 0) list.unshift(root.currentTimezone);
                        root.timezones = list;
                    }
                }
            }
        }
    }

    Process {
        id: kbReadProc
        command: ["bash", "-c", "hyprctl getoption input:kb_layout -j 2>/dev/null | python3 -c \"import sys,json; print(json.load(sys.stdin).get('str','it'))\" 2>/dev/null || echo 'it'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim();
                if (v) root.currentLayout = v;
            }
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Date & Time")
            description: Translation.tr("Configure system timezone and clock presentation.")

            KansoActionRow {
                iconName: "public"
                title: Translation.tr("Timezone")
                subtitle: root.currentTimezone
                KansoDropdown {
                    model: root.timezones.map(tz => ({ displayName: tz, value: tz }))
                    currentIndex: {
                        const idx = root.timezones.indexOf(root.currentTimezone);
                        return idx >= 0 ? idx : 0;
                    }
                    onSelected: (idx, val) => {
                        root.currentTimezone = val;
                        Quickshell.execDetached(["timedatectl", "set-timezone", val]);
                    }
                }
            }

            KansoActionRow {
                iconName: "schedule"
                title: Translation.tr("24-Hour Clock Format")
                subtitle: Translation.tr("Use 24-hour time (14:30) instead of 12-hour AM/PM")
                KansoSwitch {
                    checked: Config.options.time.format === "hh:mm"
                    onToggled: (c) => {
                        const next = c ? "hh:mm" : "h:mm ap";
                        Config.options.time.format = next;
                        const dir = FileUtils.trimFileProtocol(Directories.config);
                        if (c) Quickshell.execDetached(["bash", "-c", `sed -i 's/\\TIME12\\b/TIME/' '${dir}/hypr/hyprlock.conf'`]);
                        else Quickshell.execDetached(["bash", "-c", `sed -i 's/\\TIME\\b/TIME12/' '${dir}/hypr/hyprlock.conf'`]);
                    }
                }
            }

            KansoActionRow {
                iconName: "pace"
                title: Translation.tr("Second Precision")
                subtitle: Translation.tr("Show live seconds on topbar and desktop clocks")
                KansoSwitch {
                    checked: Config.options.time.secondPrecision
                    onToggled: (c) => Config.options.time.secondPrecision = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Language & Keyboard")
            description: Translation.tr("Interface language and active keyboard input layout.")

            KansoActionRow {
                iconName: "language"
                title: Translation.tr("Interface Language")
                subtitle: Translation.tr("Select UI language or follow system locale")
                KansoDropdown {
                    model: [{ displayName: Translation.tr("Auto (System)"), value: "auto" }]
                        .concat((Translation.allAvailableLanguages || []).map(l => ({ displayName: l, value: l })))
                    currentIndex: {
                        const langs = Translation.allAvailableLanguages || [];
                        const idx = langs.indexOf(Config.options.language.ui);
                        return idx >= 0 ? idx + 1 : 0;
                    }
                    onSelected: (idx, val) => Config.options.language.ui = val
                }
            }

            KansoActionRow {
                iconName: "keyboard"
                title: Translation.tr("Keyboard Layout")
                subtitle: Translation.tr("Switch active Hyprland XKB keyboard layout")
                KansoDropdown {
                    model: [
                        { displayName: "Italian (IT)", value: "it" },
                        { displayName: "English (US)", value: "us" },
                        { displayName: "US International", value: "us(intl)" },
                        { displayName: "English (UK)", value: "gb" },
                        { displayName: "French (FR)", value: "fr" },
                        { displayName: "German (DE)", value: "de" },
                        { displayName: "Spanish (ES)", value: "es" }
                    ]
                    currentIndex: {
                        const vals = ["it", "us", "us(intl)", "gb", "fr", "de", "es"];
                        const idx = vals.indexOf(root.currentLayout);
                        return idx >= 0 ? idx : 0;
                    }
                    onSelected: (idx, val) => {
                        root.currentLayout = val;
                        if (val === "us(intl)") {
                            Quickshell.execDetached(["hyprctl", "keyword", "input:kb_layout", "us"]);
                            Quickshell.execDetached(["hyprctl", "keyword", "input:kb_variant", "intl"]);
                        } else {
                            Quickshell.execDetached(["hyprctl", "keyword", "input:kb_variant", ""]);
                            Quickshell.execDetached(["hyprctl", "keyword", "input:kb_layout", val]);
                        }
                    }
                }
            }
        }
    }
}
