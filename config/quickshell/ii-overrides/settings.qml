//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Adjust this to make the app smaller or larger
//@ pragma Env QT_SCALE_FACTOR=1

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF

ApplicationWindow {
    id: root
    property string firstRunFilePath: CF.FileUtils.trimFileProtocol(`${Directories.state}/user/first_run.txt`)
    property string firstRunFileContent: "This file is just here to confirm you've been greeted :>"
    property real contentPadding: 8
    property bool showNextTime: false
    property var pages: [
        {
            name: Translation.tr("Home"),
            icon: "home",
            keywords: "home dashboard overview system storage display wifi",
            component: "modules/settings/HomeConfig.qml"
        },
        {
            name: Translation.tr("Network & Wi-Fi"),
            icon: "wifi",
            keywords: "wifi network ethernet internet vpn ip dns rete",
            component: "modules/settings/SystemNetwork.qml"
        },
        {
            name: Translation.tr("Bluetooth"),
            icon: "bluetooth",
            keywords: "bluetooth pair devices audio headphones",
            component: "modules/settings/SystemBluetooth.qml"
        },
        {
            name: Translation.tr("Displays"),
            icon: "monitor",
            keywords: "displays monitor screen resolution refresh hz scale schermi",
            component: "modules/settings/SystemDisplays.qml"
        },
        {
            name: Translation.tr("Power & Battery"),
            icon: "battery_charging_full",
            keywords: "system power battery performance sleep lock batteria energia",
            component: "modules/settings/SystemPower.qml"
        },
        {
            name: Translation.tr("Time & Language"),
            icon: "translate",
            keywords: "general language audio volume sound time clock",
            component: "modules/settings/GeneralConfig.qml"
        },
        {
            name: Translation.tr("Topbar"),
            icon: "toast",
            iconRotation: 180,
            keywords: "bar topbar weather meteo city clock workspaces battery tray autohide",
            component: "modules/settings/BarConfig.qml"
        },
        {
            name: Translation.tr("Personalization"),
            icon: "palette",
            keywords: "wallpaper theme color dark light background clock weather sfondo orologio",
            component: "modules/settings/QuickConfig.qml"
        },
        {
            name: Translation.tr("Desktop Widgets"),
            icon: "widgets",
            keywords: "widgets vitals media tasks weather",
            component: "modules/settings/WidgetsConfig.qml"
        },
        {
            name: Translation.tr("Dock & Interface"),
            icon: "bottom_app_bar",
            keywords: "interface dock hide dash animations",
            component: "modules/settings/InterfaceConfig.qml"
        },
        {
            name: Translation.tr("Apps & Services"),
            icon: "settings",
            keywords: "services weather meteo gps resources update interval ai",
            component: "modules/settings/ServicesConfig.qml"
        },
        {
            name: Translation.tr("About"),
            icon: "info",
            keywords: "about version kanso fedora info",
            component: "modules/settings/About.qml"
        },
        {
            name: Translation.tr("Graphics Tablet"),
            icon: "stylus",
            keywords: "tablet stylus pen xp-pen wacom drawing pressure krita tavoletta",
            component: "modules/settings/SystemTablet.qml"
        },
        {
            name: Translation.tr("Updates"),
            icon: "system_update",
            keywords: "updates software dnf flatpak upgrade remind notifications aggiornamenti",
            component: "modules/settings/SystemUpdates.qml"
        }
    ]
    property int currentPage: parseInt(Quickshell.env("KANSO_SETTINGS_PAGE") || "0") || 0
    property string searchQuery: ""
    readonly property var searchIndex: [
        { title: "Wallpaper & Color Theme", category: "Quick", icon: "palette", page: 0, keywords: "wallpaper theme color sfondo tema" },
        { title: "Dark / Light Mode", category: "Quick", icon: "dark_mode", page: 0, keywords: "dark light mode scuro chiaro" },
        { title: "Wi-Fi Radio & Networks", category: "Network", icon: "wifi", page: 1, keywords: "wifi network internet connect ssid rete" },
        { title: "Bluetooth Devices & Discovery", category: "Bluetooth", icon: "bluetooth", page: 2, keywords: "bluetooth pair devices audio" },
        { title: "Display Resolution & Refresh Rate (60Hz / 120Hz)", category: "Displays", icon: "monitor", page: 3, keywords: "display resolution refresh rate hz 60 120 schermo" },
        { title: "Display Scale", category: "Displays", icon: "zoom_in", page: 3, keywords: "display scale zoom dpi scaling" },
        { title: "Graphics Tablet & Stylus Pressure (XP-Pen)", category: "Graphics Tablet", icon: "stylus", page: 12, keywords: "tablet stylus pen xp-pen wacom pressure area tavoletta krita" },
        { title: "Power Profile & Battery", category: "System", icon: "battery_charging_full", page: 4, keywords: "power battery performance balanced powersave batteria" },
        { title: "Language & Region", category: "General", icon: "translate", page: 5, keywords: "language region lingua" },
        { title: "Audio & Volume Protection", category: "General", icon: "volume_up", page: 5, keywords: "audio volume sound protection" },
        { title: "Topbar: Automatically Hide", category: "Bar", icon: "visibility_off", page: 6, keywords: "bar topbar autohide hide nascondi" },
        { title: "Topbar: Position & Corner Style", category: "Bar", icon: "toast", page: 6, keywords: "bar position top bottom float hug pill" },
        { title: "Topbar: Screen Snip & Record Buttons", category: "Bar", icon: "screenshot_region", page: 6, keywords: "snip screenshot record utility buttons" },
        { title: "Weather: City Name", category: "Bar", icon: "location_city", page: 6, keywords: "weather meteo city citta location" },
        { title: "Weather: Enable on Topbar", category: "Bar", icon: "cloud", page: 6, keywords: "weather meteo enable topbar" },
        { title: "Weather: Fahrenheit / Celsius", category: "Bar", icon: "thermostat", page: 6, keywords: "weather meteo fahrenheit celsius unit temperatura" },
        { title: "Weather: GPS Location", category: "Bar", icon: "assistant_navigation", page: 6, keywords: "weather meteo gps location" },
        { title: "Workspaces: Always Show Numbers", category: "Bar", icon: "counter_1", page: 6, keywords: "workspaces numbers barra" },
        { title: "Background Clock & Weather Widget", category: "Background", icon: "schedule", page: 7, keywords: "background clock orologio widget cookie" },
        { title: "Desktop Widgets (Vitals, Media, Tasks)", category: "Widgets", icon: "widgets", page: 8, keywords: "widgets vitals cpu ram battery media tasks" },
        { title: "Dock: Hide Dock by Default", category: "Interface", icon: "dock_to_bottom", page: 9, keywords: "dock dash hide default nascondi" },
        { title: "Dock: Hover to Reveal & Pinned Apps", category: "Interface", icon: "mouse", page: 9, keywords: "dock dash hover reveal" },
        { title: "Agy AI Agent (Effort & Model)", category: "Services", icon: "smart_toy", page: 10, keywords: "agy ai assistant model effort prompt" },
        { title: "Resources Update Interval", category: "Services", icon: "speed", page: 10, keywords: "services resources update interval cpu polling" },
        { title: "About Kanso DE", category: "About", icon: "info", page: 11, keywords: "about version fedora kanso info" },
        { title: "Software & System Updates", category: "Updates", icon: "system_update", page: 13, keywords: "updates software dnf flatpak upgrade remind aggiornamenti" }
    ]
    readonly property var searchResults: {
        const q = root.searchQuery.trim().toLowerCase();
        if (!q) return [];
        return root.searchIndex.filter(item =>
            item.title.toLowerCase().includes(q)
            || item.category.toLowerCase().includes(q)
            || item.keywords.toLowerCase().includes(q)
        );
    }

    visible: true
    onClosing: Qt.quit()
    title: "Kanso Settings"

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme()
        Config.readWriteDelay = 0 // Settings app always only sets one var at a time so delay isn't needed
    }

    minimumWidth: 750
    minimumHeight: 500
    width: 1100
    height: 750
    color: Appearance.m3colors.m3surface

    Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

    ColumnLayout {
        anchors {
            fill: parent
            margins: contentPadding
        }

        Keys.onPressed: (event) => {
            if (event.modifiers === Qt.ControlModifier) {
                if (event.key === Qt.Key_PageDown) {
                    root.currentPage = Math.min(root.currentPage + 1, root.pages.length - 1)
                    event.accepted = true;
                } 
                else if (event.key === Qt.Key_PageUp) {
                    root.currentPage = Math.max(root.currentPage - 1, 0)
                    event.accepted = true;
                }
                else if (event.key === Qt.Key_Tab) {
                    root.currentPage = (root.currentPage + 1) % root.pages.length;
                    event.accepted = true;
                }
                else if (event.key === Qt.Key_Backtab) {
                    root.currentPage = (root.currentPage - 1 + root.pages.length) % root.pages.length;
                    event.accepted = true;
                }
            }
        }

        RowLayout { // Window content with navigation rail and content pane
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: contentPadding
            Item {
                id: navRailWrapper
                Layout.fillHeight: true
                Layout.margins: 5
                clip: true
                implicitWidth: navRail.expanded ? Math.max(212, navTabArray.implicitWidth + 8) : fab.baseSize
                Behavior on implicitWidth {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                NavigationRail { // Window content with navigation rail and content pane
                    id: navRail
                    anchors.fill: parent
                    spacing: 10
                    expanded: root.width > 900
                    
                    NavigationRailExpandButton {
                        focus: root.visible
                    }

                    FloatingActionButton {
                        id: fab
                        property bool justCopied: false
                        iconText: justCopied ? "check" : "edit"
                        buttonText: justCopied ? Translation.tr("Path copied") : Translation.tr("Config file")
                        expanded: navRail.expanded
                        downAction: () => {
                            Qt.openUrlExternally(`${Directories.config}/illogical-impulse/config.json`);
                        }
                        altAction: () => {
                            Quickshell.clipboardText = CF.FileUtils.trimFileProtocol(`${Directories.config}/illogical-impulse/config.json`);
                            fab.justCopied = true;
                            revertTextTimer.restart()
                        }

                        Timer {
                            id: revertTextTimer
                            interval: 1500
                            onTriggered: {
                                fab.justCopied = false;
                            }
                        }

                        StyledToolTip {
                            text: Translation.tr("Open the shell config file\nAlternatively right-click to copy path")
                        }
                    }

                    Rectangle {
                        visible: navRail.expanded
                        Layout.fillWidth: true
                        Layout.rightMargin: 4
                        implicitHeight: 38
                        radius: Appearance.rounding.full
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: settingsSearchInput.activeFocus ? 1 : 0
                        border.color: Appearance.colors.colPrimary
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 6
                            MaterialSymbol {
                                text: "search"
                                iconSize: 16
                                color: settingsSearchInput.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                            }
                            TextInput {
                                id: settingsSearchInput
                                Layout.fillWidth: true
                                color: Appearance.colors.colOnLayer0
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.small
                                clip: true
                                onTextChanged: {
                                    root.searchQuery = text;
                                }
                                Keys.onReturnPressed: {
                                    if (root.searchResults.length > 0) {
                                        root.currentPage = root.searchResults[0].page;
                                        settingsSearchInput.text = "";
                                    }
                                }
                                Keys.onEscapePressed: settingsSearchInput.text = ""
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: Translation.tr("Search settings...")
                                    color: Appearance.colors.colSubtext
                                    font: parent.font
                                    visible: !parent.text
                                }
                            }
                            RippleButton {
                                visible: settingsSearchInput.text.length > 0
                                implicitWidth: 22
                                implicitHeight: 22
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                onClicked: settingsSearchInput.text = ""
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 14
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }

                    StyledFlickable {
                        id: navScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 4
                        clip: true
                        contentWidth: width
                        contentHeight: navTabArray.implicitHeight + 8

                        function ensureActiveVisible() {
                            const itemHeight = 56;
                            const targetY = root.currentPage * itemHeight;
                            if (targetY < contentY) {
                                contentY = targetY;
                            } else if (targetY + itemHeight > contentY + height) {
                                contentY = Math.max(0, targetY + itemHeight - height);
                            }
                        }

                        Connections {
                            target: root
                            function onCurrentPageChanged() {
                                navScroll.ensureActiveVisible();
                            }
                        }

                        NavigationRailTabArray {
                            id: navTabArray
                            width: navScroll.width
                            Layout.topMargin: 0
                            currentIndex: root.currentPage
                            expanded: navRail.expanded
                            Repeater {
                                model: root.pages
                                NavigationRailButton {
                                    required property var index
                                    required property var modelData
                                    toggled: root.currentPage === index
                                    onPressed: root.currentPage = index;
                                    expanded: navRail.expanded
                                    buttonIcon: modelData.icon
                                    buttonIconRotation: modelData.iconRotation || 0
                                    buttonText: modelData.name
                                    showToggledHighlight: false
                                }
                            }
                        }
                    }
                }
            }
            Rectangle { // Raised Material 3 tonal surface
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Appearance.m3colors.m3surfaceContainerLow
                radius: 28
                clip: true

                Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

                Loader {
                    id: pageLoader
                    anchors.fill: parent
                    opacity: 1.0
                    visible: root.searchQuery.trim() === ""

                    active: Config.ready
                    Component.onCompleted: {
                        source = root.pages[root.currentPage].component
                    }

                    Connections {
                        target: pageLoader.item
                        ignoreUnknownSignals: true
                        function onOpenPageRequested(pageIndex) {
                            root.currentPage = pageIndex;
                        }
                    }

                    Connections {
                        target: root
                        function onCurrentPageChanged() {
                            switchAnim.complete();
                            switchAnim.start();
                        }
                    }

                    SequentialAnimation {
                        id: switchAnim

                        NumberAnimation {
                            target: pageLoader
                            properties: "opacity"
                            from: 1
                            to: 0
                            duration: 100
                            easing.type: Appearance.animation.elementMoveExit.type
                            easing.bezierCurve: Appearance.animationCurves.emphasizedFirstHalf
                        }
                        ParallelAnimation {
                            PropertyAction {
                                target: pageLoader
                                property: "source"
                                value: root.pages[root.currentPage].component
                            }
                            PropertyAction {
                                target: pageLoader
                                property: "anchors.topMargin"
                                value: 20
                            }
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: pageLoader
                                properties: "opacity"
                                from: 0
                                to: 1
                                duration: 200
                                easing.type: Appearance.animation.elementMoveEnter.type
                                easing.bezierCurve: Appearance.animationCurves.emphasizedLastHalf
                            }
                            NumberAnimation {
                                target: pageLoader
                                properties: "anchors.topMargin"
                                to: 0
                                duration: 200
                                easing.type: Appearance.animation.elementMoveEnter.type
                                easing.bezierCurve: Appearance.animationCurves.emphasizedLastHalf
                            }
                        }
                    }
                }

                // Live Individual-Setting Search Results
                ListView {
                    anchors.fill: parent
                    anchors.margins: 16
                    visible: root.searchQuery.trim() !== ""
                    clip: true
                    spacing: 6
                    model: root.searchResults
                    delegate: RippleButton {
                        required property var modelData
                        width: ListView.view.width
                        implicitHeight: 54
                        buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainer
                        colBackgroundHover: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: {
                            root.currentPage = modelData.page;
                            settingsSearchInput.text = "";
                        }
                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12
                            MaterialSymbol {
                                text: modelData.icon
                                iconSize: 20
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.title
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                            }
                            Rectangle {
                                implicitWidth: catLbl.implicitWidth + 16
                                implicitHeight: 24
                                radius: Appearance.rounding.full
                                color: Appearance.m3colors.m3secondaryContainer
                                StyledText {
                                    id: catLbl
                                    anchors.centerIn: parent
                                    text: modelData.category
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.m3colors.m3onSecondaryContainer
                                }
                            }
                        }
                    }
                    StyledText {
                        anchors.centerIn: parent
                        visible: root.searchResults.length === 0
                        text: Translation.tr("No matching settings found")
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }
    }
}
