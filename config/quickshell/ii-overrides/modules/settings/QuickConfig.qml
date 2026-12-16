import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.apps

Flickable {
    id: root
    anchors.fill: parent
    contentHeight: contentCol.implicitHeight + 48
    clip: true
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    property var wallpapers: []
    property string selectedPreset: Theme.preset || "nord"
    property string selectedMode: Theme.mode || "dark"
    property string selectedAccent: ""
    property string colordInfo: "Loading color profiles..."
    property string toastMsg: ""
    property string editingKey: ""
    property string editingLabel: ""
    property int editR: 46
    property int editG: 52
    property int editB: 64
    property string editHex: "#2e3440"

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.toastMsg = ""
    }

    function showToast(msg) {
        toastMsg = msg;
        toastTimer.restart();
    }

    Component.onCompleted: {
        wallScanProc.running = true;
        colordProc.running = true;
    }

    Process {
        id: wallScanProc
        command: ["python3", "-c", `
import os, json, hashlib, subprocess

home = os.path.expanduser("~")
exts = (".jpg", ".jpeg", ".png", ".webp")
skip_prefixes = ("vnc-", "screenshot_", "kanso-cam-")
roots = [
    os.path.join(home, "Pictures", "Wallpapers"),
    os.path.join(home, "catppuccin-wallpapers"),
    "/usr/share/backgrounds/fedora-workstation",
    "/usr/share/backgrounds"
]

candidates = []
default_wall = "/home/lex/Desktop/Kanso/assets/wallpaper"
if os.path.isfile(default_wall):
    candidates.append(default_wall)

seen = set(candidates)
for base in roots:
    if not os.path.isdir(base):
        continue
    for cur_dir, _dirs, files in os.walk(base):
        depth = cur_dir[len(base):].count(os.sep)
        if depth > 2:
            continue
        for f in sorted(files):
            low = f.lower()
            if not low.endswith(exts):
                continue
            if any(low.startswith(sp) for sp in skip_prefixes):
                continue
            p = os.path.join(cur_dir, f)
            if p not in seen and os.path.isfile(p):
                seen.add(p)
                candidates.append(p)
            if len(candidates) >= 24:
                break
        if len(candidates) >= 24:
            break

thumb_dir = os.path.join(home, ".cache", "kanso", "wall-thumbs")
os.makedirs(thumb_dir, exist_ok=True)
out = []
for p in candidates:
    low = p.lower()
    if low.endswith(".webp"):
        h = hashlib.md5(p.encode()).hexdigest()[:16]
        t = os.path.join(thumb_dir, f"{h}.jpg")
        if not os.path.isfile(t):
            r = subprocess.run(["ffmpeg", "-y", "-v", "quiet", "-i", p, "-vf", "scale=360:-1", "-q:v", "4", t])
            if r.returncode != 0:
                continue
        if os.path.isfile(t) and os.path.getsize(t) > 0:
            out.append({"path": p, "thumb": t})
    else:
        if os.path.getsize(p) > 0:
            out.append({"path": p, "thumb": p})

print(json.dumps(out))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text.trim() || "[]");
                    if (Array.isArray(arr)) root.wallpapers = arr;
                } catch (e) { root.wallpapers = []; }
            }
        }
    }

    Process {
        id: pickerProc
        property string outPath: "/tmp/kanso-wall-pick.json"
        command: ["bash", "-c", "KANSO_PICKER_MODE=open KANSO_PICKER_TITLE='Select Wallpaper' KANSO_PICKER_FILTERS='[{\"label\":\"Images\",\"patterns\":[\"*.png\",\"*.jpg\",\"*.jpeg\",\"*.webp\"]}]' KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) {
                        root.applyWallpaper(res.uris[0].replace(/^file:\/\//, ""));
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: wallApplyProc
        property string rawPath: ""
        command: ["python3", "-c", `
import os, sys, hashlib, subprocess
p = sys.argv[1]
if p.lower().endswith(".webp"):
    home = os.path.expanduser("~")
    out_dir = os.path.join(home, ".cache", "kanso", "wallpapers")
    os.makedirs(out_dir, exist_ok=True)
    h = hashlib.md5(p.encode()).hexdigest()[:16]
    dst = os.path.join(out_dir, f"{h}.jpg")
    if not os.path.isfile(dst):
        subprocess.run(["ffmpeg", "-y", "-v", "quiet", "-i", p, "-q:v", "2", dst])
    if os.path.isfile(dst):
        print(dst)
        sys.exit(0)
print(p)
`, rawPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const resolved = text.trim() || wallApplyProc.rawPath;
                if (resolved) Config.options.background.wallpaperPath = "file://" + resolved;
            }
        }
    }

    Process {
        id: paletteProc
        property var cmd: ["true"]
        command: cmd
        onExited: {
            Theme.reloadPalette();
            MaterialThemeLoader.reapplyTheme();
        }
    }

    Process {
        id: colordProc
        command: ["bash", "-c", "colormgr get-devices 2>/dev/null || echo 'colord service unavailable'"]
        stdout: StdioCollector {
            onStreamFinished: root.colordInfo = text.trim() || "No colord display profiles reported."
        }
    }

    function runPaletteHelper(target) {
        const args = ["/home/lex/.local/bin/kanso-files-helper", "palette-from-wallpaper", target, root.selectedMode];
        if (root.selectedAccent) args.push(root.selectedAccent);
        paletteProc.cmd = args;
        paletteProc.running = false;
        paletteProc.running = true;
    }

    function applyWallpaper(path) {
        if (!path) return;
        wallApplyProc.rawPath = path;
        wallApplyProc.running = false;
        wallApplyProc.running = true;

        if (path.endsWith("/Kanso/assets/wallpaper") || path.endsWith("/assets/wallpaper")) {
            root.selectedPreset = "nord";
            root.runPaletteHelper("nord");
        } else if (root.selectedPreset === "wallpaper") {
            root.runPaletteHelper(path);
        } else {
            root.runPaletteHelper(root.selectedPreset);
        }
    }

    function applyPreset(presetId) {
        root.selectedPreset = presetId;
        if (presetId === "wallpaper") {
            const curWall = String(Config.options.background.wallpaperPath || "").replace(/^file:\/\//, "");
            root.runPaletteHelper(curWall || "/home/lex/Desktop/Kanso/assets/wallpaper");
        } else {
            root.runPaletteHelper(presetId);
        }
    }

    function applyPaletteMode(m) {
        root.selectedMode = m;
        applyPreset(root.selectedPreset);
    }

    function rgbToHex(r, g, b) {
        const toHex = n => Math.max(0, Math.min(255, Math.round(n))).toString(16).padStart(2, "0");
        return "#" + toHex(r) + toHex(g) + toHex(b);
    }

    function parseHex(h) {
        let s = String(h || "").trim().replace(/^#/, "");
        if (s.length === 8) s = s.slice(2); // strip Qt #AA alpha prefix if present
        if (!/^[0-9a-fA-F]{6}$/.test(s)) return null;
        return {
            r: parseInt(s.slice(0, 2), 16),
            g: parseInt(s.slice(2, 4), 16),
            b: parseInt(s.slice(4, 6), 16),
            hex: "#" + s.toLowerCase()
        };
    }

    function openTokenEditor(key, label, col) {
        const parsed = parseHex(col);
        root.editingKey = key;
        root.editingLabel = label;
        if (parsed) {
            root.editR = parsed.r;
            root.editG = parsed.g;
            root.editB = parsed.b;
            root.editHex = parsed.hex;
        }
    }

    function setFromHexInput(raw) {
        root.editHex = raw;
        const parsed = parseHex(raw);
        if (parsed) {
            root.editR = parsed.r;
            root.editG = parsed.g;
            root.editB = parsed.b;
        }
    }

    function applyTokenEdit() {
        const parsed = parseHex(root.editHex);
        if (!root.editingKey || !parsed) {
            root.showToast("Enter a valid #RRGGBB hex color");
            return;
        }
        root.editHex = parsed.hex;
        root.selectedPreset = "custom";
        paletteProc.cmd = ["/home/lex/.local/bin/kanso-files-helper", "set-palette-token", root.editingKey, parsed.hex];
        paletteProc.running = false;
        paletteProc.running = true;
        root.showToast(`Applied ${root.editingLabel} = ${parsed.hex}`);
    }

    function applyAccent(hex) {
        root.selectedAccent = hex;
        applyPreset(root.selectedPreset);
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        // Global Palette, Topbar & Dash Theme
        KansoPreferenceGroup {
            title: Translation.tr("Global Palette & Shell Theme")
            description: Translation.tr("Synchronizes Apps, Topbar, Dash/Dock, and Sidebar across the entire desktop.")

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12; Layout.rightMargin: 12; Layout.topMargin: 6; Layout.bottomMargin: 6
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true; spacing: 12
                    MaterialSymbol { text: "palette"; iconSize: 20; color: Theme.primary }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Text {
                            text: Translation.tr("Color Palette")
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyLarge; font.weight: Font.Medium
                            color: Theme.onSurface
                        }
                        Text {
                            text: Translation.tr("Preset: ") + root.selectedPreset + " • " + Theme.seedHex
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodySmall
                            color: Theme.onSurfaceVariant
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { label: "Nord Frost", val: "nord" },
                            { label: "Catppuccin", val: "catppuccin" },
                            { label: "Tokyo Night", val: "tokyo" },
                            { label: "Rosé Pine", val: "rosepine" },
                            { label: "Wallpaper Auto", val: "wallpaper" }
                        ]
                        KansoPillButton {
                            required property var modelData
                            text: modelData.label
                            implicitHeight: 34
                            variant: root.selectedPreset === modelData.val ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyPreset(modelData.val)
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "contrast"
                title: Translation.tr("Theme Style")
                subtitle: Translation.tr("Switch between Dark, Light, and Pastel surfaces")

                RowLayout {
                    spacing: 6
                    Repeater {
                        model: [
                            { label: Translation.tr("Dark"), icon: "dark_mode", value: "dark" },
                            { label: Translation.tr("Light"), icon: "light_mode", value: "light" },
                            { label: Translation.tr("Pastel"), icon: "palette", value: "pastel" }
                        ]
                        KansoPillButton {
                            required property var modelData
                            text: modelData.label
                            materialIcon: modelData.icon
                            implicitHeight: 34
                            variant: root.selectedMode === modelData.value ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                            onClicked: root.applyPaletteMode(modelData.value)
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "colorize"
                title: Translation.tr("Accent Color")
                subtitle: Translation.tr("Override primary accent across shell & apps")

                RowLayout {
                    spacing: 8
                    KansoPillButton {
                        text: "Auto"
                        implicitHeight: 30
                        variant: root.selectedAccent === "" ? KansoPillButton.Variant.Filled : KansoPillButton.Variant.Tonal
                        onClicked: root.applyAccent("")
                    }
                    Repeater {
                        model: ["#88c0d0", "#81a1c1", "#a3be8c", "#b48ead", "#d08770", "#ebcb8b"]
                        Rectangle {
                            required property string modelData
                            readonly property bool active: root.selectedAccent.toLowerCase() === modelData.toLowerCase()
                            width: 26; height: 26; radius: 13
                            color: modelData
                            border.width: active ? 2.5 : 1
                            border.color: active ? Theme.onSurface : Qt.alpha(Theme.outlineVariant, 0.5)
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyAccent(modelData)
                            }
                        }
                    }
                }
            }

            KansoActionRow {
                iconName: "ev_shadow"
                title: Translation.tr("Shell Transparency")
                subtitle: Translation.tr("Enable translucent glass surfaces on Topbar & Sidebars")
                KansoSwitch {
                    checked: Config.options.appearance.transparency.enable
                    onToggled: (c) => Config.options.appearance.transparency.enable = c
                }
            }

            KansoActionRow {
                iconName: "toast"
                title: Translation.tr("Topbar Style")
                subtitle: Translation.tr("Corner appearance for the top panel")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Hug Screen"), value: 0 },
                        { displayName: Translation.tr("Floating Pill"), value: 1 },
                        { displayName: Translation.tr("Sharp Edge"), value: 2 }
                    ]
                    currentIndex: Math.max(0, Math.min(2, Config.options.bar.cornerStyle))
                    onSelected: (idx, val) => Config.options.bar.cornerStyle = val
                }
            }

            KansoActionRow {
                iconName: "bottom_app_bar"
                title: Translation.tr("Dash / Dock Bar")
                subtitle: Translation.tr("Show quick-launch dock along the bottom edge")
                KansoSwitch {
                    checked: Config.options.dock.enable
                    onToggled: (c) => Config.options.dock.enable = c
                }
            }
        }

        // Wallpapers Grid
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8; Layout.rightMargin: 8
                Text {
                    text: Translation.tr("Wallpapers")
                    font.family: Theme.fontFamily; font.pixelSize: Theme.titleMedium; font.weight: Font.Bold; color: Theme.onSurface
                    Layout.fillWidth: true
                }
                KansoPillButton {
                    text: Translation.tr("Choose File...")
                    materialIcon: "folder_open"
                    variant: KansoPillButton.Variant.Filled
                    onClicked: {
                        pickerProc.outPath = "/tmp/kanso-wall-pick-" + Date.now() + ".json";
                        pickerProc.running = false;
                        pickerProc.running = true;
                    }
                }
            }

            KansoPreferenceGroup {
                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 10
                    rowSpacing: 10

                    Repeater {
                        model: root.wallpapers
                        Rectangle {
                            required property var modelData
                            readonly property string curWall: String(Config.options.background.wallpaperPath || "").replace(/^file:\/\//, "")
                            readonly property bool active: curWall === modelData.path || curWall === modelData.thumb
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 120
                            radius: 14
                            color: Theme.surfaceContainer
                            border.width: active ? 2 : 0
                            border.color: Theme.primary
                            clip: true

                            Image {
                                anchors.fill: parent
                                anchors.margins: active ? 2 : 0
                                source: "file://" + modelData.thumb
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 360
                            }

                            Rectangle {
                                visible: active
                                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                                width: 24; height: 24; radius: 12; color: Theme.primary
                                MaterialSymbol { anchors.centerIn: parent; text: "check"; iconSize: 15; color: Theme.onPrimary }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.applyWallpaper(modelData.path)
                            }
                        }
                    }
                }
            }
        }

        // Integrated Active Palette Editor & Color Profiles
        KansoPreferenceGroup {
            title: Translation.tr("Active Palette & Color Profiles")
            description: root.toastMsg !== "" ? root.toastMsg : Translation.tr("Click any swatch to inspect, copy, or edit its color live across the shell & apps.")

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 8
                rowSpacing: 8

                Repeater {
                    model: [
                        { key: "base", name: "Base", col: Theme.surface },
                        { key: "surface", name: "Surface", col: Theme.surfaceContainerHigh },
                        { key: "control", name: "Control", col: Theme.surfaceContainerHighest },
                        { key: "accent", name: "Accent", col: Theme.primary },
                        { key: "accentSoft", name: "Accent Soft", col: Theme.secondaryContainer },
                        { key: "text", name: "Text", col: Theme.onSurface },
                        { key: "error", name: "Error", col: Theme.error },
                        { key: "success", name: "Success", col: Theme.success }
                    ]
                    Rectangle {
                        required property var modelData
                        readonly property bool isEditing: root.editingKey === modelData.key
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 54
                        radius: 14
                        color: isEditing
                            ? Theme.secondaryContainer
                            : (swMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surface)
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 8; spacing: 8
                            Rectangle {
                                width: 32; height: 32; radius: 10
                                color: modelData.col
                                border.width: 1; border.color: Qt.alpha(Theme.outlineVariant, 0.55)
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text {
                                    text: modelData.name
                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: isEditing ? Theme.onSecondaryContainer : Theme.onSurface
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                                Text {
                                    text: String(modelData.col)
                                    font.family: Theme.monoFont; font.pixelSize: 10
                                    color: isEditing ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                }
                            }
                            MaterialSymbol {
                                visible: isEditing || swMouse.containsMouse
                                text: "edit"
                                iconSize: 14
                                color: isEditing ? Theme.primary : Theme.onSurfaceVariant
                            }
                        }
                        MouseArea {
                            id: swMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openTokenEditor(modelData.key, modelData.name, modelData.col)
                        }
                    }
                }
            }

            // Inline Manual Color Editor
            Rectangle {
                id: tokenEditorBox
                visible: root.editingKey !== ""
                Layout.fillWidth: true
                implicitHeight: editorCol.implicitHeight + 24
                radius: 16
                color: Theme.surface

                ColumnLayout {
                    id: editorCol
                    anchors.fill: parent; anchors.margins: 14
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            width: 36; height: 36; radius: 10
                            color: root.parseHex(root.editHex) ? root.parseHex(root.editHex).hex : Theme.surfaceContainerHigh
                            border.width: 1; border.color: Qt.alpha(Theme.outline, 0.4)
                        }

                        Text {
                            text: Translation.tr("Edit ") + root.editingLabel
                            font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Bold
                            color: Theme.onSurface
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            implicitWidth: 112; implicitHeight: 34; radius: 10
                            color: Theme.surfaceContainerHigh
                            TextInput {
                                id: hexField
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                verticalAlignment: Text.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: root.editHex
                                color: Theme.onSurface
                                font.family: Theme.monoFont; font.pixelSize: 13; font.weight: Font.DemiBold
                                clip: true
                                onTextEdited: root.setFromHexInput(text)
                                Keys.onReturnPressed: root.applyTokenEdit()
                            }
                        }

                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            tonal: true
                            materialIcon: "content_copy"
                            tooltip: Translation.tr("Copy Hex")
                            onClicked: {
                                Quickshell.clipboardText = root.editHex;
                                root.showToast(`Copied ${root.editingLabel} (${root.editHex})`);
                            }
                        }

                        KansoIconButton {
                            implicitWidth: 34; implicitHeight: 34
                            materialIcon: "close"
                            tooltip: Translation.tr("Close Editor")
                            onClicked: root.editingKey = ""
                        }
                    }

                    // RGB Sliders
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: "R"; Layout.preferredWidth: 16; font.family: Theme.monoFont; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.error }
                            KansoSlider {
                                Layout.fillWidth: true
                                from: 0; to: 255; stepSize: 1
                                value: root.editR
                                onMoved: (v) => { root.editR = Math.round(v); root.editHex = root.rgbToHex(root.editR, root.editG, root.editB); }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: "G"; Layout.preferredWidth: 16; font.family: Theme.monoFont; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.success }
                            KansoSlider {
                                Layout.fillWidth: true
                                from: 0; to: 255; stepSize: 1
                                value: root.editG
                                onMoved: (v) => { root.editG = Math.round(v); root.editHex = root.rgbToHex(root.editR, root.editG, root.editB); }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 10
                            Text { text: "B"; Layout.preferredWidth: 16; font.family: Theme.monoFont; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.primary }
                            KansoSlider {
                                Layout.fillWidth: true
                                from: 0; to: 255; stepSize: 1
                                value: root.editB
                                onMoved: (v) => { root.editB = Math.round(v); root.editHex = root.rgbToHex(root.editR, root.editG, root.editB); }
                            }
                        }
                    }

                    // Quick Nord / Palette Swatch Strip + Actions
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: ["#2e3440", "#242933", "#1d212a", "#3b4252", "#4c566a", "#88c0d0", "#81a1c1", "#a3be8c", "#b48ead", "#ebcb8b", "#e06c75", "#eceff4"]
                            Rectangle {
                                required property string modelData
                                width: 22; height: 22; radius: 11
                                color: modelData
                                border.width: root.editHex.toLowerCase() === modelData ? 2 : 1
                                border.color: root.editHex.toLowerCase() === modelData ? Theme.primary : Qt.alpha(Theme.outlineVariant, 0.7)
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setFromHexInput(modelData)
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        KansoPillButton {
                            text: Translation.tr("Reset to Nord")
                            implicitHeight: 34
                            variant: KansoPillButton.Variant.Tonal
                            onClicked: {
                                root.editingKey = "";
                                root.selectedAccent = "";
                                root.selectedMode = "dark";
                                root.applyPreset("nord");
                                root.showToast("Reset palette to Nord #2e3440");
                            }
                        }

                        KansoPillButton {
                            text: Translation.tr("Apply Globally")
                            materialIcon: "check"
                            implicitHeight: 34
                            variant: KansoPillButton.Variant.Filled
                            onClicked: root.applyTokenEdit()
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(80, colordCol.implicitHeight + 24)
                radius: 14
                color: Theme.surface
                ColumnLayout {
                    id: colordCol
                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: Translation.tr("colord Display Profiles")
                            font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.primary
                            Layout.fillWidth: true
                        }
                        KansoPillButton {
                            text: Translation.tr("Refresh")
                            materialIcon: "refresh"
                            implicitHeight: 30
                            variant: KansoPillButton.Variant.Tonal
                            onClicked: { colordProc.running = false; colordProc.running = true; }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.colordInfo
                        font.family: Theme.monoFont; font.pixelSize: 11
                        color: Theme.onSurfaceVariant
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }
}
