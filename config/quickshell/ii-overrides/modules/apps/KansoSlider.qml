import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property real from: 0
    property real to: 100
    property real value: 50
    property real stepSize: 1
    property string suffix: ""
    property bool showValue: true
    property bool enabled: true
    signal moved(real newValue)

    implicitWidth: 210
    implicitHeight: 34
    opacity: enabled ? 1.0 : 0.45

    readonly property real ratio: Math.max(0, Math.min(1, (value - from) / Math.max(0.0001, to - from)))

    function setFromX(mx) {
        const trackW = Math.max(1, track.width);
        const r = Math.max(0, Math.min(1, mx / trackW));
        let v = from + r * (to - from);
        if (stepSize > 0) {
            v = Math.round((v - from) / stepSize) * stepSize + from;
        }
        v = Math.max(from, Math.min(to, v));
        if (Math.abs(v - value) > 0.0001) {
            value = v;
            moved(v);
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 10

        Item {
            id: trackWrap
            Layout.fillWidth: true
            Layout.fillHeight: true

            Rectangle {
                id: track
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 8
                radius: 4
                color: Theme.surfaceContainerHighest

                Rectangle {
                    width: Math.max(8, parent.width * root.ratio)
                    height: parent.height
                    radius: 4
                    color: Theme.primary
                }
            }

            Rectangle {
                id: handle
                width: sliderMouse.pressed || sliderMouse.containsMouse ? 22 : 18
                height: width
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(track.width - width, track.width * root.ratio - width / 2))
                color: Theme.primary
                border.width: 2
                border.color: Theme.surfaceContainerHigh
                Behavior on width { NumberAnimation { duration: 110 } }
            }

            MouseArea {
                id: sliderMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: root.enabled
                cursorShape: Qt.PointingHandCursor
                onPressed: (m) => root.setFromX(m.x)
                onPositionChanged: (m) => { if (pressed) root.setFromX(m.x); }
            }
        }

        Text {
            visible: root.showValue
            Layout.preferredWidth: 52
            horizontalAlignment: Text.AlignRight
            text: (stepSize >= 1 ? Math.round(root.value) : root.value.toFixed(1)) + root.suffix
            font.family: Theme.fontFamily
            font.pixelSize: Theme.bodyMedium
            font.weight: Font.DemiBold
            color: Theme.primary
        }
    }
}
