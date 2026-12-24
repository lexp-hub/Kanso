pragma ComponentBehavior: Bound
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item {
    id: root
    property real maxWindowPreviewHeight: 200
    property real maxWindowPreviewWidth: 300
    property real windowControlsHeight: 30
    property real buttonPadding: 5

    property Item lastHoveredButton: null
    property bool buttonHovered: false
    property bool isDragging: false
    property real hoverX: -1
    property Item dropTargetButton: null
    property Item pendingDropTarget: null
    property bool requestDockShow: previewPopup.show || contextMenuPopup.show || folderPopup.show || isDragging

    signal openCustomizerRequested()

    Timer {
        id: dropHoverTimer
        interval: 220
        onTriggered: {
            if (root.isDragging && root.pendingDropTarget) {
                root.dropTargetButton = root.pendingDropTarget;
            }
        }
    }

    function updateDropTarget(draggedBtn, pointerSceneX) {
        if (!draggedBtn || draggedBtn.isFolder) {
            pendingDropTarget = null;
            dropTargetButton = null;
            dropHoverTimer.stop();
            return;
        }
        let hit = null;
        const children = listView.contentItem ? listView.contentItem.children : [];
        for (let i = 0; i < children.length; i++) {
            const child = children[i];
            if (!child || child === draggedBtn || child.isSeparator === true || !child.appToplevel) continue;
            const leftX = child.mapToItem(root, 0, 0).x;
            const center = leftX + child.width / 2;
            if (Math.abs(pointerSceneX - center) <= Math.max(14, child.width * 0.42)) {
                hit = child;
                break;
            }
        }
        if (hit !== pendingDropTarget) {
            pendingDropTarget = hit;
            dropTargetButton = null;
            if (hit) {
                dropHoverTimer.restart();
            } else {
                dropHoverTimer.stop();
            }
        }
    }

    function commitDrop(draggedAppId) {
        dropHoverTimer.stop();
        const target = root.dropTargetButton;
        root.dropTargetButton = null;
        root.pendingDropTarget = null;
        if (!target || !target.appToplevel || !draggedAppId) return false;
        if (target.isFolder) {
            TaskbarApps.addAppToFolder(draggedAppId, target.appToplevel.launchId);
        } else {
            TaskbarApps.createFolderFromDrop(target.appToplevel.launchId, draggedAppId);
        }
        return true;
    }

    function openFolderPopup(button) {
        if (!button || !button.appToplevel || !button.appToplevel.isFolder) return;
        previewPopup.show = false;
        contextMenuPopup.show = false;
        if (folderPopup.show && folderPopup.folderId === button.appToplevel.launchId) {
            folderPopup.show = false;
            return;
        }
        folderPopup.folderId = button.appToplevel.launchId;
        folderPopup.folderName = button.appToplevel.folderName || "Folder";
        folderPopup.folderApps = button.appToplevel.folderApps || [];
        folderPopup.cachedCenterX = popupCenterXForButton(button);
        folderPopup.show = true;
    }

    function openContextMenu(button) {
        if (!button || !button.appToplevel || button.appToplevel.appId === "SEPARATOR") return;
        previewPopup.show = false;
        folderPopup.show = false;
        contextMenuPopup.targetButton = button;
        contextMenuPopup.targetAppId = button.appToplevel.launchId || button.appToplevel.appId;
        contextMenuPopup.targetIsFolder = button.appToplevel.isFolder === true;
        contextMenuPopup.targetFolderName = button.appToplevel.folderName || "";
        contextMenuPopup.targetEntry = button.desktopEntry;
        contextMenuPopup.targetToplevels = button.appToplevel.toplevels;
        contextMenuPopup.cachedCenterX = popupCenterXForButton(button);
        contextMenuPopup.show = true;
    }

    Layout.fillHeight: true
    Layout.topMargin: Appearance.sizes.hyprlandGapsOut
    implicitWidth: listView.implicitWidth

    function popupCenterXForButton(button) {
        if (!button || !root.QsWindow)
            return 0;
        return root.QsWindow.mapFromItem(button, button.width / 2, 0).x;
    }

    StyledListView {
        id: listView
        spacing: 6
        orientation: ListView.Horizontal
        interactive: false
        anchors {
            top: parent.top
            bottom: parent.bottom
        }
        implicitWidth: contentWidth

        HoverHandler {
            onPointChanged: root.hoverX = point.position.x
            onHoveredChanged: if (!hovered) root.hoverX = -1
        }

        Behavior on implicitWidth {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        model: ScriptModel {
            objectProp: "appId"
            values: TaskbarApps.apps
        }
        delegate: DockAppButton {
            required property var modelData
            appToplevel: modelData
            appListRoot: root

            topInset: Appearance.sizes.hyprlandGapsOut + root.buttonPadding
            bottomInset: Appearance.sizes.hyprlandGapsOut + root.buttonPadding
        }
    }

    PopupWindow {
        id: previewPopup
        property var appTopLevel: root.lastHoveredButton?.appToplevel

        property bool shouldShow: !root.isDragging && !contextMenuPopup.show && (popupMouseArea.containsMouse || root.buttonHovered) && appTopLevel && appTopLevel.toplevels && appTopLevel.toplevels.length > 0

        property bool show: false
        property real cachedCenterX: 0

        Connections {
            target: root
            function onLastHoveredButtonChanged() {
                if (root.lastHoveredButton && root.QsWindow)
                    previewPopup.cachedCenterX = root.popupCenterXForButton(root.lastHoveredButton);
            }
            function onButtonHoveredChanged() {
                if (root.buttonHovered && root.lastHoveredButton && root.QsWindow)
                    previewPopup.cachedCenterX = root.popupCenterXForButton(root.lastHoveredButton);
                updateTimer.restart();
            }
        }

        onShouldShowChanged: {
            updateTimer.restart();
        }

        Timer {
            id: updateTimer
            interval: 100
            onTriggered: {
                previewPopup.show = previewPopup.shouldShow;
            }
        }

        anchor {
            window: root.QsWindow.window
            adjustment: PopupAdjustment.None
            gravity: Edges.Top | Edges.Right
            edges: Edges.Top | Edges.Left
        }

        visible: popupBackground.opacity > 0
        color: "transparent"
        implicitWidth: root.QsWindow.window?.width ?? 1
        implicitHeight: popupMouseArea.implicitHeight + root.windowControlsHeight + Appearance.sizes.elevationMargin * 2

        MouseArea {
            id: popupMouseArea
            anchors.bottom: parent.bottom
            implicitWidth: popupBackground.implicitWidth + Appearance.sizes.elevationMargin * 2
            implicitHeight: root.maxWindowPreviewHeight + root.windowControlsHeight + Appearance.sizes.elevationMargin * 2
            hoverEnabled: true
            x: previewPopup.cachedCenterX - width / 2

            StyledRectangularShadow {
                target: popupBackground
                opacity: previewPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Rectangle {
                id: popupBackground
                property real padding: 5
                opacity: previewPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                clip: true
                color: Appearance.m3colors.m3surfaceContainer
                radius: Appearance.rounding.normal
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Appearance.sizes.elevationMargin
                anchors.horizontalCenter: parent.horizontalCenter
                implicitHeight: previewRowLayout.implicitHeight + padding * 2
                implicitWidth: previewRowLayout.implicitWidth + padding * 2
                Behavior on implicitWidth {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                Behavior on implicitHeight {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                RowLayout {
                    id: previewRowLayout
                    anchors.centerIn: parent
                    Repeater {
                        model: ScriptModel {
                            values: previewPopup.appTopLevel?.toplevels ?? []
                        }
                        RippleButton {
                            id: windowButton
                            Layout.fillHeight: true
                            required property var modelData
                            padding: 0
                            middleClickAction: () => {
                                windowButton.modelData?.close();
                            }
                            onClicked: {
                                windowButton.modelData?.activate();
                            }
                            contentItem: ColumnLayout {
                                implicitWidth: screencopyView.implicitWidth
                                implicitHeight: screencopyView.implicitHeight

                                ButtonGroup {
                                    contentWidth: parent.width - anchors.margins * 2
                                    StyledText {
                                        Layout.margins: 5
                                        Layout.fillWidth: true
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        text: windowButton.modelData?.title
                                        elide: Text.ElideRight
                                        color: Appearance.m3colors.m3onSurface
                                    }
                                    GroupButton {
                                        id: closeButton
                                        colBackground: ColorUtils.transparentize(Appearance.colors.colSurfaceContainer)
                                        baseWidth: root.windowControlsHeight
                                        baseHeight: root.windowControlsHeight
                                        buttonRadius: Appearance.rounding.full
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            horizontalAlignment: Text.AlignHCenter
                                            text: "close"
                                            iconSize: Appearance.font.pixelSize.normal
                                            color: Appearance.m3colors.m3onSurface
                                        }
                                        onClicked: {
                                            windowButton.modelData?.close();
                                        }
                                    }
                                }
                                Item {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    implicitHeight: screencopyView.height
                                    implicitWidth: screencopyView.width
                                    ScreencopyView {
                                        id: screencopyView
                                        anchors.centerIn: parent
                                        captureSource: windowButton.modelData
                                        live: true
                                        paintCursor: true
                                        constraintSize: Qt.size(root.maxWindowPreviewWidth, root.maxWindowPreviewHeight)
                                        layer.enabled: true
                                        layer.effect: OpacityMask {
                                            maskSource: Rectangle {
                                                width: screencopyView.width
                                                height: screencopyView.height
                                                radius: Appearance.rounding.small
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    PopupWindow {
        id: folderPopup
        property bool show: false
        property string folderId: ""
        property string folderName: ""
        property list<string> folderApps: []
        property real cachedCenterX: 0

        Connections {
            target: Config.options?.dock ?? null
            function onFoldersChanged() {
                if (folderPopup.show && folderPopup.folderId) {
                    const updated = TaskbarApps.getFolder(folderPopup.folderId);
                    if (updated) {
                        folderPopup.folderName = updated.name || "Folder";
                        folderPopup.folderApps = updated.apps || [];
                    } else {
                        folderPopup.show = false;
                    }
                }
            }
        }

        anchor {
            window: root.QsWindow.window
            adjustment: PopupAdjustment.Slide
            gravity: Edges.Top | Edges.Right
            edges: Edges.Top | Edges.Left
        }

        visible: folderBg.opacity > 0
        color: "transparent"
        implicitWidth: root.QsWindow.window?.width ?? 1
        implicitHeight: folderBg.implicitHeight + Appearance.sizes.elevationMargin * 2

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: folderPopup.show = false

            StyledRectangularShadow {
                target: folderBg
                opacity: folderPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Rectangle {
                id: folderBg
                opacity: folderPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                x: Math.max(8, Math.min(parent.width - width - 8, folderPopup.cachedCenterX - width / 2))
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Appearance.sizes.elevationMargin
                width: Math.max(220, folderGrid.implicitWidth + 24)
                implicitHeight: folderCol.implicitHeight + 20
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                radius: Appearance.rounding.large

                MouseArea {
                    anchors.fill: parent
                    onClicked: {}
                }

                ColumnLayout {
                    id: folderCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 12
                    }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        MaterialSymbol {
                            text: "folder"
                            iconSize: 16
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: folderPopup.folderName
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                        }
                        RippleButton {
                            implicitWidth: 24
                            implicitHeight: 24
                            buttonRadius: Appearance.rounding.full
                            onClicked: folderPopup.show = false
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 15
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    GridLayout {
                        id: folderGrid
                        columns: Math.min(4, Math.max(2, folderPopup.folderApps.length))
                        rowSpacing: 8
                        columnSpacing: 8
                        Layout.alignment: Qt.AlignHCenter

                        Repeater {
                            model: folderPopup.folderApps
                            delegate: RippleButton {
                                id: folderAppBtn
                                required property string modelData
                                readonly property var entry: DesktopEntries.heuristicLookup(modelData)
                                implicitWidth: 74
                                implicitHeight: 74
                                buttonRadius: Appearance.rounding.normal
                                onClicked: {
                                    if (entry) {
                                        entry.execute();
                                    } else {
                                        Quickshell.execDetached(["gtk-launch", modelData]);
                                    }
                                    folderPopup.show = false;
                                }
                                altAction: () => {
                                    TaskbarApps.removeAppFromFolder(modelData, folderPopup.folderId);
                                }
                                contentItem: ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    IconImage {
                                        Layout.alignment: Qt.AlignHCenter
                                        source: Quickshell.iconPath(folderAppBtn.entry?.icon || AppSearch.guessIcon(folderAppBtn.modelData), "application-x-executable")
                                        implicitSize: 34
                                    }
                                    StyledText {
                                        Layout.maximumWidth: 66
                                        Layout.alignment: Qt.AlignHCenter
                                        horizontalAlignment: Text.AlignHCenter
                                        text: folderAppBtn.entry?.name || folderAppBtn.modelData
                                        elide: Text.ElideRight
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    PopupWindow {
        id: contextMenuPopup
        property bool show: false
        property Item targetButton: null
        property string targetAppId: ""
        property bool targetIsFolder: false
        property string targetFolderName: ""
        property var targetEntry: null
        property var targetToplevels: []
        property real cachedCenterX: 0

        readonly property bool isPinned: TaskbarApps.isPinned(targetAppId)
        readonly property bool canMoveLeft: TaskbarApps.canMoveLeft(targetAppId)
        readonly property bool canMoveRight: TaskbarApps.canMoveRight(targetAppId)

        anchor {
            window: root.QsWindow.window
            adjustment: PopupAdjustment.Slide
            gravity: Edges.Top | Edges.Right
            edges: Edges.Top | Edges.Left
        }

        visible: menuBg.opacity > 0
        color: "transparent"
        implicitWidth: root.QsWindow.window?.width ?? 1
        implicitHeight: menuBg.implicitHeight + Appearance.sizes.elevationMargin * 2

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: contextMenuPopup.show = false

            StyledRectangularShadow {
                target: menuBg
                opacity: contextMenuPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Rectangle {
                id: menuBg
                opacity: contextMenuPopup.show ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                x: Math.max(8, Math.min(parent.width - width - 8, contextMenuPopup.cachedCenterX - width / 2))
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Appearance.sizes.elevationMargin
                width: 220
                implicitHeight: menuCol.implicitHeight + 12
                color: Appearance.colors.colLayer0
                border.width: 1
                border.color: Appearance.colors.colLayer0Border
                radius: Appearance.rounding.normal

                // Prevent clicks inside menu from hitting backdrop
                MouseArea {
                    anchors.fill: parent
                    onClicked: {}
                }

                ColumnLayout {
                    id: menuCol
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 6
                    }
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        Layout.topMargin: 2
                        Layout.bottomMargin: 4
                        text: contextMenuPopup.targetIsFolder ? ("Folder: " + contextMenuPopup.targetFolderName) : (contextMenuPopup.targetEntry?.name || contextMenuPopup.targetAppId)
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }

                    // Launch new window
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: !contextMenuPopup.targetIsFolder
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            const targetId = contextMenuPopup.targetEntry?.id ?? contextMenuPopup.targetAppId;
                            Quickshell.execDetached(["gtk-launch", targetId]);
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "open_in_new"; iconSize: 16; color: Appearance.colors.colOnLayer0 }
                            StyledText { Layout.fillWidth: true; text: "New Window"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    // Move Left
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: contextMenuPopup.isPinned
                        enabled: contextMenuPopup.canMoveLeft
                        opacity: enabled ? 1 : 0.4
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            TaskbarApps.moveLeft(contextMenuPopup.targetAppId);
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "arrow_back"; iconSize: 16; color: Appearance.colors.colOnLayer0 }
                            StyledText { Layout.fillWidth: true; text: "Move Left"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    // Move Right
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: contextMenuPopup.isPinned
                        enabled: contextMenuPopup.canMoveRight
                        opacity: enabled ? 1 : 0.4
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            TaskbarApps.moveRight(contextMenuPopup.targetAppId);
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "arrow_forward"; iconSize: 16; color: Appearance.colors.colOnLayer0 }
                            StyledText { Layout.fillWidth: true; text: "Move Right"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    // Pin / Unpin or Delete Folder
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            if (contextMenuPopup.targetIsFolder) {
                                TaskbarApps.deleteFolder(contextMenuPopup.targetAppId);
                            } else {
                                TaskbarApps.togglePin(contextMenuPopup.targetAppId);
                            }
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol {
                                text: contextMenuPopup.targetIsFolder ? "folder_delete" : (contextMenuPopup.isPinned ? "keep_off" : "keep")
                                iconSize: 16
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: contextMenuPopup.targetIsFolder ? "Remove Folder" : (contextMenuPopup.isPinned ? "Remove from Dash" : "Pin to Dash")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnLayer0
                            }
                        }
                    }

                    // Move to existing folder (for non-folder apps)
                    Repeater {
                        model: !contextMenuPopup.targetIsFolder ? (Config.options?.dock.folders ?? []) : []
                        delegate: RippleButton {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.small
                            onClicked: {
                                TaskbarApps.addAppToFolder(contextMenuPopup.targetAppId, "folder:" + modelData.id);
                                contextMenuPopup.show = false;
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                MaterialSymbol { text: "drive_file_move"; iconSize: 15; color: Appearance.colors.colPrimary }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "Move to " + (modelData.name || "Folder")
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer0
                                }
                            }
                        }
                    }

                    // Create new folder with this app
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: !contextMenuPopup.targetIsFolder
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            const appName = contextMenuPopup.targetEntry?.name || "Apps";
                            TaskbarApps.createFolder(appName, [contextMenuPopup.targetAppId]);
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "create_new_folder"; iconSize: 16; color: Appearance.colors.colPrimary }
                            StyledText { Layout.fillWidth: true; text: "New Folder with App"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    // Minimize open window(s)
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: (contextMenuPopup.targetToplevels?.length ?? 0) > 0
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            const list = contextMenuPopup.targetToplevels ?? [];
                            if (list.length > 0) {
                                list[0]?.activate();
                                Quickshell.execDetached(["sh", "-c", "sleep 0.05 && kanso-tiler minimize"]);
                            }
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "minimize"; iconSize: 16; color: Appearance.colors.colOnLayer0 }
                            StyledText { Layout.fillWidth: true; text: "Minimize"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    // Close open windows
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        visible: (contextMenuPopup.targetToplevels?.length ?? 0) > 0
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            for (const t of (contextMenuPopup.targetToplevels ?? [])) {
                                t?.close();
                            }
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "close"; iconSize: 16; color: Appearance.colors.colOnLayer0 }
                            StyledText { Layout.fillWidth: true; text: "Close Window(s)"; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: Appearance.colors.colLayer0Border
                        Layout.topMargin: 2
                        Layout.bottomMargin: 2
                    }

                    // Customize Dash
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            contextMenuPopup.show = false;
                            root.openCustomizerRequested();
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol { text: "tune"; iconSize: 16; color: Appearance.colors.colPrimary }
                            StyledText { Layout.fillWidth: true; text: "Dash Settings..."; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }
                }
            }
        }
    }
}
