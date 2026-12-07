pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

PopupWindow {
    id: root
    property bool show: false
    property var dockScope: null
    property string searchQuery: ""

    anchor {
        window: root.QsWindow?.window ?? null
        adjustment: PopupAdjustment.Slide
        gravity: Edges.Top
        edges: Edges.Top
    }

    visible: panelBg.opacity > 0
    color: "transparent"
    implicitWidth: 520 + Appearance.sizes.elevationMargin * 2
    implicitHeight: 500 + Appearance.sizes.elevationMargin * 2

    function open() {
        searchQuery = "";
        searchInput.text = "";
        show = true;
        searchInput.forceActiveFocus();
    }

    function close() {
        show = false;
    }

    function toggle() {
        if (show) close();
        else open();
    }

    readonly property var filteredApps: {
        const q = root.searchQuery.trim().toLowerCase();
        const allApps = Array.from(DesktopEntries.applications.values)
            .filter(e => e && !e.noDisplay && e.name && e.id);
        allApps.sort((a, b) => a.name.localeCompare(b.name));
        if (!q) return allApps;
        return allApps.filter(e =>
            e.name.toLowerCase().includes(q) ||
            e.id.toLowerCase().includes(q)
        );
    }

    Item {
        anchors.fill: parent

        Keys.onEscapePressed: root.close()

        StyledRectangularShadow {
            target: panelBg
            opacity: root.show ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        Rectangle {
            id: panelBg
            anchors {
                fill: parent
                margins: Appearance.sizes.elevationMargin
            }
            opacity: root.show ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            color: Appearance.colors.colLayer0
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            radius: Appearance.rounding.large

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    MaterialSymbol {
                        text: "tune"
                        iconSize: 20
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: "Customize Dash"
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer0
                    }
                    RippleButton {
                        implicitWidth: 28
                        implicitHeight: 28
                        buttonRadius: Appearance.rounding.full
                        onClicked: root.close()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colOnLayer0
                        }
                    }
                }

                // Quick settings row
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: settingsGrid.implicitHeight + 16
                    color: Appearance.m3colors.m3surfaceContainer
                    radius: Appearance.rounding.normal

                    GridLayout {
                        id: settingsGrid
                        anchors.fill: parent
                        anchors.margins: 8
                        columns: 2
                        columnSpacing: 12
                        rowSpacing: 8

                        // Always visible
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.small
                            toggled: Config.options?.dock.pinnedOnStartup ?? false
                            onClicked: {
                                const next = !(Config.options?.dock.pinnedOnStartup ?? false);
                                Config.options.dock.pinnedOnStartup = next;
                                if (root.dockScope) root.dockScope.pinned = next;
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                MaterialSymbol {
                                    text: "keep"
                                    iconSize: 16
                                    color: (Config.options?.dock.pinnedOnStartup ?? false) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "Always visible"
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: (Config.options?.dock.pinnedOnStartup ?? false) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        // Auto-hide hover
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.small
                            toggled: Config.options?.dock.hoverToReveal ?? true
                            onClicked: {
                                Config.options.dock.hoverToReveal = !(Config.options?.dock.hoverToReveal ?? true);
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                MaterialSymbol {
                                    text: "visibility"
                                    iconSize: 16
                                    color: (Config.options?.dock.hoverToReveal ?? true) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "Reveal on hover"
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: (Config.options?.dock.hoverToReveal ?? true) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        // Monochrome icons
                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            buttonRadius: Appearance.rounding.small
                            toggled: Config.options?.dock.monochromeIcons ?? false
                            onClicked: {
                                Config.options.dock.monochromeIcons = !(Config.options?.dock.monochromeIcons ?? false);
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                MaterialSymbol {
                                    text: "contrast"
                                    iconSize: 16
                                    color: (Config.options?.dock.monochromeIcons ?? false) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "Monochrome icons"
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: (Config.options?.dock.monochromeIcons ?? false) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                }
                            }
                        }

                        // Height control
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            StyledText {
                                Layout.fillWidth: true
                                text: "Size: " + Math.round(Config.options?.dock.height ?? 60) + "px"
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnLayer0
                            }
                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: Appearance.rounding.small
                                onClicked: {
                                    Config.options.dock.height = Math.max(48, (Config.options?.dock.height ?? 60) - 4);
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "remove"
                                    iconSize: 16
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: Appearance.rounding.small
                                onClicked: {
                                    Config.options.dock.height = Math.min(88, (Config.options?.dock.height ?? 60) + 4);
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "add"
                                    iconSize: 16
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }
                    }
                }

                // Pinned apps order section
                StyledText {
                    text: "Pinned Icons (" + (Config.options?.dock.pinnedApps?.length ?? 0) + ")"
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colSubtext
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 136
                    color: Appearance.m3colors.m3surfaceContainer
                    radius: Appearance.rounding.normal
                    clip: true

                    ListView {
                        id: pinnedList
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 4
                        clip: true
                        model: Config.options?.dock.pinnedApps ?? []

                        delegate: Rectangle {
                            id: pinnedRow
                            required property string modelData
                            required property int index
                            readonly property var entry: DesktopEntries.heuristicLookup(modelData)
                            width: pinnedList.width
                            height: 36
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 8

                                IconImage {
                                    source: Quickshell.iconPath(pinnedRow.entry?.icon || AppSearch.guessIcon(pinnedRow.modelData), "application-x-executable")
                                    implicitSize: 22
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: pinnedRow.entry?.name || pinnedRow.modelData
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer0
                                }
                                RippleButton {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    enabled: pinnedRow.index > 0
                                    opacity: enabled ? 1 : 0.35
                                    buttonRadius: Appearance.rounding.small
                                    onClicked: TaskbarApps.moveLeft(pinnedRow.modelData)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "arrow_upward"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                                RippleButton {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    enabled: pinnedRow.index < (Config.options?.dock.pinnedApps?.length ?? 0) - 1
                                    opacity: enabled ? 1 : 0.35
                                    buttonRadius: Appearance.rounding.small
                                    onClicked: TaskbarApps.moveRight(pinnedRow.modelData)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "arrow_downward"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                                RippleButton {
                                    implicitWidth: 26
                                    implicitHeight: 26
                                    buttonRadius: Appearance.rounding.small
                                    onClicked: TaskbarApps.removePin(pinnedRow.modelData)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "close"
                                        iconSize: 15
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                        }
                    }
                }

                // Add apps section
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        text: "Add / Remove Apps"
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainer
                        border.width: 1
                        border.color: searchInput.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border

                        TextField {
                            id: searchInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            placeholderText: "Search installed apps..."
                            placeholderTextColor: Appearance.colors.colSubtext
                            color: Appearance.colors.colOnLayer0
                            font.pixelSize: Appearance.font.pixelSize.small
                            background: Item {}
                            onTextChanged: root.searchQuery = text
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: Appearance.m3colors.m3surfaceContainer
                    radius: Appearance.rounding.normal
                    clip: true

                    ListView {
                        id: allAppsList
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 4
                        clip: true
                        model: root.filteredApps

                        delegate: Rectangle {
                            id: appRow
                            required property var modelData
                            readonly property bool pinned: TaskbarApps.isPinned(modelData.id)
                            width: allAppsList.width
                            height: 34
                            radius: Appearance.rounding.small
                            color: Appearance.colors.colLayer1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 8

                                IconImage {
                                    source: Quickshell.iconPath(appRow.modelData.icon || AppSearch.guessIcon(appRow.modelData.id), "application-x-executable")
                                    implicitSize: 20
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: appRow.modelData.name
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer0
                                }
                                RippleButton {
                                    implicitWidth: 28
                                    implicitHeight: 26
                                    toggled: appRow.pinned
                                    buttonRadius: Appearance.rounding.small
                                    onClicked: TaskbarApps.togglePin(appRow.modelData.id)
                                    contentItem: MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: appRow.pinned ? "check" : "add"
                                        iconSize: 16
                                        color: appRow.pinned ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
