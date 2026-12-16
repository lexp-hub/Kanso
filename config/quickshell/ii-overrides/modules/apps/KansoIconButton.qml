import QtQuick
import QtQuick.Templates as T
import qs.modules.common.widgets

T.Button {
    id: control
    property string materialIcon: ""
    property string iconSource: ""
    property bool active: false
    property bool tonal: false
    property string tooltip: ""
    property color iconColor: active ? Theme.onSecondaryContainer : Theme.onSurfaceVariant

    implicitWidth: 38
    implicitHeight: 38
    padding: 0
    opacity: enabled ? 1.0 : 0.45

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    contentItem: Item {
        implicitWidth: 18
        implicitHeight: 18
        Image {
            anchors.centerIn: parent
            source: control.iconSource
            visible: control.iconSource !== ""
            width: 18
            height: 18
        }
        MaterialSymbol {
            anchors.centerIn: parent
            visible: control.iconSource === "" && control.materialIcon !== ""
            text: control.materialIcon
            iconSize: 18
            color: control.iconColor
        }
    }

    background: Rectangle {
        radius: width / 2
        color: control.active
            ? Theme.secondaryContainer
            : (control.tonal
                ? (control.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                : (control.hovered ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"))
        Behavior on color { ColorAnimation { duration: 140 } }

        KansoRipple {
            anchors.fill: parent
            pressed: control.pressed
            targetRadius: width / 2
            rippleColor: control.active ? Theme.onSecondaryContainer : Theme.onSurface
        }
    }

    StyledToolTip {
        visible: control.tooltip !== "" && control.hovered
        text: control.tooltip
    }
}
