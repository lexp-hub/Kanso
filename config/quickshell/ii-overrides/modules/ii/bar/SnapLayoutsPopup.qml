pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

PopupWindow {
    id: root
    property bool show: false
    property string targetAddress: ""
    property var anchorItem: null

    anchor {
        window: root.QsWindow?.window ?? null
        adjustment: PopupAdjustment.Slide
        gravity: Edges.Bottom | Edges.Right
        edges: Edges.Bottom | Edges.Left
    }

    visible: panelBg.opacity > 0
    color: "transparent"
    implicitWidth: 370 + Appearance.sizes.elevationMargin * 2
    implicitHeight: panelCol.implicitHeight + 28 + Appearance.sizes.elevationMargin * 2

    function open() {
        targetAddress = HyprlandData.activeWindow?.address ?? "";
        show = true;
    }

    function close() {
        show = false;
    }

    function toggle() {
        if (show) close();
        else open();
    }

    function snapTarget(zone) {
        if (zone === "center") {
            if (targetAddress) {
                Quickshell.execDetached(["sh", "-c",
                    "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + targetAddress + "\" })' && kanso-tiler center"
                ]);
            } else {
                Quickshell.execDetached(["kanso-tiler", "center"]);
            }
        } else if (zone === "maximize") {
            if (targetAddress) {
                Quickshell.execDetached(["sh", "-c",
                    "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + targetAddress + "\" })' && kanso-tiler toggle-maximize"
                ]);
            } else {
                Quickshell.execDetached(["kanso-tiler", "toggle-maximize"]);
            }
        } else if (zone === "minimize") {
            if (targetAddress) {
                Quickshell.execDetached(["sh", "-c",
                    "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + targetAddress + "\" })' && kanso-tiler minimize"
                ]);
            } else {
                Quickshell.execDetached(["kanso-tiler", "minimize"]);
            }
        } else {
            if (targetAddress) {
                Quickshell.execDetached(["sh", "-c",
                    "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + targetAddress + "\" })' && kanso-tiler snap " + zone
                ]);
            } else {
                Quickshell.execDetached(["kanso-tiler", "snap", zone]);
            }
        }
        close();
    }

    readonly property var workspaceWindows: {
        const activeWsId = Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1;
        return (HyprlandData.windowList ?? []).filter(w =>
            w.workspace?.id === activeWsId && w.mapped && !w.hidden
        );
    }

    component SnapZone: Rectangle {
        id: zoneRect
        required property string zoneName
        property string tooltip: ""
        property bool hovered: zoneMouse.containsMouse
        radius: 5
        color: hovered ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
        border.width: 1
        border.color: hovered ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        MouseArea {
            id: zoneMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.snapTarget(zoneRect.zoneName)
        }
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
            scale: root.show ? 1.0 : 0.94
            transformOrigin: Item.Top
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            Behavior on scale {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            color: Appearance.colors.colLayer0
            border.width: 1
            border.color: Appearance.colors.colLayer0Border
            radius: Appearance.rounding.large

            ColumnLayout {
                id: panelCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 14
                }
                spacing: 10

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    MaterialSymbol {
                        text: "view_quilt"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: "Snap Layouts"
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer0
                    }
                    RippleButton {
                        implicitWidth: 24
                        implicitHeight: 24
                        buttonRadius: Appearance.rounding.full
                        onClicked: root.close()
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 15
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // Target window selector (Snap Assist)
                Flow {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: root.workspaceWindows.length > 0
                    Repeater {
                        model: root.workspaceWindows
                        delegate: RippleButton {
                            id: winChip
                            required property var modelData
                            implicitWidth: Math.min(165, chipLabel.implicitWidth + 16)
                            implicitHeight: 24
                            buttonRadius: Appearance.rounding.small
                            toggled: root.targetAddress === modelData.address
                            onClicked: root.targetAddress = modelData.address
                            contentItem: StyledText {
                                id: chipLabel
                                text: winChip.modelData.title || winChip.modelData.class
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: winChip.toggled ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                            }
                        }
                    }
                }

                // 2x2 Grid of 4 Windows 11-style Snap Layouts
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 10

                    // 1. 50 / 50
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainer
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "left" }
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "right" }
                        }
                    }

                    // 2. 65 / 35
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainer
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4
                            SnapZone { Layout.fillWidth: true; Layout.preferredWidth: 65; Layout.fillHeight: true; zoneName: "left-65" }
                            SnapZone { Layout.fillWidth: true; Layout.preferredWidth: 35; Layout.fillHeight: true; zoneName: "right-35" }
                        }
                    }

                    // 3. 50 / 25+25
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainer
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 4
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "left" }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4
                                SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "top-right" }
                                SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "bottom-right" }
                            }
                        }
                    }

                    // 4. 2x2 Quarters
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: Appearance.rounding.small
                        color: Appearance.m3colors.m3surfaceContainer
                        GridLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            columns: 2
                            columnSpacing: 4
                            rowSpacing: 4
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "top-left" }
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "top-right" }
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "bottom-left" }
                            SnapZone { Layout.fillWidth: true; Layout.fillHeight: true; zoneName: "bottom-right" }
                        }
                    }
                }

                // Bottom quick actions
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        buttonRadius: Appearance.rounding.small
                        onClicked: root.snapTarget("center")
                        contentItem: RowLayout {
                            spacing: 6
                            MaterialSymbol { text: "filter_center_focus"; iconSize: 15; color: Appearance.colors.colOnLayer0 }
                            StyledText { text: "Center"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer0 }
                        }
                    }
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        buttonRadius: Appearance.rounding.small
                        onClicked: root.snapTarget("maximize")
                        contentItem: RowLayout {
                            spacing: 6
                            MaterialSymbol { text: "open_in_full"; iconSize: 15; color: Appearance.colors.colOnLayer0 }
                            StyledText { text: "Maximize"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer0 }
                        }
                    }
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        buttonRadius: Appearance.rounding.small
                        onClicked: root.snapTarget("minimize")
                        contentItem: RowLayout {
                            spacing: 6
                            MaterialSymbol { text: "minimize"; iconSize: 15; color: Appearance.colors.colOnLayer0 }
                            StyledText { text: "Minimize"; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer0 }
                        }
                    }
                }
            }
        }
    }
}
