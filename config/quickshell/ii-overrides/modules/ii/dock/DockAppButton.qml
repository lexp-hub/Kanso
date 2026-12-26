import qs.services
import qs.modules.common
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Hyprland

DockButton {
    id: root
    property var appToplevel
    property var appListRoot
    property int lastFocused: -1
    property real iconSize: 35
    property real countDotWidth: 10
    property real countDotHeight: 4
    property bool appIsActive: appToplevel.toplevels.find(t => (t.activated == true)) !== undefined

    readonly property bool isSeparator: appToplevel.appId === "SEPARATOR"
    readonly property bool isFolder: appToplevel?.isFolder === true
    property var desktopEntry: isFolder ? null : DesktopEntries.heuristicLookup(appToplevel.appId)
    enabled: !isSeparator
    implicitWidth: isSeparator ? 1 : implicitHeight - topInset - bottomInset

    Connections {
        target: DesktopEntries

        function onApplicationsChanged() {
            root.desktopEntry = DesktopEntries.heuristicLookup(appToplevel.appId);
        }
    }

    Loader {
        active: isSeparator
        anchors {
            fill: parent
            topMargin: dockVisualBackground.margin + dockRow.padding + Appearance.rounding.normal
            bottomMargin: dockVisualBackground.margin + dockRow.padding + Appearance.rounding.normal
        }
        sourceComponent: DockSeparator {}
    }

    property real dragOffset: 0
    transform: Translate { x: root.dragOffset }

    Loader {
        anchors.fill: parent
        z: 999
        active: !isSeparator
        sourceComponent: MouseArea {
            id: dragMouseArea
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            property real startSceneX: 0
            property bool wasDragged: false

            onEntered: {
                if (appToplevel.toplevels.length > 0 && !appListRoot.isDragging) {
                    appListRoot.lastHoveredButton = root
                    appListRoot.buttonHovered = true
                    lastFocused = appToplevel.toplevels.length - 1
                }
            }
            onExited: {
                if (appListRoot.lastHoveredButton === root) {
                    appListRoot.buttonHovered = false
                }
            }
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    appListRoot.openContextMenu(root);
                    return;
                }
                if (mouse.button === Qt.LeftButton && appToplevel.pinned) {
                    startSceneX = mapToItem(appListRoot, mouse.x, 0).x;
                    wasDragged = false;
                    root.dragOffset = 0;
                }
            }
            onPositionChanged: mouse => {
                if ((mouse.buttons & Qt.LeftButton) && appToplevel.pinned) {
                    const currentSceneX = mapToItem(appListRoot, mouse.x, 0).x;
                    const dx = currentSceneX - startSceneX;
                    if (!wasDragged && Math.abs(dx) > 6) {
                        wasDragged = true;
                        appListRoot.isDragging = true;
                        root.z = 100;
                        root.scale = 1.12;
                    }
                    if (wasDragged) {
                        appListRoot.updateDropTarget(root, currentSceneX);
                        const step = Math.max(36, root.width + 2);
                        root.dragOffset = Math.max(-step, Math.min(step, dx));
                        const moveId = appToplevel.launchId ?? appToplevel.appId;
                        if (!appListRoot.dropTargetButton) {
                            if (dx > step * 0.5 && TaskbarApps.canMoveRight(moveId)) {
                                TaskbarApps.moveRight(moveId);
                                startSceneX += step;
                                root.dragOffset = currentSceneX - startSceneX;
                            } else if (dx < -step * 0.5 && TaskbarApps.canMoveLeft(moveId)) {
                                TaskbarApps.moveLeft(moveId);
                                startSceneX -= step;
                                root.dragOffset = currentSceneX - startSceneX;
                            }
                        }
                    }
                }
            }
            onReleased: mouse => {
                const didDrag = wasDragged;
                wasDragged = false;
                appListRoot.isDragging = false;
                root.dragOffset = 0;
                root.z = 0;
                root.scale = 1.0;

                if (didDrag) {
                    appListRoot.commitDrop(appToplevel.launchId ?? appToplevel.appId);
                    return;
                }
                if (mouse.button === Qt.RightButton) return;
                if (mouse.button === Qt.MiddleButton) {
                    if (root.isFolder) {
                        appListRoot.openFolderPopup(root);
                        return;
                    }
                    const targetId = root.desktopEntry?.id ?? appToplevel.launchId ?? appToplevel.appId;
                    Quickshell.execDetached(["gtk-launch", targetId]);
                    return;
                }
                if (mouse.button === Qt.LeftButton && containsMouse) {
                    if (root.isFolder) {
                        appListRoot.openFolderPopup(root);
                        return;
                    }
                    if (appToplevel.toplevels.length === 0) {
                        const targetId = root.desktopEntry?.id ?? appToplevel.launchId ?? appToplevel.appId;
                        Quickshell.execDetached(["gtk-launch", targetId]);
                        return;
                    }
                    // Check if any window of this app is currently minimized to special:minimized
                    const minimizedWins = (HyprlandData.windowList ?? []).filter(w =>
                        w.workspace?.name === "special:minimized" &&
                        ((w.class ?? "").toLowerCase() === appToplevel.appId.toLowerCase() ||
                         (w.initialClass ?? "").toLowerCase() === appToplevel.appId.toLowerCase())
                    );
                    if (minimizedWins.length > 0) {
                        const activeWs = Hyprland.focusedMonitor?.activeWorkspace?.id ?? 1;
                        const addr = minimizedWins[0].address;
                        Quickshell.execDetached(["sh", "-c",
                            "hyprctl dispatch 'hl.dsp.window.move({ workspace = \"" + activeWs + "\", window = \"address:" + addr + "\" })' && " +
                            "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + addr + "\" })' && " +
                            "hyprctl dispatch 'hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + addr + "\" })' && " +
                            "hyprctl dispatch 'hl.dsp.window.bring_to_top()'"
                        ]);
                        return;
                    }
                    lastFocused = (lastFocused + 1) % appToplevel.toplevels.length;
                    const tl = appToplevel.toplevels[lastFocused];
                    const rawAddr = tl?.HyprlandToplevel?.address;
                    tl.activate();
                    if (rawAddr) {
                        const fullAddr = String(rawAddr).startsWith("0x") ? rawAddr : ("0x" + rawAddr);
                        Quickshell.execDetached(["sh", "-c",
                            "hyprctl dispatch 'hl.dsp.focus({ window = \"address:" + fullAddr + "\" })' && " +
                            "hyprctl dispatch 'hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + fullAddr + "\" })' && " +
                            "hyprctl dispatch 'hl.dsp.window.bring_to_top()'"
                        ]);
                    }
                }
            }
            onCanceled: {
                wasDragged = false;
                appListRoot.isDragging = false;
                root.dragOffset = 0;
                root.z = 0;
                root.scale = 1.0;
            }
        }
    }

    onClicked: {
        if (appToplevel.toplevels.length === 0) {
            const targetId = root.desktopEntry?.id ?? appToplevel.appId; Quickshell.execDetached(["gtk-launch", targetId]);
            return;
        }
        lastFocused = (lastFocused + 1) % appToplevel.toplevels.length
        appToplevel.toplevels[lastFocused].activate()
    }

    middleClickAction: () => {
        const targetId = root.desktopEntry?.id ?? appToplevel.appId; Quickshell.execDetached(["gtk-launch", targetId]);
    }

    altAction: () => {
        appListRoot.openContextMenu(root);
    }

    contentItem: Loader {
        active: !isSeparator
        sourceComponent: Item {
            anchors.centerIn: parent

            Rectangle {
                visible: !root.isSeparator && appListRoot.dropTargetButton === root
                anchors.fill: parent
                anchors.margins: 2
                radius: Appearance.rounding.normal
                color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82)
                border.width: 2
                border.color: Appearance.colors.colPrimary
            }

            Loader {
                id: iconImageLoader
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                active: !root.isSeparator && !root.isFolder
                visible: active
                sourceComponent: IconImage {
                    source: Quickshell.iconPath(root.desktopEntry?.icon || AppSearch.guessIcon(appToplevel.appId), "application-x-executable")
                    implicitSize: root.iconSize
                }
            }

            Loader {
                id: folderIconLoader
                anchors.centerIn: parent
                active: !root.isSeparator && root.isFolder
                visible: active
                sourceComponent: Rectangle {
                    width: root.iconSize
                    height: root.iconSize
                    radius: Appearance.rounding.small
                    color: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.25)
                    border.width: 1
                    border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.18)

                    Grid {
                        anchors.centerIn: parent
                        columns: 2
                        rows: 2
                        spacing: 2
                        Repeater {
                            model: (appToplevel.folderApps ?? []).slice(0, 4)
                            delegate: IconImage {
                                required property string modelData
                                readonly property var entry: DesktopEntries.heuristicLookup(modelData)
                                source: Quickshell.iconPath(entry?.icon || AppSearch.guessIcon(modelData), "application-x-executable")
                                implicitSize: Math.floor((root.iconSize - 10) / 2)
                            }
                        }
                    }
                }
            }

            Loader {
                active: Config.options.dock.monochromeIcons
                anchors.fill: iconImageLoader
                sourceComponent: Item {
                    Desaturate {
                        id: desaturatedIcon
                        visible: false // There's already color overlay
                        anchors.fill: parent
                        source: iconImageLoader
                        desaturation: 0.8
                    }
                    ColorOverlay {
                        anchors.fill: desaturatedIcon
                        source: desaturatedIcon
                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.9)
                    }
                }
            }

            RowLayout {
                spacing: 3
                anchors {
                    top: iconImageLoader.bottom
                    topMargin: 2
                    horizontalCenter: parent.horizontalCenter
                }
                Repeater {
                    model: Math.min(appToplevel.toplevels.length, 3)
                    delegate: Rectangle {
                        required property int index
                        radius: Appearance.rounding.full
                        implicitWidth: (appToplevel.toplevels.length <= 3) ? 
                            root.countDotWidth : root.countDotHeight // Circles when too many
                        implicitHeight: root.countDotHeight
                        color: appIsActive ? Appearance.colors.colPrimary : ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.4)
                    }
                }
            }
        }
    }
}
