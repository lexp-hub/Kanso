import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false
    property bool showWorkspaceMatrix: false
    property double lastSuperTapMs: 0

    PanelWindow {
        id: panelWindow
        readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
        property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
        visible: GlobalStates.overviewOpen

        WlrLayershell.namespace: "quickshell:overview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: GlobalStates.overviewOpen ? Qt.alpha("#0f1217", 0.30) : "transparent"

        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: GlobalStates.overviewOpen = false
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        margins {
            top: Appearance.sizes.barHeight
            bottom: (Config.options?.dock.enable ?? true)
                ? ((Config.options?.dock.height ?? 70) + Appearance.sizes.hyprlandGapsOut + 4)
                : 0
        }

        Connections {
            target: GlobalStates
            function onOverviewOpenChanged() {
                if (!GlobalStates.overviewOpen) {
                    overviewScope.dontAutoCancelSearch = false;
                    overviewScope.showWorkspaceMatrix = false;
                    LauncherSearch.query = "";
                    GlobalFocusGrab.dismiss();
                } else {
                    GlobalStates.clipboardOpen = false;
                    if (!overviewScope.dontAutoCancelSearch) {
                        LauncherSearch.query = "";
                    }
                    GlobalFocusGrab.addDismissable(panelWindow);
                    if (hubLoader.item) {
                        hubLoader.item.focusSearch();
                    }
                }
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                GlobalStates.overviewOpen = false;
            }
        }

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                if (overviewScope.showWorkspaceMatrix) {
                    overviewScope.showWorkspaceMatrix = false;
                } else {
                    GlobalStates.overviewOpen = false;
                }
                event.accepted = true;
            }
        }

        // Floating GNOME + Android Hybrid App & Windows Hub
        Loader {
            id: hubLoader
            anchors.centerIn: parent
            active: GlobalStates.overviewOpen && !overviewScope.showWorkspaceMatrix
            visible: active
            onLoaded: {
                if (GlobalStates.overviewOpen && item) {
                    item.focusSearch();
                }
            }
            sourceComponent: KansoAppHub {
                screen: panelWindow.screen
                onToggleWorkspaceMatrixRequested: overviewScope.showWorkspaceMatrix = true
            }
        }

        // Optional Full Multi-Workspace Drag & Drop Matrix (toggled via Grid button)
        ColumnLayout {
            visible: GlobalStates.overviewOpen && overviewScope.showWorkspaceMatrix
            anchors.centerIn: parent
            spacing: 12

            Loader {
                id: matrixLoader
                Layout.alignment: Qt.AlignHCenter
                active: GlobalStates.overviewOpen && overviewScope.showWorkspaceMatrix && (Config?.options.overview.enable ?? true)
                sourceComponent: OverviewWidget {
                    screen: panelWindow.screen
                }
            }

            RippleButton {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: backRow.implicitWidth + 28
                implicitHeight: 38
                buttonRadius: 19
                colBackground: Appearance.m3colors.m3surface
                colBackgroundHover: Appearance.m3colors.m3surfaceDim
                onClicked: overviewScope.showWorkspaceMatrix = false
                contentItem: Item {
                    RowLayout {
                        id: backRow
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "apps"
                            iconSize: 18
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: "Back to App Hub"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer0
                        }
                    }
                }
            }
        }
    }

    function toggleClipboard() {
        GlobalStates.overviewOpen = false;
        GlobalStates.clipboardOpen = !GlobalStates.clipboardOpen;
    }

    function toggleEmojis() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        overviewScope.showWorkspaceMatrix = false;
        LauncherSearch.query = Config.options.search.prefix.emojis;
        GlobalStates.overviewOpen = true;
    }

    IpcHandler {
        target: "search"

        function toggle() {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function workspacesToggle() {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function superTap() {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = true;
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"

        onPressed: {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            overviewScope.showWorkspaceMatrix = false;
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query on overview widget"

        onPressed: {
            overviewScope.toggleEmojis();
        }
    }
}
