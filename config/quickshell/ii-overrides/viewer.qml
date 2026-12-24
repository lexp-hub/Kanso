//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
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
    property bool flipV: false
    property bool grayscale: false

    property bool isAnimated: false
    property bool animPlaying: true
    property int animFrames: 1
    property bool fallbackTried: false

    property bool showExif: false
    property bool showEdit: Quickshell.env("KANSO_VIEWER_EDIT") === "1"
    property string exifText: ""

    property int origWidth: 0
    property int origHeight: 0
    property string origFormat: ""
    property int editWidth: 0
    property int editHeight: 0
    property bool lockAspect: true
    property string targetFormat: "Original"
    property int saveQuality: 92
    property bool editBusy: false
    property string editStatusText: ""
    property bool editStatusError: false
    property bool suppressDimSync: false

    readonly property int normRot: ((rotationDeg % 360) + 360) % 360
    readonly property bool swappedAxes: normRot === 90 || normRot === 270
    readonly property int baseWidth: swappedAxes ? origHeight : origWidth
    readonly property int baseHeight: swappedAxes ? origWidth : origHeight

    readonly property string imageFilterRegex: "\\.(png|jpg|jpeg|webp|gif|apng|svg|svgz|bmp|ico|tiff|tif|avif|heic|heif|jxl|qoi|tga|psd|xcf|kra|exr|hdr|raw|dng|cr2|nef|arw|dds|eps|pcx|jp2)$"

    function fileName(p) { return p ? p.split("/").pop() : ""; }
    function dirOf(p) { const i = p ? p.lastIndexOf("/") : -1; return i > 0 ? p.substring(0, i) : root.homeDir; }
    function stemOf(p) {
        const n = fileName(p);
        const dot = n.lastIndexOf(".");
        return dot > 0 ? n.substring(0, dot) : n;
    }
    function extOf(p) {
        const n = fileName(p);
        const dot = n.lastIndexOf(".");
        return dot > 0 ? n.substring(dot + 1).toLowerCase() : "png";
    }
    readonly property string homeDir: Quickshell.env("HOME") || "/home/lex"

    function toFileUrl(p) {
        if (!p) return "";
        if (p.startsWith("file://")) return p;
        return "file://" + p.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function effectiveFormatExt() {
        if (targetFormat !== "Original") return targetFormat.toLowerCase();
        const ext = extOf(currentPath);
        if (["png", "jpg", "jpeg", "webp", "gif", "avif", "bmp", "ico", "tiff", "tif"].indexOf(ext) >= 0) {
            return ext;
        }
        return "png";
    }

    function effectiveFormatArg() {
        const e = effectiveFormatExt().toUpperCase();
        return e === "JPG" ? "JPEG" : e;
    }

    function resetEdits() {
        rotationDeg = 0;
        flipH = false;
        flipV = false;
        grayscale = false;
        targetFormat = "Original";
        saveQuality = 92;
        suppressDimSync = true;
        editWidth = origWidth;
        editHeight = origHeight;
        suppressDimSync = false;
        editStatusText = "";
        editStatusError = false;
    }

    function syncDimensionsAfterRotate() {
        if (origWidth <= 0 || origHeight <= 0) return;
        suppressDimSync = true;
        const tmp = editWidth;
        editWidth = editHeight > 0 ? editHeight : baseWidth;
        editHeight = tmp > 0 ? tmp : baseHeight;
        suppressDimSync = false;
    }

    function applyScalePreset(pct) {
        if (baseWidth <= 0 || baseHeight <= 0) return;
        suppressDimSync = true;
        editWidth = Math.max(1, Math.round(baseWidth * pct));
        editHeight = Math.max(1, Math.round(baseHeight * pct));
        suppressDimSync = false;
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
        isAnimated = false;
        animPlaying = true;
        animFrames = 1;
        fallbackTried = false;
        origWidth = 0;
        origHeight = 0;
        resetEdits();

        const lower = clean.toLowerCase();
        if (lower.endsWith(".gif") || lower.endsWith(".webp") || lower.endsWith(".apng")) {
            displayUrl = "";
            previewProc.targetPath = clean;
            previewProc.forceFlag = "";
            previewProc.running = false;
            previewProc.running = true;
        } else {
            displayUrl = toFileUrl(clean);
        }

        inspectProc.targetPath = clean;
        inspectProc.running = false;
        inspectProc.running = true;

        scanSiblingsProc.targetDir = dirOf(clean);
        scanSiblingsProc.running = false;
        scanSiblingsProc.running = true;
    }

    function tryFallbackPreview() {
        if (fallbackTried || !currentPath) return;
        fallbackTried = true;
        previewProc.targetPath = currentPath;
        previewProc.forceFlag = "--force";
        previewProc.running = false;
        previewProc.running = true;
    }

    function pickImage() {
        pickerProc.outPath = "/tmp/kanso-viewer-pick-" + Date.now() + ".json";
        pickerProc.running = false;
        pickerProc.running = true;
    }

    function saveCopy() {
        if (!currentPath || editBusy) return;
        const ext = effectiveFormatExt();
        const dst = `${dirOf(currentPath)}/${stemOf(currentPath)}_edited.${ext}`;
        runSave(dst, true);
    }

    function overwriteCurrent() {
        if (!currentPath || editBusy) return;
        runSave(currentPath, true);
    }

    function saveAsPick() {
        if (!currentPath || editBusy) return;
        const ext = effectiveFormatExt();
        savePickerProc.suggestedName = `${stemOf(currentPath)}_edited.${ext}`;
        savePickerProc.startDir = dirOf(currentPath);
        savePickerProc.outPath = "/tmp/kanso-viewer-save-" + Date.now() + ".json";
        savePickerProc.running = false;
        savePickerProc.running = true;
    }

    function runSave(dstPath, openAfter) {
        editBusy = true;
        editStatusText = "Processing...";
        editStatusError = false;
        saveProc.dstPath = dstPath;
        saveProc.openAfter = openAfter;
        saveProc.command = [
            "/home/lex/.local/bin/kanso-image-edit", "edit",
            currentPath, dstPath,
            "--rotate", String(normRot),
            "--flip-h", flipH ? "1" : "0",
            "--flip-v", flipV ? "1" : "0",
            "--width", String(editWidth > 0 ? editWidth : baseWidth),
            "--height", String(editHeight > 0 ? editHeight : baseHeight),
            "--grayscale", grayscale ? "1" : "0",
            "--format", effectiveFormatArg(),
            "--quality", String(saveQuality)
        ];
        saveProc.running = false;
        saveProc.running = true;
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
        id: inspectProc
        property string targetPath: ""
        command: ["/home/lex/.local/bin/kanso-image-edit", "inspect", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim() || "{}");
                    if (d.width > 0 && d.height > 0) {
                        root.origWidth = d.width;
                        root.origHeight = d.height;
                        root.suppressDimSync = true;
                        root.editWidth = root.baseWidth;
                        root.editHeight = root.baseHeight;
                        root.suppressDimSync = false;
                    }
                    root.origFormat = d.format || "";
                    if (d.animated) {
                        root.isAnimated = true;
                        root.animFrames = d.frames || 1;
                    }
                    root.exifText = d.info || "";
                } catch (e) {}
            }
        }
    }

    Process {
        id: previewProc
        property string targetPath: ""
        property string forceFlag: ""
        command: forceFlag ? ["/home/lex/.local/bin/kanso-image-edit", "preview", targetPath, forceFlag] : ["/home/lex/.local/bin/kanso-image-edit", "preview", targetPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim() || "{}");
                    if (d.animated) {
                        root.isAnimated = true;
                        root.animFrames = d.frames || 1;
                    }
                    if (d.path) {
                        root.displayUrl = root.toFileUrl(d.path) + "?t=" + Date.now();
                    }
                } catch (e) {
                    root.displayUrl = root.toFileUrl(previewProc.targetPath);
                }
            }
        }
    }

    Process {
        id: saveProc
        property string dstPath: ""
        property bool openAfter: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.editBusy = false;
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (res.ok) {
                        const savedPath = res.path || saveProc.dstPath;
                        const msg = "Saved: " + root.fileName(savedPath);
                        if (saveProc.openAfter) {
                            root.openImage(savedPath);
                        }
                        root.editStatusText = msg;
                        root.editStatusError = false;
                    } else {
                        root.editStatusText = res.error || "Save failed";
                        root.editStatusError = true;
                    }
                } catch (e) {
                    root.editStatusText = "Save failed";
                    root.editStatusError = true;
                }
            }
        }
    }

    Process {
        id: pickerProc
        property string outPath: "/tmp/kanso-viewer-pick.json"
        command: ["bash", "-c", "KANSO_PICKER_MODE=open KANSO_PICKER_TITLE='Open Image' KANSO_PICKER_FILTERS='[{\"label\":\"All Images\",\"patterns\":[\"*.png\",\"*.jpg\",\"*.jpeg\",\"*.webp\",\"*.gif\",\"*.apng\",\"*.svg\",\"*.svgz\",\"*.bmp\",\"*.ico\",\"*.tiff\",\"*.tif\",\"*.avif\",\"*.heic\",\"*.heif\",\"*.jxl\",\"*.qoi\",\"*.tga\",\"*.psd\",\"*.xcf\",\"*.kra\",\"*.exr\",\"*.hdr\",\"*.raw\",\"*.dng\",\"*.cr2\",\"*.nef\",\"*.arw\"]},{\"label\":\"All Files\",\"patterns\":[\"*\"]}]' KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath]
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
        id: savePickerProc
        property string outPath: "/tmp/kanso-viewer-save.json"
        property string suggestedName: "image_edited.png"
        property string startDir: root.homeDir
        command: ["bash", "-c", "KANSO_PICKER_MODE=save KANSO_PICKER_TITLE='Save Edited Image' KANSO_PICKER_CURRENT_NAME=\"$2\" KANSO_PICKER_START_DIR=\"$3\" KANSO_PICKER_OUT=\"$1\" qs -p \"$HOME/.config/quickshell/ii/filepicker.qml\" >/dev/null 2>&1; [ -f \"$1\" ] && cat \"$1\"", "sh", outPath, suggestedName, startDir]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim() || "{}");
                    if (!res.cancelled && res.uris && res.uris.length > 0) {
                        let p = res.uris[0];
                        if (p.startsWith("file://")) {
                            try { p = decodeURIComponent(p.slice(7)); } catch (e) { p = p.slice(7); }
                        }
                        root.runSave(p, true);
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: scanSiblingsProc
        property string targetDir: ""
        command: ["bash", "-c", "ls -1 \"$1\" 2>/dev/null | grep -iE '" + root.imageFilterRegex + "' | sed \"s|^|$1/|\"", "sh", targetDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = text.trim().split("\n").filter(s => s.length > 0);
                root.siblingImages = list;
                root.currentIdx = list.indexOf(root.currentPath);
            }
        }
    }

    customBody: Component {
        Item {
            id: bodyRoot
            anchors.fill: parent
            focus: true

            readonly property real activeImplicitWidth: root.isAnimated ? animImg.implicitWidth : img.implicitWidth
            readonly property real activeImplicitHeight: root.isAnimated ? animImg.implicitHeight : img.implicitHeight
            readonly property real activePaintedWidth: root.isAnimated ? animImg.paintedWidth : img.paintedWidth
            readonly property bool activeLoadError: root.isAnimated ? (animImg.status === AnimatedImage.Error) : (img.status === Image.Error)

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Left) { root.prevImage(); e.accepted = true; }
                else if (e.key === Qt.Key_Right) { root.nextImage(); e.accepted = true; }
                else if (e.key === Qt.Key_Space && root.isAnimated) { root.animPlaying = !root.animPlaying; e.accepted = true; }
                else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) { root.fitMode = false; root.zoom = Math.min(5.0, root.zoom * 1.2); e.accepted = true; }
                else if (e.key === Qt.Key_Minus) { root.fitMode = false; root.zoom = Math.max(0.15, root.zoom / 1.2); e.accepted = true; }
                else if (e.key === Qt.Key_0) { root.fitMode = true; root.zoom = 1.0; e.accepted = true; }
                else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_O) { root.pickImage(); e.accepted = true; }
                else if (e.modifiers === Qt.ControlModifier && e.key === Qt.Key_E) {
                    root.showEdit = !root.showEdit;
                    if (root.showEdit) root.showExif = false;
                    e.accepted = true;
                }
            }

            // Empty State
            KansoStatusPage {
                visible: root.currentPath === ""
                anchors.fill: parent
                iconName: "image"
                title: "No image open"
                description: "Open PNG, JPEG, GIF, WebP, SVG, AVIF, HEIC, JXL, RAW, PSD, XCF and more."
                actionText: "Open Image..."
                actionIcon: "folder_open"
                onActionTriggered: root.pickImage()
            }

            // Main Image Canvas + Side Panel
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
                            width: Math.max(viewerFlick.width, root.fitMode ? viewerFlick.width : (bodyRoot.activeImplicitWidth * root.zoom + 24))
                            height: Math.max(viewerFlick.height, root.fitMode ? viewerFlick.height : (bodyRoot.activeImplicitHeight * root.zoom + 24))

                            Image {
                                id: img
                                visible: !root.isAnimated
                                anchors.centerIn: parent
                                width: root.fitMode ? Math.max(10, viewerFlick.width - 24) : Math.max(10, implicitWidth * root.zoom)
                                height: root.fitMode ? Math.max(10, viewerFlick.height - 24) : Math.max(10, implicitHeight * root.zoom)
                                source: !root.isAnimated ? root.displayUrl : ""
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                rotation: root.rotationDeg
                                mirror: root.flipH
                                transform: Scale {
                                    origin.x: img.width / 2
                                    origin.y: img.height / 2
                                    yScale: root.flipV ? -1 : 1
                                }
                                layer.enabled: root.grayscale
                                layer.effect: Desaturate { desaturation: 1.0 }
                                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                onStatusChanged: {
                                    if (status === Image.Ready && root.origWidth === 0 && implicitWidth > 0) {
                                        root.origWidth = implicitWidth;
                                        root.origHeight = implicitHeight;
                                        root.suppressDimSync = true;
                                        root.editWidth = root.baseWidth;
                                        root.editHeight = root.baseHeight;
                                        root.suppressDimSync = false;
                                    } else if (status === Image.Error && root.displayUrl !== "" && !root.fallbackTried) {
                                        root.tryFallbackPreview();
                                    }
                                }
                            }

                            AnimatedImage {
                                id: animImg
                                visible: root.isAnimated
                                anchors.centerIn: parent
                                width: root.fitMode ? Math.max(10, viewerFlick.width - 24) : Math.max(10, implicitWidth * root.zoom)
                                height: root.fitMode ? Math.max(10, viewerFlick.height - 24) : Math.max(10, implicitHeight * root.zoom)
                                source: root.isAnimated ? root.displayUrl : ""
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                playing: root.animPlaying
                                paused: !root.animPlaying
                                rotation: root.rotationDeg
                                mirror: root.flipH
                                transform: Scale {
                                    origin.x: animImg.width / 2
                                    origin.y: animImg.height / 2
                                    yScale: root.flipV ? -1 : 1
                                }
                                layer.enabled: root.grayscale
                                layer.effect: Desaturate { desaturation: 1.0 }
                                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                onStatusChanged: {
                                    if (status === AnimatedImage.Ready && root.origWidth === 0 && implicitWidth > 0) {
                                        root.origWidth = implicitWidth;
                                        root.origHeight = implicitHeight;
                                        root.suppressDimSync = true;
                                        root.editWidth = root.baseWidth;
                                        root.editHeight = root.baseHeight;
                                        root.suppressDimSync = false;
                                    }
                                }
                            }
                        }
                    }

                    KansoStatusPage {
                        visible: root.currentPath !== "" && root.fallbackTried && bodyRoot.activeLoadError
                        anchors.fill: parent
                        iconName: "broken_image"
                        title: "Could not load image"
                        description: root.currentPath
                        actionText: "Open Another Image..."
                        actionIcon: "folder_open"
                        onActionTriggered: root.pickImage()
                    }

                    // Top-left compact badge for animated GIF/WebP
                    Rectangle {
                        visible: root.isAnimated
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 10
                        implicitWidth: animBadgeRow.implicitWidth + 16
                        height: 28
                        radius: 14
                        color: Qt.alpha(Theme.surfaceContainerHigh, 0.88)
                        RowLayout {
                            id: animBadgeRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                text: root.origFormat || "ANIM"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.primary
                            }
                            Text {
                                text: `${animImg.currentFrame + 1}/${Math.max(1, animImg.frameCount > 0 ? animImg.frameCount : root.animFrames)}`
                                font.family: Theme.monoFont
                                font.pixelSize: 11
                                color: Theme.onSurfaceVariant
                            }
                        }
                    }

                    // Floating Semi-Opaque Bottom Pill Toolbar (GNOME Loupe style)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 14
                        implicitWidth: loupeBar.implicitWidth + 20
                        height: 48
                        radius: 24
                        color: Qt.alpha(Theme.surfaceContainerHigh, 0.92)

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

                            KansoIconButton {
                                visible: root.isAnimated
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: root.animPlaying ? "pause" : "play_arrow"
                                active: !root.animPlaying
                                tooltip: root.animPlaying ? "Pause Animation (Space)" : "Play Animation (Space)"
                                onClicked: root.animPlaying = !root.animPlaying
                            }

                            Rectangle { width: 1; height: 20; color: Qt.alpha(Theme.outlineVariant, 0.6) }

                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "zoom_out"
                                tooltip: "Zoom Out (-)"
                                onClicked: { root.fitMode = false; root.zoom = Math.max(0.15, root.zoom / 1.2); }
                            }
                            Rectangle {
                                implicitWidth: 54; implicitHeight: 30; radius: 15
                                color: pctMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : "transparent"
                                Text {
                                    anchors.centerIn: parent
                                    text: Math.round((root.fitMode ? (bodyRoot.activePaintedWidth > 0 && bodyRoot.activeImplicitWidth > 0 ? bodyRoot.activePaintedWidth / bodyRoot.activeImplicitWidth : 1.0) : root.zoom) * 100) + "%"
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

                            Rectangle { width: 1; height: 20; color: Qt.alpha(Theme.outlineVariant, 0.6) }

                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "rotate_left"
                                tooltip: "Rotate Left"
                                onClicked: { root.rotationDeg -= 90; root.syncDimensionsAfterRotate(); }
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "rotate_right"
                                tooltip: "Rotate Right"
                                onClicked: { root.rotationDeg += 90; root.syncDimensionsAfterRotate(); }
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
                                materialIcon: "tune"
                                active: root.showEdit
                                tooltip: "Quick Edit (Ctrl+E)"
                                onClicked: {
                                    root.showEdit = !root.showEdit;
                                    if (root.showEdit) root.showExif = false;
                                }
                            }
                            KansoIconButton {
                                implicitWidth: 34; implicitHeight: 34
                                materialIcon: "info"
                                active: root.showExif
                                tooltip: "Image Info"
                                onClicked: {
                                    root.showExif = !root.showExif;
                                    if (root.showExif) root.showEdit = false;
                                }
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

                // Quick Edit Side Card
                Rectangle {
                    visible: root.showEdit
                    Layout.preferredWidth: 300
                    Layout.fillHeight: true
                    radius: Theme.radiusCard
                    color: Theme.surfaceContainerHigh

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 16
                        contentWidth: width
                        contentHeight: editCol.implicitHeight
                        clip: true

                        ColumnLayout {
                            id: editCol
                            width: parent.width
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "Quick Edit"
                                    font.family: Theme.fontFamily
                                    font.weight: Font.Bold
                                    font.pixelSize: Theme.titleMedium
                                    color: Theme.onSurface
                                    Layout.fillWidth: true
                                }
                                KansoIconButton {
                                    implicitWidth: 30; implicitHeight: 30
                                    materialIcon: "restart_alt"
                                    tooltip: "Reset Changes"
                                    onClicked: root.resetEdits()
                                }
                            }

                            // Transform section
                            Text {
                                text: "Transform"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.onSurfaceVariant
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                KansoIconButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    materialIcon: "rotate_left"
                                    tooltip: "Rotate -90°"
                                    onClicked: { root.rotationDeg -= 90; root.syncDimensionsAfterRotate(); }
                                }
                                KansoIconButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    materialIcon: "rotate_right"
                                    tooltip: "Rotate +90°"
                                    onClicked: { root.rotationDeg += 90; root.syncDimensionsAfterRotate(); }
                                }
                                KansoIconButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    materialIcon: "flip"
                                    active: root.flipH
                                    tooltip: "Flip Horizontal"
                                    onClicked: root.flipH = !root.flipH
                                }
                                KansoIconButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    materialIcon: "swap_vert"
                                    active: root.flipV
                                    tooltip: "Flip Vertical"
                                    onClicked: root.flipV = !root.flipV
                                }
                                KansoIconButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    materialIcon: "contrast"
                                    active: root.grayscale
                                    tooltip: "Grayscale"
                                    onClicked: root.grayscale = !root.grayscale
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.7) }

                            // Resize section
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "Resize (px)"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: Theme.onSurfaceVariant
                                    Layout.fillWidth: true
                                }
                                Text {
                                    visible: root.baseWidth > 0
                                    text: `${root.baseWidth}×${root.baseHeight}`
                                    font.family: Theme.monoFont
                                    font.pixelSize: 11
                                    color: Theme.onSurfaceVariant
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                TextField {
                                    id: widthField
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    text: root.editWidth > 0 ? String(root.editWidth) : ""
                                    placeholderText: "Width"
                                    inputMethodHints: Qt.ImhDigitsOnly
                                    validator: IntValidator { bottom: 1; top: 32768 }
                                    color: Theme.onSurface
                                    font.family: Theme.monoFont
                                    font.pixelSize: 13
                                    horizontalAlignment: Text.AlignHCenter
                                    background: Rectangle {
                                        radius: 10
                                        color: Theme.surfaceContainerHighest
                                        border.width: widthField.activeFocus ? 1 : 0
                                        border.color: Theme.primary
                                    }
                                    onTextEdited: {
                                        if (root.suppressDimSync) return;
                                        const v = parseInt(text);
                                        if (!isNaN(v) && v > 0) {
                                            root.editWidth = v;
                                            if (root.lockAspect && root.baseWidth > 0 && root.baseHeight > 0) {
                                                root.suppressDimSync = true;
                                                root.editHeight = Math.max(1, Math.round(v * root.baseHeight / root.baseWidth));
                                                root.suppressDimSync = false;
                                            }
                                        }
                                    }
                                }

                                KansoIconButton {
                                    implicitWidth: 34; implicitHeight: 34
                                    materialIcon: root.lockAspect ? "link" : "link_off"
                                    active: root.lockAspect
                                    tooltip: root.lockAspect ? "Aspect Ratio Locked" : "Aspect Ratio Unlocked"
                                    onClicked: root.lockAspect = !root.lockAspect
                                }

                                TextField {
                                    id: heightField
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    text: root.editHeight > 0 ? String(root.editHeight) : ""
                                    placeholderText: "Height"
                                    inputMethodHints: Qt.ImhDigitsOnly
                                    validator: IntValidator { bottom: 1; top: 32768 }
                                    color: Theme.onSurface
                                    font.family: Theme.monoFont
                                    font.pixelSize: 13
                                    horizontalAlignment: Text.AlignHCenter
                                    background: Rectangle {
                                        radius: 10
                                        color: Theme.surfaceContainerHighest
                                        border.width: heightField.activeFocus ? 1 : 0
                                        border.color: Theme.primary
                                    }
                                    onTextEdited: {
                                        if (root.suppressDimSync) return;
                                        const v = parseInt(text);
                                        if (!isNaN(v) && v > 0) {
                                            root.editHeight = v;
                                            if (root.lockAspect && root.baseWidth > 0 && root.baseHeight > 0) {
                                                root.suppressDimSync = true;
                                                root.editWidth = Math.max(1, Math.round(v * root.baseWidth / root.baseHeight));
                                                root.suppressDimSync = false;
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { label: "100%", pct: 1.0 },
                                        { label: "75%", pct: 0.75 },
                                        { label: "50%", pct: 0.5 },
                                        { label: "25%", pct: 0.25 }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 28
                                        radius: 14
                                        color: presetMouse.containsMouse ? Theme.secondaryContainer : Theme.surfaceContainerHighest
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: presetMouse.containsMouse ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                        }
                                        MouseArea {
                                            id: presetMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.applyScalePreset(modelData.pct)
                                        }
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.7) }

                            // Format section
                            Text {
                                text: "Format"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.onSurfaceVariant
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: ["Original", "PNG", "JPG", "WEBP", "GIF", "AVIF", "BMP", "ICO"]
                                    delegate: Rectangle {
                                        required property string modelData
                                        readonly property bool selected: root.targetFormat === modelData
                                        width: fmtLabel.implicitWidth + 20
                                        height: 28
                                        radius: 14
                                        color: selected ? Theme.secondaryContainer : (fmtMouse.containsMouse ? Qt.alpha(Theme.onSurface, 0.08) : Theme.surfaceContainerHighest)
                                        Text {
                                            id: fmtLabel
                                            anchors.centerIn: parent
                                            text: modelData
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: selected ? Font.Bold : Font.Medium
                                            color: selected ? Theme.onSecondaryContainer : Theme.onSurfaceVariant
                                        }
                                        MouseArea {
                                            id: fmtMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.targetFormat = modelData
                                        }
                                    }
                                }
                            }

                            // Quality slider (for lossy formats)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                visible: {
                                    const f = root.effectiveFormatArg();
                                    return f === "JPEG" || f === "WEBP" || f === "AVIF";
                                }
                                Text {
                                    text: `Quality: ${root.saveQuality}%`
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.onSurfaceVariant
                                }
                                KansoSlider {
                                    Layout.fillWidth: true
                                    from: 50
                                    to: 100
                                    stepSize: 1
                                    value: root.saveQuality
                                    showValue: false
                                    onMoved: (v) => root.saveQuality = Math.round(v)
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.outlineVariant, 0.7) }

                            // Save Actions
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KansoPillButton {
                                    Layout.fillWidth: true
                                    variant: KansoPillButton.Variant.Filled
                                    materialIcon: "save"
                                    text: "Save Copy"
                                    enabled: !root.editBusy
                                    onClicked: root.saveCopy()
                                }
                                KansoIconButton {
                                    implicitWidth: 38; implicitHeight: 38
                                    materialIcon: "save_as"
                                    tooltip: "Save As..."
                                    enabled: !root.editBusy
                                    onClicked: root.saveAsPick()
                                }
                            }

                            KansoPillButton {
                                Layout.fillWidth: true
                                variant: KansoPillButton.Variant.Tonal
                                materialIcon: "published_with_changes"
                                text: "Overwrite Original"
                                enabled: !root.editBusy && root.targetFormat === "Original"
                                onClicked: root.overwriteCurrent()
                            }

                            Text {
                                visible: root.editStatusText !== ""
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: root.editStatusText
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: root.editStatusError ? Theme.error : Theme.success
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
                        Text { text: `${bodyRoot.activeImplicitWidth} × ${bodyRoot.activeImplicitHeight} px`; font.family: Theme.fontFamily; color: Theme.primary; font.pixelSize: Theme.bodyMedium }
                        Text { text: root.exifText; wrapMode: Text.WordWrap; Layout.fillWidth: true; font.family: Theme.fontFamily; color: Theme.onSurfaceVariant; font.pixelSize: Theme.bodySmall }
                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }
    }
}
