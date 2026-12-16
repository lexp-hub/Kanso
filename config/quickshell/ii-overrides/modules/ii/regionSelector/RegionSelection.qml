pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.synchronizer
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
    id: root
    visible: false
    color: "transparent"
    WlrLayershell.namespace: "quickshell:regionSelector"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    // Modes
    // TODO: Ask: sidebar AI
    enum SnipAction { Copy, Edit, Search, CharRecognition, Record, RecordWithSound } 
    enum SelectionMode { RectCorners, Circle }
    enum Phase { Select, Post }
    property var action: RegionSelection.SnipAction.Copy
    property var selectionMode: RegionSelection.SelectionMode.RectCorners
    property var phase: RegionSelection.Phase.Select
    property int captureTarget: 0 // 0=Selection, 1=Screen, 2=Window
    property bool isVideo: action === RegionSelection.SnipAction.Record || action === RegionSelection.SnipAction.RecordWithSound
    property bool soundEnabled: action === RegionSelection.SnipAction.RecordWithSound
    property bool lensEnabled: action === RegionSelection.SnipAction.Search
    property bool ocrEnabled: action === RegionSelection.SnipAction.CharRecognition
    property int recordingSeconds: 0
    signal dismiss()

    function syncAction() {
        if (isVideo) {
            action = soundEnabled ? RegionSelection.SnipAction.RecordWithSound : RegionSelection.SnipAction.Record;
        } else if (lensEnabled) {
            action = RegionSelection.SnipAction.Search;
        } else if (ocrEnabled) {
            action = RegionSelection.SnipAction.CharRecognition;
        } else {
            action = RegionSelection.SnipAction.Copy;
        }
    }
    onIsVideoChanged: syncAction()
    onSoundEnabledChanged: syncAction()
    onLensEnabledChanged: {
        if (lensEnabled && ocrEnabled) ocrEnabled = false;
        syncAction();
    }
    onOcrEnabledChanged: {
        if (ocrEnabled && lensEnabled) lensEnabled = false;
        syncAction();
    }

    onCaptureTargetChanged: {
        if (captureTarget === 1) { // Screen
            dragStartX = 0;
            dragStartY = 0;
            draggingX = screen.width;
            draggingY = screen.height;
        } else if (captureTarget === 0 || captureTarget === 2) {
            dragStartX = 0;
            dragStartY = 0;
            draggingX = 0;
            draggingY = 0;
        }
    }

    function captureCurrentTarget() {
        if (captureTarget === 1) {
            dragStartX = 0;
            dragStartY = 0;
            draggingX = screen.width;
            draggingY = screen.height;
            snip();
            return;
        }
        if (regionWidth > 4 && regionHeight > 4) {
            snip();
        } else if (targetedRegionValid()) {
            setRegionToTargeted();
            snip();
        }
    }

    // Styles
    property string screenshotDir: Directories.screenshotTemp
    property color overlayColor: ColorUtils.transparentize("#000000", 0.4)
    property color brightText: Appearance.m3colors.darkmode ? Appearance.colors.colOnLayer0 : Appearance.colors.colLayer0
    property color brightSecondary: Appearance.m3colors.darkmode ? Appearance.colors.colSecondary : Appearance.colors.colOnSecondary
    property color brightTertiary: Appearance.m3colors.darkmode ? Appearance.colors.colTertiary : Qt.lighter(Appearance.colors.colPrimary)
    property color selectionBorderColor: ColorUtils.mix(brightText, brightSecondary, 0.5)
    property color selectionFillColor: "#33ffffff"
    property color windowBorderColor: brightSecondary
    property color windowFillColor: ColorUtils.transparentize(windowBorderColor, 0.85)
    property color imageBorderColor: brightTertiary
    property color imageFillColor: ColorUtils.transparentize(imageBorderColor, 0.85)
    property color onBorderColor: "#ff000000"
    property real targetRegionOpacity: Config.options.regionSelector.targetRegions.opacity
    property bool contentRegionOpacity: Config.options.regionSelector.targetRegions.contentRegionOpacity

    // Vars for indicators
    readonly property var windows: [...HyprlandData.windowList].sort((a, b) => {
        // Sort floating=true windows before others
        if (a.floating === b.floating) return 0;
        return a.floating ? -1 : 1;
    })
    readonly property var layers: HyprlandData.layers
    readonly property real falsePositivePreventionRatio: 0.5

    // Screen & interaction vars
    readonly property HyprlandMonitor hyprlandMonitor: Hyprland.monitorFor(screen)
    readonly property real monitorScale: hyprlandMonitor.scale
    readonly property real monitorOffsetX: hyprlandMonitor.x
    readonly property real monitorOffsetY: hyprlandMonitor.y
    property int activeWorkspaceId: hyprlandMonitor.activeWorkspace?.id ?? 0
    property string screenshotPath: `${root.screenshotDir}/image-${screen.name}`
    property real dragStartX: 0
    property real dragStartY: 0
    property real draggingX: 0
    property real draggingY: 0
    property real dragDiffX: 0
    property real dragDiffY: 0
    property bool draggedAway: (dragDiffX !== 0 || dragDiffY !== 0)
    property bool dragging: false
    property bool hasSelection: false
    property bool movingRegion: false
    property real moveOffsetX: 0
    property real moveOffsetY: 0
    property real savedWidth: 0
    property real savedHeight: 0
    property list<point> points: []
    property var mouseButton: null
    property var imageRegions: []
    readonly property list<var> windowRegions: RegionFunctions.filterWindowRegionsByLayers(
        root.windows.filter(w => w.workspace.id === root.activeWorkspaceId),
        root.layerRegions
    ).map(window => {
        return {
            at: [window.at[0] - root.monitorOffsetX, window.at[1] - root.monitorOffsetY],
            size: [window.size[0], window.size[1]],
            class: window.class,
            title: window.title,
        }
    })
    readonly property list<var> layerRegions: {
        const layersOfThisMonitor = root.layers[root.hyprlandMonitor.name]
        const topLayers = layersOfThisMonitor?.levels["2"]
        if (!topLayers) return [];
        const nonBarTopLayers = topLayers
            .filter(layer => !(layer.namespace.includes(":bar") || layer.namespace.includes(":verticalBar") || layer.namespace.includes(":dock")))
            .map(layer => {
            return {
                at: [layer.x, layer.y],
                size: [layer.w, layer.h],
                namespace: layer.namespace,
            }
        })
        const offsetAdjustedLayers = nonBarTopLayers.map(layer => {
            return {
                at: [layer.at[0] - root.monitorOffsetX, layer.at[1] - root.monitorOffsetY],
                size: layer.size,
                namespace: layer.namespace,
            }
        });
        return offsetAdjustedLayers;
    }

    // Config
    property bool isCircleSelection: (root.selectionMode === RegionSelection.SelectionMode.Circle)
    property bool enableWindowRegions: Config.options.regionSelector.targetRegions.windows && !isCircleSelection && root.captureTarget === 2
    property bool enableLayerRegions: false
    property bool enableContentRegions: false

    // Target
    property real targetedRegionX: -1
    property real targetedRegionY: -1
    property real targetedRegionWidth: 0
    property real targetedRegionHeight: 0
    function targetedRegionValid() {
        return (root.targetedRegionX >= 0 && root.targetedRegionY >= 0)
    }
    function setRegionToTargeted() {
        const padding = Config.options.regionSelector.targetRegions.selectionPadding; // Make borders not cut off n stuff
        root.regionX = root.targetedRegionX - padding;
        root.regionY = root.targetedRegionY - padding;
        root.regionWidth = root.targetedRegionWidth + padding * 2;
        root.regionHeight = root.targetedRegionHeight + padding * 2;
    }

    function updateTargetedRegion(x, y) {
        // Image regions
        const clickedRegion = root.imageRegions.find(region => {
            return region.at[0] <= x && x <= region.at[0] + region.size[0] && region.at[1] <= y && y <= region.at[1] + region.size[1];
        });
        if (clickedRegion) {
            root.targetedRegionX = clickedRegion.at[0];
            root.targetedRegionY = clickedRegion.at[1];
            root.targetedRegionWidth = clickedRegion.size[0];
            root.targetedRegionHeight = clickedRegion.size[1];
            return;
        }

        // Layer regions
        const clickedLayer = root.layerRegions.find(region => {
            return region.at[0] <= x && x <= region.at[0] + region.size[0] && region.at[1] <= y && y <= region.at[1] + region.size[1];
        });
        if (clickedLayer) {
            root.targetedRegionX = clickedLayer.at[0];
            root.targetedRegionY = clickedLayer.at[1];
            root.targetedRegionWidth = clickedLayer.size[0];
            root.targetedRegionHeight = clickedLayer.size[1];
            return;
        }

        // Window regions
        const clickedWindow = root.windowRegions.find(region => {
            return region.at[0] <= x && x <= region.at[0] + region.size[0] && region.at[1] <= y && y <= region.at[1] + region.size[1];
        });
        if (clickedWindow) {
            root.targetedRegionX = clickedWindow.at[0];
            root.targetedRegionY = clickedWindow.at[1];
            root.targetedRegionWidth = clickedWindow.size[0];
            root.targetedRegionHeight = clickedWindow.size[1];
            return;
        }

        root.targetedRegionX = -1;
        root.targetedRegionY = -1;
        root.targetedRegionWidth = 0;
        root.targetedRegionHeight = 0;
    }

    property real regionWidth: Math.abs(draggingX - dragStartX)
    property real regionHeight: Math.abs(draggingY - dragStartY)
    property real regionX: Math.min(dragStartX, draggingX)
    property real regionY: Math.min(dragStartY, draggingY)

    // Screenshot stuff
    TempScreenshotProcess {
        id: screenshotProc
        running: true
        screen: root.screen
        screenshotDir: root.screenshotDir
        screenshotPath: root.screenshotPath
        onExited: (exitCode, exitStatus) => {
            if (root.enableContentRegions) imageDetectionProcess.running = true;
            root.preparationDone = !checkRecordingProc.running;
        }
    }
    property bool isRecording: root.action === RegionSelection.SnipAction.Record || root.action === RegionSelection.SnipAction.RecordWithSound
    property bool recordingShouldStop: false
    Process {
        id: checkRecordingProc
        running: isRecording
        command: ["pidof", "wf-recorder"]
        onExited: (exitCode, exitStatus) => {
            root.preparationDone = !screenshotProc.running
            root.recordingShouldStop = (exitCode === 0);
        }
    }
    property bool preparationDone: false
    onPreparationDoneChanged: {
        if (!preparationDone) return;
        if (root.isRecording && root.recordingShouldStop) {
            Quickshell.execDetached([Directories.recordScriptPath]);
            root.dismiss();
            return;
        }
        root.visible = true;
    }

    Process {
        id: imageDetectionProcess
        command: ["bash", "-c", `${Directories.scriptPath}/images/find-regions-venv.sh ` 
            + `--hyprctl ` 
            + `--image '${StringUtils.shellSingleQuoteEscape(root.screenshotPath)}' ` 
            + `--max-width ${Math.round(root.screen.width * root.falsePositivePreventionRatio)} ` 
            + `--max-height ${Math.round(root.screen.height * root.falsePositivePreventionRatio)} `]
        stdout: StdioCollector {
            id: imageDimensionCollector
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(imageDimensionCollector.text || "[]");
                    imageRegions = RegionFunctions.filterImageRegions(parsed, root.windowRegions);
                } catch (e) {
                    imageRegions = [];
                }
            }
        }
    }

    function getScreenshotAction() {
        switch(root.action) {
            case RegionSelection.SnipAction.Copy:
                return ScreenshotAction.Action.Copy;
            case RegionSelection.SnipAction.Edit:
                return ScreenshotAction.Action.Edit;
            case RegionSelection.SnipAction.Search:
                return ScreenshotAction.Action.Search;
            case RegionSelection.SnipAction.CharRecognition:
                return ScreenshotAction.Action.CharRecognition;
            case RegionSelection.SnipAction.Record:
                return ScreenshotAction.Action.Record;
            case RegionSelection.SnipAction.RecordWithSound:
                return ScreenshotAction.Action.RecordWithSound;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                root.dismiss();
                return;
        }
    }

    // Execution after selection
    function snip() {
        // Validity check
        if (root.regionWidth <= 0 || root.regionHeight <= 0) {
            console.warn("[Region Selector] Invalid region size, skipping snip.");
            root.dismiss();
        }

        // Clamp region to screen bounds
        root.regionX = Math.max(0, Math.min(root.regionX, root.screen.width - root.regionWidth));
        root.regionY = Math.max(0, Math.min(root.regionY, root.screen.height - root.regionHeight));
        root.regionWidth = Math.max(0, Math.min(root.regionWidth, root.screen.width - root.regionX));
        root.regionHeight = Math.max(0, Math.min(root.regionHeight, root.screen.height - root.regionY));

        // Adjust action
        if (root.action === RegionSelection.SnipAction.Copy || root.action === RegionSelection.SnipAction.Edit) {
            root.action = root.mouseButton === Qt.RightButton ? RegionSelection.SnipAction.Edit : RegionSelection.SnipAction.Copy;
        }
        
        const screenshotDir = Config.options.screenSnip.savePath !== "" ? //
            Config.options.screenSnip.savePath : "";
        var screenshotAction = root.getScreenshotAction();
        const command = ScreenshotAction.getCommand(
            root.regionX * root.monitorScale, //
            root.regionY * root.monitorScale, //
            root.regionWidth * root.monitorScale,// 
            root.regionHeight * root.monitorScale, //
            root.screenshotPath, //
            screenshotAction, //
            screenshotDir
        )
        Quickshell.execDetached(command);
        if (root.action == RegionSelection.SnipAction.Record || root.action == RegionSelection.SnipAction.RecordWithSound) {
            root.phase = RegionSelection.Phase.Post
            root.selectionMode = RegionSelection.SelectionMode.RectCorners
        } else {
            root.dismiss();
        }
    }

    // Only clickable in Selection phase (or Stop pill in Post phase)
    mask: Region {
        item: switch(root.phase) {
            case RegionSelection.Phase.Select: return mouseArea;
            case RegionSelection.Phase.Post: return stopRecordingPill;
        }
    }

    Timer {
        id: recordElapsedTimer
        interval: 1000
        repeat: true
        running: root.phase === RegionSelection.Phase.Post
        onTriggered: root.recordingSeconds += 1
    }

    Image { // Exact pixel-perfect frozen frame from grim (avoids ScreencopyView fractional-scale ghosting)
        id: frozenFrame
        anchors.fill: parent
        source: (!root.isVideo && root.preparationDone) ? ("file://" + root.screenshotPath) : ""
        fillMode: Image.Stretch
        smooth: true
        mipmap: true
        cache: false
        asynchronous: false
        visible: root.phase === RegionSelection.Phase.Select && !root.isVideo
    }

    Item {
        id: keyCatcher
        focus: root.visible
        Keys.onPressed: (event) => { // Esc to close, Enter/Space to capture
            if (event.key === Qt.Key_Escape) {
                root.dismiss();
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.captureCurrentTarget();
            }
        }
    }

    // Active recording floating stop pill (Post phase)
    Rectangle {
        id: stopRecordingPill
        z: 9999
        visible: root.phase === RegionSelection.Phase.Post
        anchors {
            top: parent.top
            topMargin: 16
            horizontalCenter: parent.horizontalCenter
        }
        implicitWidth: stopRecRow.implicitWidth + 28
        implicitHeight: 42
        radius: Appearance.rounding.full
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: Appearance.colors.colError

        RowLayout {
            id: stopRecRow
            anchors.centerIn: parent
            spacing: 10

            Rectangle {
                width: 10
                height: 10
                radius: 5
                color: Appearance.colors.colError
                SequentialAnimation on opacity {
                    running: stopRecordingPill.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: 600; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: 600; easing.type: Easing.InOutSine }
                }
            }

            StyledText {
                text: {
                    const m = Math.floor(root.recordingSeconds / 60).toString().padStart(2, "0");
                    const s = (root.recordingSeconds % 60).toString().padStart(2, "0");
                    return `${Translation.tr("Recording")}  ${m}:${s}`;
                }
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer1
            }

            RippleButton {
                implicitWidth: stopLbl.implicitWidth + 18
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colError
                colBackgroundHover: Appearance.colors.colErrorHover
                onClicked: {
                    Quickshell.execDetached([Directories.recordScriptPath]);
                    root.dismiss();
                }
                contentItem: StyledText {
                    id: stopLbl
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Stop")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnError
                }
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        readonly property bool insideSelection: root.hasSelection
            && mouseX >= root.regionX && mouseX <= root.regionX + root.regionWidth
            && mouseY >= root.regionY && mouseY <= root.regionY + root.regionHeight
        cursorShape: root.movingRegion ? Qt.ClosedHandCursor : (insideSelection ? Qt.SizeAllCursor : Qt.CrossCursor)
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true

        // Controls
        onPressed: (mouse) => {
            if (root.hasSelection
                && mouse.x >= root.regionX && mouse.x <= root.regionX + root.regionWidth
                && mouse.y >= root.regionY && mouse.y <= root.regionY + root.regionHeight) {
                root.movingRegion = true;
                root.moveOffsetX = mouse.x - root.regionX;
                root.moveOffsetY = mouse.y - root.regionY;
                root.savedWidth = root.regionWidth;
                root.savedHeight = root.regionHeight;
                return;
            }
            root.hasSelection = false;
            root.movingRegion = false;
            root.dragStartX = mouse.x;
            root.dragStartY = mouse.y;
            root.draggingX = mouse.x;
            root.draggingY = mouse.y;
            root.dragging = true;
            root.mouseButton = mouse.button;
        }
        onReleased: (mouse) => {
            if (root.movingRegion) {
                root.movingRegion = false;
                return;
            }
            root.dragging = false;
            // Detect if it was a click -> Try to select targeted region
            if (root.draggingX === root.dragStartX && root.draggingY === root.dragStartY) {
                if (root.targetedRegionValid()) {
                    root.setRegionToTargeted();
                    root.hasSelection = true;
                }
                return;
            }
            // Circle dragging?
            if (root.selectionMode === RegionSelection.SelectionMode.Circle) {
                const padding = Config.options.regionSelector.circle.padding + Config.options.regionSelector.circle.strokeWidth / 2;
                const dragPoints = (root.points.length > 0) ? root.points : [{ x: mouseArea.mouseX, y: mouseArea.mouseY }];
                const maxX = Math.max(...dragPoints.map(p => p.x));
                const minX = Math.min(...dragPoints.map(p => p.x));
                const maxY = Math.max(...dragPoints.map(p => p.y));
                const minY = Math.min(...dragPoints.map(p => p.y));
                root.regionX = minX - padding;
                root.regionY = minY - padding;
                root.regionWidth = maxX - minX + padding * 2;
                root.regionHeight = maxY - minY + padding * 2;
            }
            if (root.regionWidth > 4 && root.regionHeight > 4) {
                root.hasSelection = true;
                if (root.action === RegionSelection.SnipAction.Search) {
                    root.snip();
                }
            }
        }
        onPositionChanged: (mouse) => {
            if (root.movingRegion) {
                const nx = Math.max(0, Math.min(mouse.x - root.moveOffsetX, root.screen.width - root.savedWidth));
                const ny = Math.max(0, Math.min(mouse.y - root.moveOffsetY, root.screen.height - root.savedHeight));
                root.dragStartX = nx;
                root.dragStartY = ny;
                root.draggingX = nx + root.savedWidth;
                root.draggingY = ny + root.savedHeight;
                return;
            }
            root.updateTargetedRegion(mouse.x, mouse.y);
            if (!root.dragging) return;
            root.draggingX = mouse.x;
            root.draggingY = mouse.y;
            root.dragDiffX = mouse.x - root.dragStartX;
            root.dragDiffY = mouse.y - root.dragStartY;
            root.points.push({ x: mouse.x, y: mouse.y });
        }

        // Confirmation Toolbar for selected region (Capture / Redo / Cancel)
        Rectangle {
            id: confirmBar
            z: 10000
            visible: root.phase === RegionSelection.Phase.Select && root.hasSelection && !root.dragging && !root.movingRegion && root.regionWidth > 8
            implicitWidth: confirmRow.implicitWidth + 20
            implicitHeight: 44
            radius: 22
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

            x: Math.max(12, Math.min(root.regionX + (root.regionWidth - width) / 2, root.screen.width - width - 12))
            y: (root.regionY + root.regionHeight + height + 14 < root.screen.height)
                ? (root.regionY + root.regionHeight + 10)
                : Math.max(12, root.regionY - height - 10)

            RowLayout {
                id: confirmRow
                anchors.centerIn: parent
                spacing: 8

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: `${Math.round(root.regionWidth)}×${Math.round(root.regionHeight)}`
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    Layout.leftMargin: 4
                }

                RippleButtonWithIcon {
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 30
                    buttonRadius: 15
                    materialIcon: "refresh"
                    mainText: Translation.tr("Redo")
                    onClicked: {
                        root.hasSelection = false;
                        root.dragStartX = 0; root.dragStartY = 0;
                        root.draggingX = 0; root.draggingY = 0;
                    }
                }

                RippleButtonWithIcon {
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 30
                    buttonRadius: 15
                    materialIcon: "close"
                    mainText: Translation.tr("Cancel")
                    onClicked: root.dismiss()
                }

                RippleButtonWithIcon {
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 30
                    buttonRadius: 15
                    materialIcon: "check"
                    mainText: Translation.tr("Capture")
                    colBackground: Appearance.colors.colPrimary
                    onClicked: root.snip()
                }
            }
        }
        
        Loader {
            z: 2
            anchors.fill: parent
            active: root.selectionMode === RegionSelection.SelectionMode.RectCorners
            sourceComponent: RectCornersSelectionDetails {
                regionX: root.regionX
                regionY: root.regionY
                regionWidth: root.regionWidth
                regionHeight: root.regionHeight
                mouseX: mouseArea.mouseX
                mouseY: mouseArea.mouseY
                color: root.selectionBorderColor
                overlayColor: root.overlayColor
                breathingBorderOnly: root.phase === RegionSelection.Phase.Post
            }
        }

        Loader {
            z: 2
            anchors.fill: parent
            active: root.selectionMode === RegionSelection.SelectionMode.Circle
            sourceComponent: CircleSelectionDetails {
                color: root.selectionBorderColor
                overlayColor: root.overlayColor
                points: root.points
            }
        }

        // The thing to the bottom-right with an icon
        CursorGuide {
            z: 9999
            visible: root.phase === RegionSelection.Phase.Select && (mouseArea.containsMouse || root.dragging) && root.captureTarget === 0
            x: root.dragging ? root.regionX + root.regionWidth : mouseArea.mouseX
            y: root.dragging ? root.regionY + root.regionHeight : mouseArea.mouseY
            action: root.action
            selectionMode: root.selectionMode
        }

        // Window regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableWindowRegions) {
                        return root.windowRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 2
                required property var modelData
                clientDimensions: modelData
                showIcon: true
                targeted: !root.draggedAway && //
                    (root.targetedRegionX === modelData.at[0]  //
                    && root.targetedRegionY === modelData.at[1] //
                    && root.targetedRegionWidth === modelData.size[0] //
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: (!root.draggedAway && targeted) ? root.targetRegionOpacity : 0
                borderColor: root.windowBorderColor
                fillColor: targeted ? root.windowFillColor : "transparent"
                text: `${modelData.class}`
                radius: Appearance.rounding.windowRounding
            }
        }

        // Layer regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableLayerRegions) {
                        return root.layerRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 3
                required property var modelData
                clientDimensions: modelData
                targeted: !root.draggedAway &&
                    (root.targetedRegionX === modelData.at[0] 
                    && root.targetedRegionY === modelData.at[1]
                    && root.targetedRegionWidth === modelData.size[0]
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: (!root.draggedAway && targeted) ? root.targetRegionOpacity : 0
                borderColor: root.windowBorderColor
                fillColor: targeted ? root.windowFillColor : "transparent"
                text: `${modelData.namespace}`
                radius: Appearance.rounding.windowRounding
            }
        }

        // Content regions
        Repeater {
            model: ScriptModel {
                values: {
                    if (root.phase === RegionSelection.Phase.Select && root.enableContentRegions) {
                        return root.imageRegions
                    } else {
                        return []
                    }
                }
            }
            delegate: TargetRegion {
                z: 4
                required property var modelData
                clientDimensions: modelData
                targeted: !root.draggedAway &&
                    (root.targetedRegionX === modelData.at[0] 
                    && root.targetedRegionY === modelData.at[1]
                    && root.targetedRegionWidth === modelData.size[0]
                    && root.targetedRegionHeight === modelData.size[1])

                opacity: root.draggedAway ? 0 : root.contentRegionOpacity
                borderColor: root.imageBorderColor
                fillColor: targeted ? root.imageFillColor : "transparent"
                text: Translation.tr("Content region")
            }
        }

        // Controls
        Row {
            id: regionSelectionControls
            z: 10
            visible: root.phase === RegionSelection.Phase.Select
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: -60
            }
            scale: 0.94
            opacity: 0
            Connections {
                target: root
                function onVisibleChanged() {
                    if (!visible) return;
                    regionSelectionControls.anchors.bottomMargin = 20;
                    regionSelectionControls.scale = 1.0;
                    regionSelectionControls.opacity = 1;
                }
            }
            Behavior on opacity {
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
            Behavior on anchors.bottomMargin {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
            spacing: 8

            OptionsToolbar {
                Synchronizer on action {
                    property alias source: root.action
                }
                Synchronizer on selectionMode {
                    property alias source: root.selectionMode
                }
                Synchronizer on captureTarget {
                    property alias source: root.captureTarget
                }
                Synchronizer on isVideo {
                    property alias source: root.isVideo
                }
                Synchronizer on soundEnabled {
                    property alias source: root.soundEnabled
                }
                Synchronizer on lensEnabled {
                    property alias source: root.lensEnabled
                }
                Synchronizer on ocrEnabled {
                    property alias source: root.ocrEnabled
                }
                onCaptureRequested: root.captureCurrentTarget()
                onDismiss: root.dismiss();
            }
            ToolbarPairedFab {
                anchors.verticalCenter: parent.verticalCenter
                iconText: "close"
                onClicked: root.dismiss();
                StyledToolTip {
                    text: Translation.tr("Close")
                }
            }
        }
        
    }
}
