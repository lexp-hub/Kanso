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
    appTitle: "Kanso Steam Theme"
    currentPage: 0

    property int presetIdx: 0
    property string customAccent: ""
    property int radiusIdx: 1
    property int fontIdx: 0
    property bool pillButtons: true
    property bool smoothAnim: true
    property bool hidpiFix: true
    property string statusText: "Configure your Kanso Steam theme and click Apply Theme."

    readonly property var presets: [
        { name: "Nord Frost", bg: "#2e3440", surface: "#3b4252", high: "#434c5e", highest: "#4c566a", accent: "#88c0d0", hover: "#9dd0de", fg: "#2e3440" },
        { name: "Aurora Green", bg: "#2e3440", surface: "#3b4252", high: "#434c5e", highest: "#4c566a", accent: "#a3be8c", hover: "#b5cca1", fg: "#2e3440" },
        { name: "Material Indigo", bg: "#1e222d", surface: "#282e3d", high: "#32394b", highest: "#3e475e", accent: "#7aa2f7", hover: "#95b5fa", fg: "#1a1e29" },
        { name: "AMOLED Dark", bg: "#121418", surface: "#1c1f26", high: "#252a33", highest: "#323845", accent: "#88c0d0", hover: "#9dd0de", fg: "#121418" },
        { name: "Nord Coral", bg: "#2e3440", surface: "#3b4252", high: "#434c5e", highest: "#4c566a", accent: "#d08770", hover: "#dca08d", fg: "#2e3440" }
    ]

    Component.onCompleted: loadProc.running = true

    Process {
        id: loadProc
        command: ["cat", Quickshell.env("HOME") + "/.config/kanso/steam-theme.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cfg = JSON.parse(text);
                    if (typeof cfg.presetIdx === "number") root.presetIdx = cfg.presetIdx;
                    if (typeof cfg.customAccent === "string") root.customAccent = cfg.customAccent;
                    if (typeof cfg.radiusIdx === "number") root.radiusIdx = cfg.radiusIdx;
                    if (typeof cfg.fontIdx === "number") root.fontIdx = cfg.fontIdx;
                    if (typeof cfg.pillButtons === "boolean") root.pillButtons = cfg.pillButtons;
                    if (typeof cfg.smoothAnim === "boolean") root.smoothAnim = cfg.smoothAnim;
                    if (typeof cfg.hidpiFix === "boolean") root.hidpiFix = cfg.hidpiFix;
                } catch (e) {}
            }
        }
    }

    Process {
        id: applyProc
        property string payload: "{}"
        command: ["python3", "-c", `
import json, os, shutil, sys
cfg = json.loads(sys.argv[1])
home = os.path.expanduser("~")
os.makedirs(os.path.join(home, ".config/kanso"), exist_ok=True)
with open(os.path.join(home, ".config/kanso/steam-theme.json"), "w") as f:
    json.dump(cfg, f, indent=2)

css_dir = os.path.join(home, ".local/share/Steam/steamui/css")
if not os.path.isdir(css_dir):
    print("ERR:Steam CSS directory not found: " + css_dir)
    sys.exit(1)

if cfg.get("action") == "restore":
    restored = 0
    for dst, orig in [("library.css","library.original.css"), ("gamenotes.css","gamenotes.original.css"), ("gamerecording.css","gamerecording.original.css")]:
        op = os.path.join(css_dir, orig)
        if os.path.exists(op):
            shutil.copy2(op, os.path.join(css_dir, dst))
            restored += 1
    print(f"OK:Restored {restored} original Steam CSS file(s). Restart Steam to apply.")
    sys.exit(0)

p = cfg["preset"]
accent = cfg["customAccent"].strip()
if not (accent.startswith("#") and len(accent) in (4, 7)):
    accent = p["accent"]
radius = ["6px", "12px", "16px"][cfg["radiusIdx"]]
btn_radius = "999px" if cfg["pillButtons"] else radius
font = [
    '"Adwaita Sans", "Inter", "Noto Sans", sans-serif',
    '"Inter", "Noto Sans", sans-serif',
    '"Noto Sans", sans-serif',
    'sans-serif'
][cfg["fontIdx"]]
anim = "180ms cubic-bezier(0.05, 0.7, 0.1, 1.0)" if cfg["smoothAnim"] else "0ms linear"

css = f"""/* Kanso DE — Material You Theme for Steam */
:root {{
    --kanso-bg: {p['bg']};
    --kanso-surface: {p['surface']};
    --kanso-surface-high: {p['high']};
    --kanso-surface-highest: {p['highest']};
    --kanso-fg: #eceff4;
    --kanso-fg-muted: #d8dee9;
    --kanso-primary: {accent};
    --kanso-primary-hover: {p['hover']};
    --kanso-primary-fg: {p['fg']};
    --kanso-border: rgba(76, 86, 106, 0.45);
    --kanso-radius: {radius};
    --kanso-btn-radius: {btn_radius};
    --kanso-anim: {anim};
    --gpBackground-DarkMedium: {p['bg']} !important;
    --gpBackground-DarkSoft: {p['surface']} !important;
    --gpBackground-LightMedium: {p['high']} !important;
    --gpBackground-LightSoft: {p['highest']} !important;
    --gpCorner-Medium: {radius} !important;
    --gpStoreLighterGrey: #d8dee9 !important;
    --gpStoreLightestGrey: #eceff4 !important;
}}
body, body.DesktopUI, .DialogContent, .DialogContent_InnerWidth, .ModalDialogPopup .PopupFullWindow {{
    background-color: var(--kanso-bg) !important;
    color: var(--kanso-fg) !important;
    font-family: {font} !important;
}}
.DialogBody, .DialogMenuPosition, .ContextMenuPopup {{
    background-color: var(--kanso-surface) !important;
    border-radius: var(--kanso-radius) !important;
    border: 1px solid var(--kanso-border) !important;
}}
button, button.DialogButton, .DialogButton, a.DialogButton, [role="button"] {{
    transition: background-color var(--kanso-anim), color var(--kanso-anim), border-color var(--kanso-anim) !important;
    -webkit-app-region: no-drag !important;
    pointer-events: auto !important;
}}
button.DialogButton, .DialogButton {{
    border-radius: var(--kanso-btn-radius) !important;
    background-color: var(--kanso-surface-high) !important;
    color: var(--kanso-fg) !important;
    border: 1px solid transparent !important;
}}
button.DialogButton:hover, .DialogButton:hover {{ background-color: var(--kanso-surface-highest) !important; }}
button.DialogButton.Primary, .DialogButton.Primary {{
    background-color: var(--kanso-primary) !important;
    color: var(--kanso-primary-fg) !important;
    font-weight: 600 !important;
}}
button.DialogButton.Primary:hover, .DialogButton.Primary:hover {{ background-color: var(--kanso-primary-hover) !important; }}
input.DialogInput, .DialogInput_Wrapper {{
    background-color: var(--kanso-surface) !important;
    color: var(--kanso-fg) !important;
    border-radius: var(--kanso-radius) !important;
    border: 1px solid var(--kanso-border) !important;
}}
input.DialogInput:focus, .DialogInput_Wrapper:focus-within {{ border-color: var(--kanso-primary) !important; }}
.ModalDialogPopup, .ModalDialogPopup *, .GenericConfirmDialog, .GenericConfirmDialog * {{
    -webkit-app-region: no-drag !important;
}}
::-webkit-scrollbar {{ width: 8px !important; height: 8px !important; }}
::-webkit-scrollbar-track {{ background: transparent !important; }}
::-webkit-scrollbar-thumb {{ background: rgba(136, 192, 208, 0.28) !important; border-radius: 999px !important; }}
::-webkit-scrollbar-thumb:hover {{ background: rgba(136, 192, 208, 0.5) !important; }}
"""
with open(os.path.join(css_dir, "kanso-material-you.css"), "w") as f:
    f.write(css)

for dst, orig in [("library.css","library.original.css"), ("gamenotes.css","gamenotes.original.css"), ("gamerecording.css","gamerecording.original.css")]:
    op = os.path.join(css_dir, orig)
    dp = os.path.join(css_dir, dst)
    if not os.path.exists(op) and os.path.exists(dp):
        shutil.copy2(dp, op)
    if os.path.exists(op):
        orig_len = os.path.getsize(op)
        hdr = f'/* Kanso Material You Theme */\\n@import url("{orig}");\\n@import url("kanso-material-you.css");\\n'
        pad = max(0, orig_len - len(hdr.encode("utf-8")))
        with open(dp, "w") as f:
            f.write(hdr + (" " * pad))

print(f"OK:Applied '{p['name']}' theme! Restart Steam to see changes.")
`, payload]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out.startsWith("OK:")) root.statusText = out.slice(3);
                else if (out.startsWith("ERR:")) root.statusText = out.slice(4);
                else if (out) root.statusText = out;
            }
        }
    }

    function runAction(action) {
        if (root.hidpiFix && action === "apply") {
            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/kanso-xwayland-scale"]);
        }
        applyProc.payload = JSON.stringify({
            action: action,
            presetIdx: root.presetIdx,
            preset: root.presets[root.presetIdx],
            customAccent: root.customAccent,
            radiusIdx: root.radiusIdx,
            fontIdx: root.fontIdx,
            pillButtons: root.pillButtons,
            smoothAnim: root.smoothAnim,
            hidpiFix: root.hidpiFix
        });
        applyProc.running = false;
        applyProc.running = true;
    }

    pages: [
        { name: "Theme & Style", icon: "palette", component: themePageComp }
    ]

    Component {
        id: themePageComp
        ContentPage {
            forceWidth: true

            ContentSection {
                icon: "palette"
                title: Translation.tr("Color Palette")

                ContentSubsection {
                    title: Translation.tr("Theme Preset")
                    ConfigSelectionArray {
                        currentValue: root.presetIdx
                        onSelected: newValue => root.presetIdx = newValue
                        options: root.presets.map((p, idx) => ({
                            displayName: p.name,
                            icon: "contrast",
                            value: idx
                        }))
                    }
                }

                ContentSubsection {
                    title: Translation.tr("Custom Accent Color (optional)")
                    MaterialTextArea {
                        Layout.fillWidth: true
                        placeholderText: "#88c0d0 (leave empty for preset accent)"
                        text: root.customAccent
                        onTextChanged: root.customAccent = text
                    }
                }
            }

            ContentSection {
                icon: "tune"
                title: Translation.tr("Shape & Typography")

                ContentSubsection {
                    title: Translation.tr("Corner Radius")
                    ConfigSelectionArray {
                        currentValue: root.radiusIdx
                        onSelected: newValue => root.radiusIdx = newValue
                        options: [
                            { displayName: "Sharp (6px)", icon: "crop_square", value: 0 },
                            { displayName: "Rounded (12px)", icon: "rounded_corner", value: 1 },
                            { displayName: "Soft Pill (16px)", icon: "pill", value: 2 }
                        ]
                    }
                }

                ContentSubsection {
                    title: Translation.tr("Interface Font")
                    ConfigSelectionArray {
                        currentValue: root.fontIdx
                        onSelected: newValue => root.fontIdx = newValue
                        options: [
                            { displayName: "Adwaita Sans", icon: "font_download", value: 0 },
                            { displayName: "Inter", icon: "font_download", value: 1 },
                            { displayName: "Noto Sans", icon: "font_download", value: 2 },
                            { displayName: "System", icon: "font_download", value: 3 }
                        ]
                    }
                }

                ConfigSwitch {
                    buttonIcon: "smart_button"
                    text: Translation.tr("Pill-shaped action buttons (999px)")
                    checked: root.pillButtons
                    onCheckedChanged: root.pillButtons = checked
                }

                ConfigSwitch {
                    buttonIcon: "animation"
                    text: Translation.tr("Smooth transitions (180ms)")
                    checked: root.smoothAnim
                    onCheckedChanged: root.smoothAnim = checked
                }

                ConfigSwitch {
                    buttonIcon: "monitor"
                    text: Translation.tr("Enforce 1.5x Sharp HiDPI (Xft.dpi + zero scaling)")
                    checked: root.hidpiFix
                    onCheckedChanged: root.hidpiFix = checked
                }
            }

            ContentSection {
                icon: "check_circle"
                title: Translation.tr("Apply & Steam Control")

                StyledText {
                    Layout.fillWidth: true
                    text: root.statusText
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    RippleButtonWithIcon {
                        buttonRadius: Appearance.rounding.full
                        materialIcon: "restore"
                        mainText: Translation.tr("Restore Original")
                        onClicked: root.runAction("restore")
                    }

                    RippleButtonWithIcon {
                        buttonRadius: Appearance.rounding.full
                        materialIcon: "restart_alt"
                        mainText: Translation.tr("Restart Steam")
                        onClicked: {
                            Quickshell.execDetached(["sh", "-c", "pkill -x steam 2>/dev/null; sleep 1; nohup /home/lex/.local/bin/steam >/dev/null 2>&1 &"]);
                            root.statusText = "Restarting Steam with updated theme...";
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitWidth: 148
                        implicitHeight: 40
                        radius: 20
                        color: applyMouse.pressed ? "#73aabb" : (applyMouse.containsMouse ? "#9dd0de" : Appearance.colors.colPrimary)
                        StyledText {
                            anchors.centerIn: parent
                            text: "Apply Theme"
                            color: "#2e3440"
                            font.weight: Font.Bold
                        }
                        MouseArea {
                            id: applyMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runAction("apply")
                        }
                    }
                }
            }
        }
    }
}
