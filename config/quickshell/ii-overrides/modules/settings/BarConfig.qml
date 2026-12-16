import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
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

    readonly property var defaultUtilOrder: [
        "colorPicker", "googleLens", "screenSnip", "screenRecord",
        "ocr", "clipboard", "nightLight", "performanceProfile",
        "calculator", "micToggle", "darkMode", "keyboard"
    ]

    readonly property var utilMeta: ({
        colorPicker:        { icon: "colorize",              title: "Color Picker",          sub: "Pick pixel color (HEX, RGB, HSL)" },
        googleLens:         { icon: "image_search",          title: "Google Lens",           sub: "Search selected screen region in browser" },
        screenSnip:         { icon: "screenshot_region",     title: "Screenshot Region",     sub: "Capture area, window, or full screen" },
        screenRecord:       { icon: "videocam",              title: "Screen Recorder",       sub: "Record selected screen area" },
        ocr:                { icon: "text_fields",           title: "OCR Text Extract",      sub: "Extract copyable text from screen" },
        clipboard:          { icon: "content_paste",         title: "Clipboard History",     sub: "Open copied text & image history" },
        nightLight:         { icon: "wb_twilight",           title: "Night Light",           sub: "Toggle warm color temperature" },
        performanceProfile: { icon: "speed",                 title: "Power Profile",         sub: "Cycle Power Saver / Balanced / Performance" },
        calculator:         { icon: "calculate",             title: "Calculator",            sub: "Launch Kanso Calculator" },
        micToggle:          { icon: "mic",                   title: "Microphone Mute",       sub: "Mute or unmute default audio input" },
        darkMode:           { icon: "dark_mode",             title: "Dark / Light Theme",    sub: "Switch wallpaper & shell color mode" },
        keyboard:           { icon: "keyboard",              title: "On-Screen Keyboard",    sub: "Toggle virtual touch keyboard" }
    })

    readonly property var currentOrder: {
        const raw = Config.options?.bar.utilButtons.order;
        const base = (raw && raw.length > 0) ? Array.from(raw) : defaultUtilOrder.slice();
        for (let i = 0; i < defaultUtilOrder.length; i++) {
            if (base.indexOf(defaultUtilOrder[i]) < 0) base.push(defaultUtilOrder[i]);
        }
        return base;
    }

    function isUtilEnabled(id) {
        const ub = Config.options.bar.utilButtons;
        switch (id) {
            case "colorPicker": return ub.showColorPicker;
            case "googleLens": return ub.showGoogleLens;
            case "screenSnip": return ub.showScreenSnip;
            case "screenRecord": return ub.showScreenRecord;
            case "ocr": return ub.showOcr;
            case "clipboard": return ub.showClipboard;
            case "nightLight": return ub.showNightLight;
            case "performanceProfile": return ub.showPerformanceProfileToggle;
            case "calculator": return ub.showCalculator;
            case "micToggle": return ub.showMicToggle;
            case "darkMode": return ub.showDarkModeToggle;
            case "keyboard": return ub.showKeyboardToggle;
            default: return false;
        }
    }

    function setUtilEnabled(id, val) {
        const ub = Config.options.bar.utilButtons;
        switch (id) {
            case "colorPicker": ub.showColorPicker = val; break;
            case "googleLens": ub.showGoogleLens = val; break;
            case "screenSnip": ub.showScreenSnip = val; break;
            case "screenRecord": ub.showScreenRecord = val; break;
            case "ocr": ub.showOcr = val; break;
            case "clipboard": ub.showClipboard = val; break;
            case "nightLight": ub.showNightLight = val; break;
            case "performanceProfile": ub.showPerformanceProfileToggle = val; break;
            case "calculator": ub.showCalculator = val; break;
            case "micToggle": ub.showMicToggle = val; break;
            case "darkMode": ub.showDarkModeToggle = val; break;
            case "keyboard": ub.showKeyboardToggle = val; break;
        }
    }

    function moveUtil(idx, delta) {
        const nextIdx = idx + delta;
        if (nextIdx < 0 || nextIdx >= currentOrder.length) return;
        const copy = currentOrder.slice();
        const item = copy.splice(idx, 1)[0];
        copy.splice(nextIdx, 0, item);
        Config.options.bar.utilButtons.order = copy;
    }

    function applyPreset(kind) {
        const ub = Config.options.bar.utilButtons;
        if (kind === "minimal") {
            ub.showSnapLayouts = true;
            ub.showColorPicker = true;
            ub.showGoogleLens = true;
            ub.showScreenSnip = true;
            ub.showScreenRecord = false;
            ub.showOcr = false;
            ub.showClipboard = false;
            ub.showNightLight = false;
            ub.showPerformanceProfileToggle = false;
            ub.showCalculator = false;
            ub.showMicToggle = false;
            ub.showDarkModeToggle = false;
            ub.showKeyboardToggle = false;
        } else if (kind === "standard") {
            ub.showSnapLayouts = true;
            ub.showColorPicker = true;
            ub.showGoogleLens = true;
            ub.showScreenSnip = true;
            ub.showScreenRecord = true;
            ub.showOcr = true;
            ub.showClipboard = true;
            ub.showNightLight = true;
            ub.showPerformanceProfileToggle = true;
            ub.showCalculator = true;
            ub.showMicToggle = false;
            ub.showDarkModeToggle = false;
            ub.showKeyboardToggle = false;
        } else if (kind === "all") {
            ub.showSnapLayouts = true;
            ub.showColorPicker = true;
            ub.showGoogleLens = true;
            ub.showScreenSnip = true;
            ub.showScreenRecord = true;
            ub.showOcr = true;
            ub.showClipboard = true;
            ub.showNightLight = true;
            ub.showPerformanceProfileToggle = true;
            ub.showCalculator = true;
            ub.showMicToggle = true;
            ub.showDarkModeToggle = true;
            ub.showKeyboardToggle = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Position & Style")
            description: Translation.tr("Control topbar placement, autohide, and corner geometry.")

            KansoActionRow {
                iconName: "toast"
                title: Translation.tr("Bar Position")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Top"), value: 0 },
                        { displayName: Translation.tr("Bottom"), value: 1 },
                        { displayName: Translation.tr("Left"), value: 2 },
                        { displayName: Translation.tr("Right"), value: 3 }
                    ]
                    currentIndex: (Config.options.bar.bottom ? 1 : 0) | (Config.options.bar.vertical ? 2 : 0)
                    onSelected: (idx, val) => {
                        Config.options.bar.bottom = (val & 1) !== 0;
                        Config.options.bar.vertical = (val & 2) !== 0;
                    }
                }
            }

            KansoActionRow {
                iconName: "page_header"
                title: Translation.tr("Corner Style")
                KansoDropdown {
                    model: [
                        { displayName: Translation.tr("Hug"), value: 0 },
                        { displayName: Translation.tr("Float"), value: 1 },
                        { displayName: Translation.tr("Rect"), value: 2 }
                    ]
                    currentIndex: Config.options.bar.cornerStyle
                    onSelected: (idx, val) => Config.options.bar.cornerStyle = val
                }
            }

            KansoActionRow {
                iconName: "visibility_off"
                title: Translation.tr("Automatically Hide Bar")
                subtitle: Translation.tr("Reveal topbar on edge hover or Super key")
                KansoSwitch {
                    checked: Config.options.bar.autoHide.enable
                    onToggled: (c) => Config.options.bar.autoHide.enable = c
                }
            }

            KansoActionRow {
                iconName: "split_scene"
                title: Translation.tr("Borderless Group Style")
                subtitle: Translation.tr("Use clean line-separated items instead of pills")
                KansoSwitch {
                    checked: Config.options.bar.borderless
                    onToggled: (c) => Config.options.bar.borderless = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Topbar Utility Buttons")
            description: Translation.tr("Toggle individual quick-action icons on or off and reorder how they appear in the topbar.")

            Flow {
                Layout.fillWidth: true
                Layout.margins: 8
                spacing: 8

                KansoPillButton {
                    text: Translation.tr("Minimal")
                    implicitHeight: 32
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: root.applyPreset("minimal")
                }
                KansoPillButton {
                    text: Translation.tr("Standard")
                    implicitHeight: 32
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: root.applyPreset("standard")
                }
                KansoPillButton {
                    text: Translation.tr("Enable All")
                    implicitHeight: 32
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: root.applyPreset("all")
                }
                KansoPillButton {
                    text: Translation.tr("Reset Order")
                    materialIcon: "restart_alt"
                    implicitHeight: 32
                    variant: KansoPillButton.Variant.Outlined
                    onClicked: Config.options.bar.utilButtons.order = root.defaultUtilOrder.slice()
                }
            }

            KansoActionRow {
                iconName: "view_quilt"
                title: Translation.tr("Snap Layouts Button")
                subtitle: Translation.tr("Show dedicated window snap layouts icon next to workspaces")
                KansoSwitch {
                    checked: Config.options.bar.utilButtons.showSnapLayouts
                    onToggled: (c) => Config.options.bar.utilButtons.showSnapLayouts = c
                }
            }

            Repeater {
                model: root.currentOrder
                delegate: KansoActionRow {
                    id: uRow
                    required property string modelData
                    required property int index
                    readonly property var meta: root.utilMeta[modelData] || { icon: "apps", title: modelData, sub: "" }
                    iconName: meta.icon
                    title: Translation.tr(meta.title)
                    subtitle: Translation.tr(meta.sub)

                    RowLayout {
                        spacing: 6
                        KansoIconButton {
                            implicitWidth: 30
                            implicitHeight: 30
                            materialIcon: "keyboard_arrow_up"
                            tooltip: Translation.tr("Move Left / Up")
                            enabled: uRow.index > 0
                            onClicked: root.moveUtil(uRow.index, -1)
                        }
                        KansoIconButton {
                            implicitWidth: 30
                            implicitHeight: 30
                            materialIcon: "keyboard_arrow_down"
                            tooltip: Translation.tr("Move Right / Down")
                            enabled: uRow.index < root.currentOrder.length - 1
                            onClicked: root.moveUtil(uRow.index, 1)
                        }
                        KansoSwitch {
                            checked: root.isUtilEnabled(uRow.modelData)
                            onToggled: (c) => root.setUtilEnabled(uRow.modelData, c)
                        }
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Workspaces & Tray")

            KansoActionRow {
                iconName: "counter_1"
                title: Translation.tr("Always Show Workspace Numbers")
                KansoSwitch {
                    checked: Config.options.bar.workspaces.alwaysShowNumbers
                    onToggled: (c) => Config.options.bar.workspaces.alwaysShowNumbers = c
                }
            }

            KansoActionRow {
                iconName: "award_star"
                title: Translation.tr("Show App Icons in Workspaces")
                KansoSwitch {
                    checked: Config.options.bar.workspaces.showAppIcons
                    onToggled: (c) => Config.options.bar.workspaces.showAppIcons = c
                }
            }

            KansoActionRow {
                iconName: "colors"
                title: Translation.tr("Monochrome Tray & Workspace Icons")
                KansoSwitch {
                    checked: Config.options.tray.monochromeIcons
                    onToggled: (c) => {
                        Config.options.tray.monochromeIcons = c;
                        Config.options.bar.workspaces.monochromeIcons = c;
                    }
                }
            }

            KansoActionRow {
                iconName: "notifications"
                title: Translation.tr("Show Unread Notification Count")
                KansoSwitch {
                    checked: Config.options.bar.indicators.notifications.showUnreadCount
                    onToggled: (c) => Config.options.bar.indicators.notifications.showUnreadCount = c
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Weather")

            KansoActionRow {
                iconName: "cloud"
                title: Translation.tr("Topbar Weather Widget")
                subtitle: Config.options.bar.weather.city ? ("City: " + Config.options.bar.weather.city) : Translation.tr("Using GPS / automatic location")
                KansoSwitch {
                    checked: Config.options.bar.weather.enable
                    onToggled: (c) => Config.options.bar.weather.enable = c
                }
            }

            KansoActionRow {
                iconName: "location_city"
                title: Translation.tr("Weather City")
                Rectangle {
                    implicitWidth: 200
                    implicitHeight: 36
                    radius: 18
                    color: Theme.surface
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: Config.options.bar.weather.city
                        color: Theme.onSurface
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodyMedium
                        clip: true
                        onTextEdited: Config.options.bar.weather.city = text
                        Text {
                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                            text: "e.g. Rome, Milan"
                            color: Theme.onSurfaceVariant; font: parent.font
                            visible: !parent.text
                        }
                    }
                }
            }
        }
    }
}
