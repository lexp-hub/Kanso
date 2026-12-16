import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import qs.modules.common.widgets

Item {
    id: root
    property bool collapsed: false
    property var items: [] // [{ name, icon, subtitle, removable, ejectable, divider, dropTarget, path }]
    property int currentIndex: 0
    property bool enableDrop: false
    property alias footerContent: footerSlot.data

    signal itemSelected(int index)
    signal itemRemoved(int index)
    signal itemDropped(int index, var urls, int modifiers)
    signal toggleCollapsed()

    Layout.preferredWidth: collapsed ? 0 : 240
    implicitWidth: collapsed ? 0 : 240
    clip: true

    Behavior on Layout.preferredWidth {
        NumberAnimation {
            duration: KansoMotion.durationSidebar
            easing.type: Easing.BezierSpline
            easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
        }
    }
    Behavior on implicitWidth {
        NumberAnimation {
            duration: KansoMotion.durationSidebar
            easing.type: Easing.BezierSpline
            easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
        }
    }

    function rowHeightFor(it) {
        if (!it) return 40;
        if (it.divider) return 12;
        if (it.subtitle) return 50;
        return 40;
    }

    function computeYForIndex(idx) {
        if (idx < 0 || idx >= items.length) return -1;
        let yPos = 0;
        for (let i = 0; i < idx; i++) {
            yPos += rowHeightFor(items[i]) + 2;
        }
        return yPos;
    }

    readonly property real activeY: computeYForIndex(currentIndex)
    readonly property real activeH: (currentIndex >= 0 && currentIndex < items.length && !items[currentIndex].divider)
        ? rowHeightFor(items[currentIndex]) : 40

    Rectangle {
        anchors.fill: parent
        color: Theme.surface

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            // Header with ONLY the sidebar toggle button (zero app title)
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 40
                KansoIconButton {
                    materialIcon: "dock_to_right"
                    tooltip: "Toggle Sidebar"
                    onClicked: root.toggleCollapsed()
                }
                Item { Layout.fillWidth: true }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Single floating sliding pill behind items + directional vertical motion blur during travel
                Item {
                    id: pillLayer
                    anchors.fill: listView
                    clip: true

                    property real targetY: root.activeY >= 0 ? (root.activeY - listView.contentY) : -100
                    property real blurAmount: 0.0
                    property real stretchY: 1.0

                    onTargetYChanged: {
                        if (root.currentIndex >= 0 && pillRect.visible) {
                            pillMotionAnim.restart();
                        }
                    }

                    Rectangle {
                        id: pillRect
                        visible: root.currentIndex >= 0 && root.currentIndex < root.items.length && !root.items[root.currentIndex].divider
                        x: 0
                        y: pillLayer.targetY
                        width: pillLayer.width
                        height: root.activeH
                        radius: height / 2
                        color: Theme.secondaryContainer
                        transformOrigin: Item.Center
                        scale: 1.0

                        // Subtle directional vertical stretch + blur during movement
                        layer.enabled: pillLayer.blurAmount > 0.01
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: pillLayer.blurAmount
                            blurMax: 24
                        }

                        Behavior on y {
                            NumberAnimation {
                                duration: KansoMotion.durationSidebar
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
                            }
                        }
                        Behavior on height {
                            NumberAnimation {
                                duration: KansoMotion.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
                            }
                        }
                    }

                    ParallelAnimation {
                        id: pillMotionAnim
                        SequentialAnimation {
                            NumberAnimation {
                                target: pillLayer
                                property: "blurAmount"
                                from: 0.0
                                to: 0.45
                                duration: 85
                                easing.type: Easing.OutQuad
                            }
                            NumberAnimation {
                                target: pillLayer
                                property: "blurAmount"
                                from: 0.45
                                to: 0.0
                                duration: 195
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
                            }
                        }
                    }
                }

                ListView {
                    id: listView
                    anchors.fill: parent
                    clip: true
                    spacing: 2
                    model: root.items

                    delegate: Item {
                        id: rowItem
                        required property var modelData
                        required property int index
                        readonly property bool isDivider: Boolean(modelData.divider)
                        readonly property bool active: !isDivider && index === root.currentIndex
                        readonly property bool hovered: rowMouse.containsMouse || actionMouse.containsMouse

                        width: ListView.view.width
                        height: root.rowHeightFor(modelData)

                        // Divider
                        Rectangle {
                            visible: rowItem.isDivider
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            height: 1
                            color: Qt.alpha(Theme.outlineVariant, 0.35)
                        }

                        // Hover highlight (never painted over active sliding pill)
                        Rectangle {
                            visible: !rowItem.isDivider
                            anchors.fill: parent
                            radius: height / 2
                            color: (!rowItem.active && rowItem.hovered) ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                            border.width: dropArea.containsDrag ? 2 : 0
                            border.color: Theme.primary
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        DropArea {
                            id: dropArea
                            anchors.fill: parent
                            enabled: !rowItem.isDivider && root.enableDrop && Boolean(modelData.dropTarget)
                            keys: ["text/uri-list"]
                            onDropped: (drop) => {
                                if (drop.hasUrls) {
                                    root.itemDropped(rowItem.index, drop.urls.map(u => u.toString()), drop.modifiers);
                                    drop.acceptProposedAction();
                                }
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            visible: !rowItem.isDivider
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.itemSelected(index)
                        }

                        RowLayout {
                            visible: !rowItem.isDivider
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 10
                            spacing: 12

                            MaterialSymbol {
                                text: modelData.icon || "folder"
                                iconSize: 20
                                rotation: modelData.iconRotation || 0
                                fill: rowItem.active ? 1 : 0
                                color: rowItem.active ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.name || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.bodyLarge - 1
                                    font.weight: rowItem.active ? Font.DemiBold : Font.Medium
                                    color: rowItem.active ? Theme.onSecondaryContainer : Theme.onSurface
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: Boolean(modelData.subtitle)
                                    Layout.fillWidth: true
                                    text: modelData.subtitle || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: rowItem.active ? Qt.alpha(Theme.onSecondaryContainer, 0.8) : Theme.onSurfaceVariant
                                    elide: Text.ElideRight
                                }
                            }

                            // Remove / Eject icon visible ONLY on hover
                            Rectangle {
                                visible: Boolean(modelData.removable || modelData.ejectable)
                                implicitWidth: 26
                                implicitHeight: 26
                                radius: 13
                                opacity: rowItem.hovered ? 1.0 : 0.0
                                color: actionMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.14) : "transparent"
                                Behavior on opacity { NumberAnimation { duration: 120 } }

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: modelData.ejectable ? "eject" : "close"
                                    iconSize: 16
                                    color: rowItem.active ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                }

                                MouseArea {
                                    id: actionMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.itemRemoved(index)
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                id: footerSlot
                Layout.fillWidth: true
                Layout.fillHeight: false
                visible: children.length > 0
                spacing: 6
            }
        }
    }
}
