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
    property bool requestDockShow: previewPopup.show || contextMenuPopup.show || isDragging

    signal openCustomizerRequested()

    function openContextMenu(button) {
        if (!button || !button.appToplevel || button.appToplevel.appId === "SEPARATOR") return;
        previewPopup.show = false;
        contextMenuPopup.targetButton = button;
        contextMenuPopup.targetAppId = button.appToplevel.appId;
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
        spacing: 2
        orientation: ListView.Horizontal
        interactive: false
        anchors {
            top: parent.top
            bottom: parent.bottom
        }
        implicitWidth: contentWidth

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
        id: contextMenuPopup
        property bool show: false
        property Item targetButton: null
        property string targetAppId: ""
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
                        text: contextMenuPopup.targetEntry?.name || contextMenuPopup.targetAppId
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }

                    // Launch new window
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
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

                    // Pin / Unpin
                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.small
                        onClicked: {
                            TaskbarApps.togglePin(contextMenuPopup.targetAppId);
                            contextMenuPopup.show = false;
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            MaterialSymbol {
                                text: contextMenuPopup.isPinned ? "keep_off" : "keep"
                                iconSize: 16
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: contextMenuPopup.isPinned ? "Remove from Dash" : "Pin to Dash"
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnLayer0
                            }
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
                            StyledText { Layout.fillWidth: true; text: "Customize Dash..."; font.pixelSize: Appearance.font.pixelSize.small; color: Appearance.colors.colOnLayer0 }
                        }
                    }
                }
            }
        }
    }
}
