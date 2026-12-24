import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import qs.modules.common.widgets

Item {
    id: root
    property var model: [] // array of strings or { displayName, label, name, value }
    property int currentIndex: 0
    property string placeholder: "Select..."
    property bool enabled: true
    property bool preferUpward: false
    property bool controlled: false
    signal selected(int index, var value)

    function openMenu() {
        pillBg.updatePopupPosition();
        popup.open();
    }

    implicitWidth: Math.max(150, btnRow.implicitWidth + 30)
    implicitHeight: 38
    opacity: enabled ? 1.0 : 0.45

    function itemLabel(item) {
        if (item === undefined || item === null) return placeholder;
        if (typeof item === "string") return item;
        return item.displayName || item.label || item.name || String(item.value || "");
    }

    function itemValue(item) {
        if (item === undefined || item === null) return null;
        if (typeof item === "object" && item.value !== undefined) return item.value;
        return item;
    }

    Rectangle {
        id: pillBg
        anchors.fill: parent
        radius: 19
        color: popup.visible || btnMouse.containsMouse
            ? Theme.surfaceContainerHighest
            : Theme.surface
        border.width: 0
        Behavior on color { ColorAnimation { duration: 140 } }

        RowLayout {
            id: btnRow
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 12
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: (root.currentIndex >= 0 && root.currentIndex < root.model.length)
                    ? root.itemLabel(root.model[root.currentIndex])
                    : root.placeholder
                font.family: Theme.fontFamily
                font.pixelSize: Theme.labelLarge
                font.weight: Font.Medium
                color: Theme.onSurface
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }

            MaterialSymbol {
                text: popup.visible ? "expand_less" : "expand_more"
                iconSize: 18
                color: Theme.onSurfaceVariant
            }
        }

        function updatePopupPosition() {
            const origin = root.mapToItem(null, 0, 0);
            const ov = root.Overlay.overlay;
            const winH = ov ? ov.height : (root.Window.window ? root.Window.window.height : 640);
            const winW = ov ? ov.width : (root.Window.window ? root.Window.window.width : 980);
            const popW = Math.max(root.width, 200);
            const itemCount = root.model ? root.model.length : 0;
            const desiredH = Math.min(280, Math.max(48, itemCount * 38 + 12));
            const spaceBelow = winH - (origin.y + root.height + 12);
            const spaceAbove = origin.y - 12;

            popup.width = popW;
            if (root.preferUpward || (spaceBelow < desiredH && spaceAbove > spaceBelow)) {
                popup.height = Math.min(desiredH, Math.max(80, spaceAbove - 6));
                popup.y = -(popup.height + 6);
            } else {
                popup.height = Math.min(desiredH, Math.max(80, spaceBelow - 6));
                popup.y = root.height + 6;
            }

            const overflowRight = (origin.x + popW + 8) - winW;
            popup.x = overflowRight > 0 ? Math.max(-origin.x + 8, -overflowRight) : 0;
        }

        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: root.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (popup.visible) popup.close();
                else {
                    pillBg.updatePopupPosition();
                    popup.open();
                }
            }
        }
    }

    Popup {
        id: popup
        z: 9999
        y: root.height + 6
        width: Math.max(root.width, 200)
        height: Math.min(280, listView.contentHeight + 12)
        padding: 6
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onAboutToShow: pillBg.updatePopupPosition()

        background: Rectangle {
            radius: 16
            color: Theme.surfaceContainerHigh
            border.width: 1
            border.color: Qt.alpha(Theme.outlineVariant, 0.45)
        }

        contentItem: ListView {
            id: listView
            clip: true
            spacing: 2
            model: root.model

            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property bool isSelected: index === root.currentIndex
                width: ListView.view.width
                height: 36
                radius: 10
                color: isSelected
                    ? Theme.secondaryContainer
                    : (optMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: root.itemLabel(modelData)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.bodyMedium
                        font.weight: isSelected ? Font.DemiBold : Font.Normal
                        color: isSelected ? Theme.onSecondaryContainer : Theme.onSurface
                        elide: Text.ElideRight
                    }

                    MaterialSymbol {
                        visible: isSelected
                        text: "check"
                        iconSize: 16
                        color: Theme.onSecondaryContainer
                    }
                }

                MouseArea {
                    id: optMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!root.controlled) root.currentIndex = index;
                        root.selected(index, root.itemValue(modelData));
                        popup.close();
                    }
                }
            }
        }
    }
}
