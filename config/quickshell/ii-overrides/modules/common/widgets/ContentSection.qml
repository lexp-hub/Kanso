import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    property string title
    property string icon: ""
    property bool card: true
    default property alias contentData: sectionContent.data

    Layout.fillWidth: true
    spacing: 8

    RowLayout {
        Layout.bottomMargin: 2
        Layout.leftMargin: 2
        spacing: 8

        MaterialSymbol {
            visible: root.icon.length > 0
            text: root.icon
            iconSize: 18
            color: Appearance.colors.colPrimary
        }

        StyledText {
            text: root.title
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.DemiBold
            color: Appearance.m3colors.m3onSurface
        }
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: sectionContent.implicitHeight + (root.card ? 24 : 0)
        radius: root.card ? 20 : 0
        color: root.card ? Appearance.m3colors.m3surfaceContainerHigh : "transparent"
        border.width: 0

        ColumnLayout {
            id: sectionContent
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                leftMargin: root.card ? 16 : 0
                rightMargin: root.card ? 16 : 0
                topMargin: root.card ? 12 : 0
            }
            spacing: 10
        }
    }
}
