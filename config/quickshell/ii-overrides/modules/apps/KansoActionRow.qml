import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

Rectangle {
    id: root
    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool clickable: false
    property bool showChevron: false
    default property alias rightContent: rightSlot.data
    signal clicked()

    Layout.fillWidth: true
    implicitHeight: subtitle !== "" ? 64 : 56
    radius: 16
    color: (clickable || showChevron) && rowMouse.containsMouse
        ? Theme.surfaceContainerHighest
        : Theme.surfaceContainerHigh
    Behavior on color { ColorAnimation { duration: 140 } }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: (root.clickable || root.showChevron) ? Qt.LeftButton : Qt.NoButton
        cursorShape: (root.clickable || root.showChevron) ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (root.clickable || root.showChevron) root.clicked();
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        spacing: 14

        MaterialSymbol {
            visible: root.iconName !== ""
            text: root.iconName
            iconSize: 22
            color: Theme.primary
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: root.title
                font.family: Theme.fontFamily
                font.pixelSize: Theme.bodyLarge - 1
                font.weight: Font.DemiBold
                color: Theme.onSurface
                elide: Text.ElideRight
            }

            Text {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                text: root.subtitle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.bodySmall
                color: Theme.onSurfaceVariant
                elide: Text.ElideRight
            }
        }

        RowLayout {
            id: rightSlot
            spacing: 8
        }

        MaterialSymbol {
            visible: root.showChevron
            text: "chevron_right"
            iconSize: 20
            color: Theme.onSurfaceVariant
        }
    }
}
