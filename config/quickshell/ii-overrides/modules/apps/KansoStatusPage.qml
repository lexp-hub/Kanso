import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

Item {
    id: root
    property string iconName: "info"
    property string title: ""
    property string description: ""
    property string actionText: ""
    property string actionIcon: ""
    signal actionTriggered()

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 400)
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: root.iconName
            iconSize: 64
            color: Theme.outline
        }

        Text {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.title
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.weight: Font.Bold
            color: Theme.onSurface
            wrapMode: Text.WordWrap
        }

        Text {
            visible: root.description !== ""
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.description
            font.family: Theme.fontFamily
            font.pixelSize: Theme.bodyMedium
            color: Theme.onSurfaceVariant
            wrapMode: Text.WordWrap
        }

        KansoPillButton {
            visible: root.actionText !== ""
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            text: root.actionText
            materialIcon: root.actionIcon
            variant: KansoPillButton.Variant.Filled
            onClicked: root.actionTriggered()
        }
    }
}
