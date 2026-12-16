pragma Singleton
import QtQuick

QtObject {
    id: root
    readonly property var emphasizedDecelerateCurve: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0]
    readonly property int durationSidebar: 280
    readonly property int durationNormal: 280
    readonly property int durationFast: 160
    readonly property int durationCrossFade: 80
}
