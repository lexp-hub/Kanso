//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Camera"
    showNavRail: false

    property string devicesInfo: "Checking camera devices..."
    property string lastPhoto: ""
    property string statusText: "Ready"

    Component.onCompleted: devProc.running = true

    Process {
        id: devProc
        command: ["bash", "-c", "ls -1 /dev/video* 2>/dev/null || echo 'No /dev/video* found'"]
        stdout: StdioCollector {
            onStreamFinished: root.devicesInfo = text.trim()
        }
    }

    Process {
        id: snapProc
        property string outPath: ""
        command: ["bash", "-c", "out=\"$HOME/Pictures/kanso-cam-$(date +%Y%m%d-%H%M%S).jpg\"; mkdir -p \"$HOME/Pictures\" && ffmpeg -y -f v4l2 -i /dev/video0 -frames:v 1 \"$out\" 2>/dev/null && echo \"$out\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p) {
                    root.lastPhoto = p;
                    root.statusText = "Saved: " + p;
                } else {
                    root.statusText = "Failed to capture from /dev/video0";
                }
            }
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    MaterialSymbol { text: "photo_camera"; iconSize: 22; color: Appearance.colors.colPrimary }
                    StyledText { text: "Devices: " + root.devicesInfo.replace(/\n/g, ", "); Layout.fillWidth: true; elide: Text.ElideRight }
                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colPrimary
                        onClicked: {
                            root.statusText = "Capturing...";
                            snapProc.running = true;
                        }
                        contentItem: StyledText { text: "Take Photo"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    StyledText {
                        anchors.centerIn: parent
                        visible: root.lastPhoto === ""
                        text: root.statusText
                        color: Appearance.colors.colSubtext
                    }
                    Image {
                        anchors.fill: parent; anchors.margins: 12
                        source: root.lastPhoto ? ("file://" + root.lastPhoto) : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                }
            }
        }
    }
}
