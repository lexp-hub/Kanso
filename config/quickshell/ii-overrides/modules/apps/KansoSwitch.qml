import QtQuick
import qs.modules.common.widgets

Item {
    id: root
    property bool checked: false
    property bool enabled: true
    signal toggled(bool checked)

    implicitWidth: 52
    implicitHeight: 32
    opacity: enabled ? 1.0 : 0.45

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: root.checked ? Theme.primary : Theme.surfaceContainerHighest
        border.width: root.checked ? 0 : 2
        border.color: Theme.outline
        Behavior on color { ColorAnimation { duration: 160 } }

        Rectangle {
            id: thumb
            width: root.checked ? 24 : (mouse.containsMouse ? 18 : 16)
            height: width
            radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: root.checked ? (parent.width - width - 4) : (mouse.containsMouse ? 7 : 8)
            color: root.checked ? Theme.onPrimary : Theme.outline

            Behavior on x {
                NumberAnimation {
                    duration: KansoMotion.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
                }
            }
            Behavior on width {
                NumberAnimation { duration: 120 }
            }
            Behavior on color { ColorAnimation { duration: 140 } }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: root.checked
                text: "check"
                iconSize: 15
                color: Theme.primary
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled(!root.checked)
    }
}
