import QtQuick

Item {
    id: root
    property bool pressed: false
    property real targetRadius: width / 2
    property color rippleColor: Theme.onSurface

    clip: true

    Rectangle {
        anchors.centerIn: parent
        width: root.pressed ? Math.max(root.width, root.height) * 1.45 : 0
        height: width
        radius: Math.min(root.targetRadius, width / 2)
        color: root.rippleColor
        opacity: root.pressed ? 0.14 : 0.0

        Behavior on width {
            NumberAnimation {
                duration: KansoMotion.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: KansoMotion.emphasizedDecelerateCurve
            }
        }
        Behavior on opacity {
            NumberAnimation { duration: 150 }
        }
    }
}
