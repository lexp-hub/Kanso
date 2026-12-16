//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Camera"
    showNavRail: false

    property int selectedIdx: 0
    property string lastPhoto: ""
    property string statusText: "Ready"
    property real flashOpacity: 0.0
    property bool mirrorPreview: true

    MediaDevices {
        id: mediaDevices
    }

    Camera {
        id: cam
        active: mediaDevices.videoInputs.length > 0
        cameraDevice: (root.selectedIdx >= 0 && root.selectedIdx < mediaDevices.videoInputs.length)
            ? mediaDevices.videoInputs[root.selectedIdx]
            : mediaDevices.defaultVideoInput
        onErrorOccurred: (error, errorString) => {
            root.statusText = "Camera error: " + errorString;
        }
    }

    ImageCapture {
        id: imgCapture
        onImageSaved: (requestId, path) => {
            root.lastPhoto = path;
            root.statusText = "Saved " + path.split("/").pop();
        }
        onErrorOccurred: (requestId, error, message) => {
            root.statusText = "Capture error: " + message;
        }
    }

    function takePhoto() {
        if (mediaDevices.videoInputs.length === 0) return;
        const now = new Date();
        const pad = n => String(n).padStart(2, "0");
        const stamp = `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
        const home = Quickshell.env("HOME") || "/home/lex";
        const dir = home + "/Pictures";
        Quickshell.execDetached(["mkdir", "-p", dir]);
        flashAnim.restart();
        root.statusText = "Capturing...";
        imgCapture.captureToFile(`${dir}/kanso-cam-${stamp}.jpg`);
    }

    SequentialAnimation {
        id: flashAnim
        NumberAnimation { target: root; property: "flashOpacity"; from: 0.0; to: 0.85; duration: 40 }
        NumberAnimation { target: root; property: "flashOpacity"; from: 0.85; to: 0.0; duration: 150; easing.type: Easing.OutQuad }
    }

    customBody: Component {
        Item {
            anchors.fill: parent

            // Full-bleed Rounded Live Viewfinder (GNOME Snapshot style)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 12
                radius: 20
                color: Theme.surfaceContainer
                clip: true

                CaptureSession {
                    id: captureSession
                    camera: cam
                    imageCapture: imgCapture
                    videoOutput: viewfinder
                }

                VideoOutput {
                    id: viewfinder
                    anchors.fill: parent
                    fillMode: VideoOutput.PreserveAspectCrop
                    visible: mediaDevices.videoInputs.length > 0
                    transform: Scale {
                        origin.x: viewfinder.width / 2
                        xScale: root.mirrorPreview ? -1 : 1
                    }
                }

                KansoStatusPage {
                    visible: mediaDevices.videoInputs.length === 0
                    anchors.fill: parent
                    iconName: "no_photography"
                    title: "No camera found"
                    description: "Connect a webcam or video capture device to take photos."
                }

                // White Shutter Flash Overlay
                Rectangle {
                    anchors.fill: parent
                    color: "#ffffff"
                    opacity: root.flashOpacity
                }

                // Top Centered Pill Camera Selector
                KansoDropdown {
                    visible: mediaDevices.videoInputs.length > 0
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 14
                    implicitWidth: Math.min(360, Math.max(220, root.width * 0.38))
                    model: {
                        let out = [];
                        for (let i = 0; i < mediaDevices.videoInputs.length; i++) {
                            const d = mediaDevices.videoInputs[i];
                            out.push({ displayName: d.description || ("Camera " + (i + 1)), value: i });
                        }
                        return out;
                    }
                    currentIndex: root.selectedIdx
                    onSelected: (idx) => root.selectedIdx = idx
                }

                // Top-Right Mirror Toggle Button
                KansoIconButton {
                    visible: mediaDevices.videoInputs.length > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 14
                    anchors.rightMargin: 14
                    tonal: true
                    active: root.mirrorPreview
                    materialIcon: "flip"
                    tooltip: "Mirror Preview"
                    onClicked: root.mirrorPreview = !root.mirrorPreview
                }

                // Bottom-Left Last Capture Thumbnail
                Rectangle {
                    visible: root.lastPhoto !== ""
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.margins: 18
                    width: 56; height: 56; radius: 14
                    color: Theme.surfaceContainerHigh
                    clip: true
                    border.width: 2; border.color: Theme.primary
                    Image {
                        anchors.fill: parent
                        source: root.lastPhoto ? ("file://" + root.lastPhoto) : ""
                        fillMode: Image.PreserveAspectCrop
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["/home/lex/.local/bin/kanso-viewer", root.lastPhoto])
                    }
                }

                // Centered Bottom Double-Circle Shutter Button (GNOME Snapshot style)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 18
                    width: 70; height: 70

                    Rectangle {
                        anchors.fill: parent; radius: 35
                        color: "transparent"
                        border.width: 4; border.color: "#eceff4"
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 54; height: 54; radius: 27
                        color: "#eceff4"
                        scale: shutterMouse.pressed ? 0.80 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        id: shutterMouse
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        enabled: mediaDevices.videoInputs.length > 0
                        onClicked: root.takePhoto()
                    }
                }

                // Subtle Status Chip (Bottom-Right)
                Rectangle {
                    visible: root.statusText !== "" && root.statusText !== "Ready"
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 18
                    implicitWidth: stLbl.implicitWidth + 20
                    implicitHeight: 30
                    radius: 15
                    color: Qt.alpha(Theme.surface, 0.78)
                    Text {
                        id: stLbl
                        anchors.centerIn: parent
                        text: root.statusText
                        font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.onSurface
                    }
                }
            }
        }
    }
}
