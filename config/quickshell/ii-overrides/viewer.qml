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
    appTitle: currentPath ? `Kanso Image Viewer — ${fileName(currentPath)}` : "Kanso Image Viewer"
    showNavRail: false

    property string currentPath: Quickshell.env("KANSO_VIEWER_FILE") || ""
    property var siblingImages: []
    property int currentIndex: -1
    property real zoomLevel: 1.0
    property int rotationDeg: 0
    property bool fitToWindow: true
    property bool showOpenBar: currentPath === ""

    function fileName(p) {
        if (!p) return "";
        const parts = p.split("/");
        return parts[parts.length - 1] || p;
    }

    function loadSiblings(path) {
        if (!path) return;
        const idx = path.lastIndexOf("/");
        const dir = idx > 0 ? path.substring(0, idx) : "/";
        sibProc.running = false;
        sibProc.targetDir = dir;
        sibProc.running = true;
    }

    function openImage(path) {
        if (!path) return;
        currentPath = path;
        zoomLevel = 1.0;
        rotationDeg = 0;
        fitToWindow = true;
        showOpenBar = false;
        loadSiblings(path);
    }

    function stepImage(delta) {
        if (siblingImages.length <= 1 || currentIndex < 0) return;
        const next = (currentIndex + delta + siblingImages.length) % siblingImages.length;
        currentIndex = next;
        currentPath = siblingImages[next];
        zoomLevel = 1.0;
        rotationDeg = 0;
        fitToWindow = true;
    }

    Component.onCompleted: {
        if (currentPath) loadSiblings(currentPath);
    }

    Process {
        id: sibProc
        property string targetDir: ""
        command: ["python3", "-c",
            "import os, json, sys\n" +
            "exts = {'.png','.jpg','.jpeg','.webp','.gif','.bmp','.svg'}\n" +
            "d = sys.argv[1]\n" +
            "out = []\n" +
            "try:\n" +
            "    for e in sorted(os.scandir(d), key=lambda x: x.name.lower()):\n" +
            "        if e.is_file() and os.path.splitext(e.name)[1].lower() in exts:\n" +
            "            out.append(e.path)\n" +
            "except Exception: pass\n" +
            "print(json.dumps(out))\n",
            targetDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const arr = JSON.parse(text.trim() || "[]");
                    root.siblingImages = arr;
                    root.currentIndex = arr.indexOf(root.currentPath);
                } catch (e) {}
            }
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Left) { root.stepImage(-1); event.accepted = true; }
                else if (event.key === Qt.Key_Right) { root.stepImage(1); event.accepted = true; }
                else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) { root.fitToWindow = false; root.zoomLevel = Math.min(5.0, root.zoomLevel + 0.25); event.accepted = true; }
                else if (event.key === Qt.Key_Minus) { root.fitToWindow = false; root.zoomLevel = Math.max(0.2, root.zoomLevel - 0.25); event.accepted = true; }
                else if (event.key === Qt.Key_0) { root.fitToWindow = true; root.zoomLevel = 1.0; event.accepted = true; }
                else if (event.key === Qt.Key_R) { root.rotationDeg = (root.rotationDeg + 90) % 360; event.accepted = true; }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // Toolbar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.stepImage(-1)
                        enabled: root.siblingImages.length > 1
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_left"; iconSize: 20 }
                    }
                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.stepImage(1)
                        enabled: root.siblingImages.length > 1
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "chevron_right"; iconSize: 20 }
                    }

                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: { root.fitToWindow = false; root.zoomLevel = Math.max(0.2, root.zoomLevel - 0.25); }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "zoom_out"; iconSize: 18 }
                    }
                    StyledText {
                        text: root.fitToWindow ? "Fit" : Math.round(root.zoomLevel * 100) + "%"
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colPrimary
                    }
                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: { root.fitToWindow = false; root.zoomLevel = Math.min(5.0, root.zoomLevel + 0.25); }
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "zoom_in"; iconSize: 18 }
                    }
                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: root.fitToWindow ? Qt.alpha(Appearance.colors.colPrimary, 0.25) : Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: { root.fitToWindow = true; root.zoomLevel = 1.0; }
                        contentItem: StyledText { text: "Fit"; font.weight: Font.DemiBold }
                    }
                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.rotationDeg = (root.rotationDeg + 90) % 360
                        contentItem: MaterialSymbol { anchors.centerIn: parent; text: "rotate_right"; iconSize: 18 }
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        visible: img.status === Image.Ready
                        text: `${img.sourceSize.width} × ${img.sourceSize.height}`
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }

                    RippleButton {
                        implicitHeight: 36; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: root.showOpenBar = !root.showOpenBar
                        contentItem: StyledText { text: "Open Path"; font.weight: Font.DemiBold }
                    }
                }

                // Open path bar
                Rectangle {
                    visible: root.showOpenBar
                    Layout.fillWidth: true; implicitHeight: 40
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        MaterialSymbol { text: "image"; iconSize: 18; color: Appearance.colors.colPrimary }
                        TextInput {
                            id: openInput
                            Layout.fillWidth: true
                            color: Appearance.colors.colOnLayer0
                            font.family: Appearance.font.family.main
                            text: root.currentPath
                            onAccepted: root.openImage(text.trim())
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Enter image path (e.g. ~/Pictures/photo.jpg)..."; color: Appearance.colors.colSubtext; visible: !parent.text
                            }
                        }
                        RippleButton {
                            implicitHeight: 28; buttonRadius: Appearance.rounding.small
                            colBackground: Appearance.colors.colPrimary
                            onClicked: root.openImage(openInput.text.trim())
                            contentItem: StyledText { text: "Open"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                        }
                    }
                }

                // Image viewport
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    clip: true

                    StyledText {
                        anchors.centerIn: parent
                        visible: root.currentPath === ""
                        text: "No image loaded — open an image from Kanso Files or enter a path above"
                        color: Appearance.colors.colSubtext
                    }

                    Flickable {
                        id: imgView
                        anchors.fill: parent
                        contentWidth: Math.max(width, img.width)
                        contentHeight: Math.max(height, img.height)
                        clip: true

                        Image {
                            id: img
                            anchors.centerIn: parent
                            source: root.currentPath ? ("file://" + root.currentPath) : ""
                            asynchronous: true
                            smooth: true
                            fillMode: Image.PreserveAspectFit
                            width: root.fitToWindow ? imgView.width - 24 : implicitWidth * root.zoomLevel
                            height: root.fitToWindow ? imgView.height - 24 : implicitHeight * root.zoomLevel
                            rotation: root.rotationDeg
                            Behavior on rotation {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onWheel: (w) => {
                                root.fitToWindow = false;
                                if (w.angleDelta.y > 0) root.zoomLevel = Math.min(5.0, root.zoomLevel + 0.15);
                                else root.zoomLevel = Math.max(0.2, root.zoomLevel - 0.15);
                            }
                        }
                    }
                }
            }
        }
    }
}
