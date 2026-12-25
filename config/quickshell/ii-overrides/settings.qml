//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env QT_SCALE_FACTOR=1

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

ApplicationWindow {
    id: root
    property bool sidebarCollapsed: false
    property real contentPadding: 8
    property int currentPage: parseInt(Quickshell.env("KANSO_SETTINGS_PAGE") || "0") || 0
    property string searchQuery: ""

    readonly property var pages: [
        { name: Translation.tr("Home"), icon: "home", component: "modules/settings/HomeConfig.qml" },
        { name: Translation.tr("Network & Wi-Fi"), icon: "wifi", component: "modules/settings/SystemNetwork.qml" },
        { name: Translation.tr("Bluetooth"), icon: "bluetooth", component: "modules/settings/SystemBluetooth.qml" },
        { name: Translation.tr("Displays"), icon: "monitor", component: "modules/settings/SystemDisplays.qml" },
        { name: Translation.tr("Power & Battery"), icon: "battery_charging_full", component: "modules/settings/SystemPower.qml" },
        { name: Translation.tr("Time & Language"), icon: "translate", component: "modules/settings/GeneralConfig.qml" },
        { name: Translation.tr("Topbar"), icon: "toast", iconRotation: 180, component: "modules/settings/BarConfig.qml" },
        { name: Translation.tr("Personalization"), icon: "palette", component: "modules/settings/QuickConfig.qml" },
        { name: Translation.tr("Desktop Widgets"), icon: "widgets", component: "modules/settings/WidgetsConfig.qml" },
        { name: Translation.tr("Dock & Interface"), icon: "bottom_app_bar", component: "modules/settings/InterfaceConfig.qml" },
        { name: Translation.tr("Apps & Services"), icon: "settings", component: "modules/settings/ServicesConfig.qml" },
        { name: Translation.tr("Graphics Tablet"), icon: "stylus", component: "modules/settings/SystemTablet.qml" },
        { name: Translation.tr("Updates"), icon: "system_update", component: "modules/settings/SystemUpdates.qml" },
        { name: Translation.tr("About"), icon: "info", component: "modules/settings/About.qml" }
    ]

    readonly property var searchIndex: [
        { title: "Wi-Fi Radio & Networks", category: "Network & Wi-Fi", icon: "wifi", page: 1, keywords: "wifi network internet connect ssid rete" },
        { title: "Bluetooth Devices & Discovery", category: "Bluetooth", icon: "bluetooth", page: 2, keywords: "bluetooth pair devices audio" },
        { title: "Display Resolution, Refresh Rate & Scale", category: "Displays", icon: "monitor", page: 3, keywords: "display resolution refresh rate hz 60 120 scale night light schermo" },
        { title: "Night Light & Color Temperature", category: "Displays", icon: "nightlight", page: 3, keywords: "night light temperature hyprsunset blue light" },
        { title: "Power Profile & Suspend Timeouts", category: "Power & Battery", icon: "battery_charging_full", page: 4, keywords: "power battery performance balanced powersave suspend sleep batteria" },
        { title: "Timezone, 24h Clock & Keyboard Layout", category: "Time & Language", icon: "translate", page: 5, keywords: "timezone clock 24h language keyboard layout lingua fuso orario" },
        { title: "Topbar Position, Autohide, Utility Icons & Weather", category: "Topbar", icon: "toast", page: 6, keywords: "bar topbar autohide weather workspaces tray utility buttons icons color picker lens screenshot recorder ocr clipboard nightlight barra" },
        { title: "Wallpaper, Global Palette & Color Profiles", category: "Personalization", icon: "palette", page: 7, keywords: "wallpaper theme palette color dark light pastel colord accent topbar dash sfondo tema" },
        { title: "Desktop Widgets (Vitals, Media, Tasks)", category: "Desktop Widgets", icon: "widgets", page: 8, keywords: "widgets vitals cpu ram media tasks clock weather" },
        { title: "Window Focus & Stacking", category: "Dock & Interface", icon: "flip_to_front", page: 9, keywords: "focus click hover mouse raise z-order stacking window tiling finestre cursore" },
        { title: "Dock & Lock Screen", category: "Dock & Interface", icon: "bottom_app_bar", page: 9, keywords: "dock dash hide lock hyprlock interface" },
        { title: "Default Apps, Resources, Captures & Search", category: "Apps & Services", icon: "settings", page: 10, keywords: "default apps browser images pdf documents links mime open with predefinite polling interval resources captures recording search" },
        { title: "Graphics Tablet & Stylus Pressure", category: "Graphics Tablet", icon: "stylus", page: 11, keywords: "tablet stylus pen xp-pen wacom pressure tavoletta" },
        { title: "Software & System Updates", category: "Updates", icon: "system_update", page: 12, keywords: "updates software dnf flatpak upgrade remind aggiornamenti" },
        { title: "About Kanso DE", category: "About", icon: "info", page: 13, keywords: "about version fedora kanso info" }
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
    minimumWidth: 780
    minimumHeight: 520
    width: 1100
    height: 750
    color: Theme.surface

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        Config.readWriteDelay = 0;
        if (currentPage < 0 || currentPage >= pages.length) currentPage = 0;
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: root.contentPadding
        spacing: root.contentPadding

        Keys.onPressed: (event) => {
            if (event.modifiers === Qt.ControlModifier) {
                if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Tab) {
                    root.currentPage = (root.currentPage + 1) % root.pages.length;
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Backtab) {
                    root.currentPage = (root.currentPage - 1 + root.pages.length) % root.pages.length;
                    event.accepted = true;
                } else if (event.key === Qt.Key_F) {
                    settingsSearchInput.forceActiveFocus();
                    event.accepted = true;
                }
            }
        }

        KansoSidebar {
            Layout.fillHeight: true
            collapsed: root.sidebarCollapsed
            items: root.pages
            currentIndex: root.currentPage
            onItemSelected: (idx) => {
                root.currentPage = idx;
                root.searchQuery = "";
                settingsSearchInput.text = "";
            }
            onToggleCollapsed: root.sidebarCollapsed = !root.sidebarCollapsed
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceContainerLow
            radius: Theme.radiusLarge
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                KansoHeaderBar {
                    showSidebarToggle: root.sidebarCollapsed
                    onSidebarToggleClicked: root.sidebarCollapsed = false

                    leftContent: Rectangle {
                        Layout.preferredWidth: 320
                        implicitHeight: 38
                        radius: 19
                        color: Theme.surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 8
                            MaterialSymbol {
                                text: "search"
                                iconSize: 17
                                color: settingsSearchInput.activeFocus ? Theme.primary : Theme.onSurfaceVariant
                            }
                            TextInput {
                                id: settingsSearchInput
                                Layout.fillWidth: true
                                color: Theme.onSurface
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.bodyMedium
                                clip: true
                                onTextChanged: root.searchQuery = text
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
                                    color: Theme.onSurfaceVariant
                                    font: parent.font
                                    visible: !parent.text
                                }
                            }
                            KansoIconButton {
                                visible: settingsSearchInput.text.length > 0
                                implicitWidth: 26; implicitHeight: 26
                                materialIcon: "close"
                                onClicked: settingsSearchInput.text = ""
                            }
                        }
                    }

                    rightContent: KansoIconButton {
                        tonal: true
                        materialIcon: "edit"
                        tooltip: Translation.tr("Open shell config JSON")
                        onClicked: Qt.openUrlExternally(`${Directories.config}/illogical-impulse/config.json`)
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: pageLoader
                        anchors.fill: parent
                        opacity: 1.0
                        visible: root.searchQuery.trim() === ""
                        active: Config.ready

                        Component.onCompleted: {
                            source = root.pages[root.currentPage].component;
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
                                property: "opacity"
                                from: 1.0; to: 0.0
                                duration: KansoMotion.durationCrossFade
                                easing.type: Easing.OutQuad
                            }
                            PropertyAction {
                                target: pageLoader
                                property: "source"
                                value: root.pages[root.currentPage].component
                            }
                            NumberAnimation {
                                target: pageLoader
                                property: "opacity"
                                from: 0.0; to: 1.0
                                duration: KansoMotion.durationCrossFade
                                easing.type: Easing.OutQuad
                            }
                        }
                    }

                    ListView {
                        anchors.fill: parent
                        anchors.margins: 24
                        visible: root.searchQuery.trim() !== ""
                        clip: true
                        spacing: 6
                        model: root.searchResults
                        delegate: KansoActionRow {
                            required property var modelData
                            width: ListView.view.width
                            clickable: true
                            showChevron: true
                            iconName: modelData.icon
                            title: modelData.title
                            subtitle: modelData.category
                            onClicked: {
                                root.currentPage = modelData.page;
                                settingsSearchInput.text = "";
                            }
                        }
                        KansoStatusPage {
                            anchors.fill: parent
                            visible: root.searchResults.length === 0
                            iconName: "search_off"
                            title: Translation.tr("No matching settings found")
                            description: Translation.tr("Try another keyword.")
                        }
                    }
                }
            }
        }
    }
}
