import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property string title: ""
    property string description: ""
    default property alias content: innerCol.data

    Layout.fillWidth: true
    spacing: 8

    ColumnLayout {
        visible: root.title !== "" || root.description !== ""
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        spacing: 2

        Text {
            visible: root.title !== ""
            text: root.title
            font.family: Theme.fontFamily
            font.pixelSize: Theme.titleMedium
            font.weight: Font.Bold
            color: Theme.onSurface
        }

        Text {
            visible: root.description !== ""
            Layout.fillWidth: true
            text: root.description
            font.family: Theme.fontFamily
            font.pixelSize: Theme.bodyMedium
            color: Theme.onSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: innerCol.implicitHeight + 16
        radius: Theme.radiusCard
        color: Theme.surfaceContainerHigh

        ColumnLayout {
            id: innerCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4
        }
    }
}
