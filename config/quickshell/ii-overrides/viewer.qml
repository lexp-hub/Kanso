//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: currentPath ? `${fileName(currentPath)} — Kanso Image Viewer` : "Kanso Image Viewer"
    showNavRail: false

    property string currentPath: Quickshell.env("KANSO_VIEWER_FILE") || ""
    property string displayUrl: ""
    property var siblingImages: []
    property int currentIdx: -1
    property real zoom: 1.0
    property bool fitMode: true
    property int rotationDeg: 0
    property bool flipH: false
    property bool showExif: false
    property string exifText: ""

    function fileName(p) { return p ? p.split("/").pop() : ""; }
    function dirOf(p) { const i = p ? p.lastIndexOf("/") : -1; return i > 0 ? p.substring(0, i) : root.homeDir; }
    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"

    function toFileUrl(p) {
        if (!p) return "";
        if (p.startsWith("file://")) return p;
        return "file://" + p.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function openImage(p) {
        if (!p) return;
        let clean = p;
        if (clean.startsWith("file://")) {
            try { clean = decodeURIComponent(clean.slice(7)); } catch (e) { clean = clean.slice(7); }
        }
        currentPath = clean;
        Quickshell.execDetached(["/home/lex/.local/bin/kanso-files-helper", "add-recent", clean]);
        fitMode = true;
        zoom = 1.0;
        rotationDeg = 0;
        flipH = false;

        if (clean.toLowerCase().endsWith(".webp")) {
            displayUrl = "";
            webpProc.targetPath = clean;
            webpProc.running = false;
            webpProc.running = true;
        } else {
            displayUrl = toFileUrl(clean);
        }

        scanSiblingsProc.targetDir = dirOf(clean);
        scanSiblingsProc.running = false;
        scanSiblingsProc.running = true;
        exifProc.targetPath = clean;
        exifProc.running = false;
        exifProc.running = true;
    }

    function pickImage() {
        pickerProc.outPath = "/tmp/kanso-viewer-pick-" + Date.now() + ".json";
        pickerProc.running = false;
        pickerProc.running = true;
    }

    function prevImage() {
        if (siblingImages.length <= 1 || currentIdx < 0) return;
        openImage(siblingImages[(currentIdx - 1 + siblingImages.length) % siblingImages.length]);
    }

    function nextImage() {
        if (siblingImages.length <= 1 || currentIdx < 0) return;
        openImage(siblingImages[(currentIdx + 1) % siblingImages.length]);
    }

    Component.onCompleted: {
        if (currentPath) openImage(currentPath);
    }

    Process {
        id: webpProc
        property string targetPath: ""
        command: ["python3", "-c", "import sys,hashlib,subprocess,os; p=sys.argv[1]; out='/tmp/kanso-viewer-'+hashlib.md5(p.encode()).hexdigest()[:12]+'.jpg'; (os.path.isfile(out) or subprocess.run(['ffmpeg','-y','-v','quiet','-i',p,'-q:v','2',out])); print(out if os.path.isfile(out) else p)", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                const resolved = text.trim();
                if (resolved) root.displayUrl = root.toFileUrl(resolved);
            }
        }
    }

    Process {
        id: pickerProc
        property string outPath: "/tmp/kanso-viewer-pick.json"
        command: ["bash", "-c", "KANSO_PICKER_MODE=open KANSO_PICKER_TITLE='Open Image' KANSO_PICKER_FILTERS='[{\"label\":\"Images\",\"patterns\":[\"*.png\",\"*.jpg\",\"*.jpeg\",\"*.webp\",\"*.gif\",\"*.svg\",\"*.bmp\"]},{\"label\":\"All Files\",\"patterns\":[\"*\"]}]' KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) {
                        root.openImage(res.uris[0]);
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: scanSiblingsProc
        property string targetDir: ""
        command: ["bash", "-c", "ls -1 \"$1\" 2>/dev/null | grep -iE '\\.(png|jpg|jpeg|webp|gif|bmp|svg)$' | sed \"s|^|$1/|\"", "sh", targetDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = text.trim().split("\n").filter(s => s.length > 0);
                root.siblingImages = list;
                root.currentIdx = list.indexOf(root.currentPath);
            }
        }
    }

    Process {
        id: exifProc
        property string targetPath: ""
        command: ["bash", "-c", "file -b \"$1\"; stat -c 'Size: %s bytes' \"$1\"", "sh", targetPath]
        stdout: StdioCollector {
            onStreamFinished: root.exifText = text.trim()
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            focus: true

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Left) { root.prevImage(); e.accepted = true; }
                else if (e.key === Qt.Key_Right) { root.nextImage(); e.accepted = true; }
                else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) { root.fitMode = false; root.zoom = Math.min(5.0, root.zoom * 1.2); e.accepted = true; }
                else if (e.key === Qt.Key_Minus) { root.fitMode = false; root.zoom = Math.max(0.15, root.zoom / 1.2); e.accepted = true; }
                else if (e.key === Qt.Key_0) { root.fitMode = true; root.zoom = 1.0; e.accepted = true; }
                else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_O) { root.pickImage(); e.accepted = true; }
            }

            // Empty State
            KansoStatusPage {
                visible: root.currentPath === ""
                anchors.fill: parent
                iconName: "image"
                title: "No image open"
                description: "Open an image to view, zoom, rotate, and inspect file metadata."
                actionText: "Open Image..."
                actionIcon: "folder_open"
                onActionTriggered: root.pickImage()
            }

            // Main Image Canvas + EXIF Panel
            RowLayout {
                visible: root.currentPath !== ""
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    WheelHandler {
                        onWheel: (wheel) => {
                            root.fitMode = false;
                            if (wheel.angleDelta.y > 0) root.zoom = Math.min(5.0, root.zoom * 1.12);
                            else if (wheel.angleDelta.y < 0) root.zoom = Math.max(0.15, root.zoom / 1.12);
                        }
                    }

                    Flickable {
                        id: viewerFlick
                        anchors.fill: parent
                        contentWidth: imgStage.width
                        contentHeight: imgStage.height
                        interactive: !root.fitMode
                        clip: true

                        Item {
                            id: imgStage
                            width: Math.max(viewerFlick.width, root.fitMode ? viewerFlick.width : (img.implicitWidth * root.zoom + 24))
                            height: Math.max(viewerFlick.height, root.fitMode ? viewerFlick.height : (img.implicitHeight * root.zoom + 24))

                            Image {
                                id: img
                                anchors.centerIn: parent
                                width: root.fitMode ? Math.max(10, viewerFlick.width - 24) : Math.max(10, implicitWidth * root.zoom)
                                height: root.fitMode ? Math.max(10, viewerFlick.height - 24) : Math.max(10, implicitHeight * root.zoom)
                                source: root.displayUrl
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                rotation: root.rotationDeg
                                mirror: root.flipH
                                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }
                        }
                    }

                    KansoStatusPage {
                        visible: root.currentPath !== "" && img.status === Image.Error
                        anchors.fill: parent
                        iconName: "broken_image"
                        title: "Could not load image"
                        description: root.currentPath
                        actionText: "Open Another Image..."
                        actionIcon: "folder_open"
                        onActionTriggered: root.pickImage()
                    }

                    // Floating Semi-Opaque Bottom Pill Toolbar (GNOME Loupe style)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 14
                        implicitWidth: loupeBar.implicitWidth + 20
                        height: 48
                        radius: 24
                        color: Qt.alpha(Theme.surfaceContainerHigh, 0.90)

                        RowLayout {
                            id: loupeBar
                            anchors.centerIn: parent
                            spacing: 4

                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "chevron_left"
                                enabled: root.siblingImages.length > 1
                                tooltip: "Previous Image (Left)"
                                onClicked: root.prevImage()
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "chevron_right"
                                enabled: root.siblingImages.length > 1
                                tooltip: "Next Image (Right)"
                                onClicked: root.nextImage()
                            }

                            Rectangle { width: 1; height: 20; color: Qt.alpha(Theme.outlineVariant, 0.4) }

                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "zoom_out"
                                tooltip: "Zoom Out (-)"
                                onClicked: { root.fitMode = false; root.zoom = Math.max(0.15, root.zoom / 1.2); }
                            }
                            Rectangle {
                                implicitWidth: 56; implicitHeight: 30; radius: 15
                                color: pctMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: Math.round((root.fitMode ? (img.paintedWidth > 0 && img.implicitWidth > 0 ? img.paintedWidth / img.implicitWidth : 1.0) : root.zoom) * 100) + "%"
                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.onSurface
                                }
                                MouseArea {
                                    id: pctMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.fitMode = false; root.zoom = 1.0; }
                                }
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "zoom_in"
                                tooltip: "Zoom In (+)"
                                onClicked: { root.fitMode = false; root.zoom = Math.min(5.0, root.zoom * 1.2); }
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "fit_screen"
                                active: root.fitMode
                                tooltip: "Fit to Window (0)"
                                onClicked: root.fitMode = !root.fitMode
                            }

                            Rectangle { width: 1; height: 20; color: Qt.alpha(Theme.outlineVariant, 0.4) }

                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "rotate_left"
                                tooltip: "Rotate Left"
                                onClicked: root.rotationDeg = (root.rotationDeg - 90) % 360
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "rotate_right"
                                tooltip: "Rotate Right"
                                onClicked: root.rotationDeg = (root.rotationDeg + 90) % 360
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "flip"
                                active: root.flipH
                                tooltip: "Flip Horizontal"
                                onClicked: root.flipH = !root.flipH
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "info"
                                active: root.showExif
                                tooltip: "Image Info"
                                onClicked: root.showExif = !root.showExif
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "folder_open"
                                tooltip: "Open Image (Ctrl+O)"
                                onClicked: root.pickImage()
                            }
                        }
                    }
                }

                // Properties / EXIF Side Card
                Rectangle {
                    visible: root.showExif
                    Layout.preferredWidth: 260
                    Layout.fillHeight: true
                    radius: Theme.radiusCard
                    color: Theme.surfaceContainerHigh
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 16; spacing: 10
                        Text { text: "Image Details"; font.family: Theme.fontFamily; font.weight: Font.Bold; font.pixelSize: Theme.titleMedium; color: Theme.onSurface }
                        Text { text: root.fileName(root.currentPath); font.family: Theme.fontFamily; font.weight: Font.DemiBold; color: Theme.onSurface; elide: Text.ElideMiddle; Layout.fillWidth: true }
                        Text { text: `${img.implicitWidth} × ${img.implicitHeight} px`; font.family: Theme.fontFamily; color: Theme.primary; font.pixelSize: Theme.bodyMedium }
                        Text { text: root.exifText; wrapMode: Text.WordWrap; Layout.fillWidth: true; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant; font.pixelSize: Theme.bodySmall }
                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }
    }
}
