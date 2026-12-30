pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root

    required property var screen
    signal toggleWorkspaceMatrixRequested()

    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    readonly property int activeWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    readonly property int cardWidth: {
        const sw = screen ? screen.width : 1920;
        return Math.max(760, Math.min(980, Math.round(sw * 0.68)));
    }
    readonly property int cardHeight: {
        const sh = screen ? screen.height : 1080;
        const topReserve = Appearance.sizes.barHeight;
        const bottomReserve = (Config.options?.dock.enable ?? true)
            ? ((Config.options?.dock.height ?? 70) + Appearance.sizes.hyprlandGapsOut + 4)
            : 0;
        const avail = sh - topReserve - bottomReserve - 36;
        return Math.max(460, Math.min(640, Math.round(Math.min(sh * 0.70, avail))));
    }
    readonly property real elevMargin: Appearance.sizes.elevationMargin

    property string selectedCategory: "All"
    property string searchingText: LauncherSearch.query
    readonly property bool isSearching: searchingText.trim().length > 0
    readonly property bool isClipboardMode: searchingText.startsWith(Config.options.search.prefix.clipboard)
    readonly property string clipboardQueryText: isClipboardMode ? StringUtils.cleanPrefix(searchingText, Config.options.search.prefix.clipboard).trim() : ""

    property var draggingWindow: null
    property real dragPosX: 0
    property real dragPosY: 0
    property int hoveredWsPill: -1
    property int edgeDirection: 0
    property int dragTargetWorkspace: activeWorkspaceId
    property string moveToastText: ""

    readonly property int nextEmptyWorkspaceId: {
        for (let i = 1; i <= 10; i++) {
            if ((root.workspaceStats[i] ?? 0) === 0) return i;
        }
        return Math.min(10, root.activeWorkspaceId + 1);
    }

    implicitWidth: cardWidth + elevMargin * 2
    implicitHeight: cardHeight + elevMargin * 2

    Timer {
        id: edgeStepTimer
        interval: 550
        repeat: true
        onTriggered: {
            if (!root.draggingWindow || root.edgeDirection === 0) {
                stop();
                return;
            }
            const nextWs = Math.max(1, Math.min(10, root.dragTargetWorkspace + root.edgeDirection));
            if (nextWs !== root.dragTargetWorkspace) {
                root.dragTargetWorkspace = nextWs;
                Hyprland.dispatch(`hl.dsp.focus({ workspace = "${nextWs}" })`);
            }
        }
    }

    Timer {
        id: wsRefreshTimer
        interval: 120
        onTriggered: HyprlandData.updateAll()
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.moveToastText = ""
    }

    function moveWindowToWorkspace(item, targetWs, followWs) {
        if (!item) return;
        const ws = Math.max(1, Math.min(10, targetWs));
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${ws}", follow = ${followWs ? "true" : "false"}, window = "address:${item.address}" })`);
        if (followWs) {
            Hyprland.dispatch(`hl.dsp.focus({ workspace = "${ws}" })`);
        }
        const label = (item.title || item.appClass || "Window");
        root.moveToastText = `Moved ${label.length > 26 ? label.slice(0, 26) + "…" : label} → Desktop ${ws}`;
        toastTimer.restart();
        wsRefreshTimer.restart();
    }

    function updateDragPointer(cardX, cardY) {
        root.dragPosX = cardX;
        root.dragPosY = cardY;

        let hitPill = -1;
        if (cardY >= 0 && cardY <= 84) {
            const kids = wsStripRow.children;
            for (let i = 0; i < kids.length; i++) {
                const c = kids[i];
                if (!c || !c.visible || typeof c.wsNumber !== "number" || c.wsNumber <= 0) continue;
                const tl = c.mapToItem(cardRect, 0, 0);
                if (cardX >= tl.x - 4 && cardX <= tl.x + c.width + 4) {
                    hitPill = c.wsNumber;
                    break;
                }
            }
        }
        root.hoveredWsPill = hitPill;

        if (hitPill > 0) {
            root.edgeDirection = 0;
            edgeStepTimer.stop();
        } else if (cardX <= 64) {
            root.edgeDirection = -1;
            if (root.dragTargetWorkspace > 1 && !edgeStepTimer.running) {
                edgeStepTimer.start();
            }
        } else if (cardX >= cardRect.width - 64) {
            root.edgeDirection = 1;
            if (root.dragTargetWorkspace < 10 && !edgeStepTimer.running) {
                edgeStepTimer.start();
            }
        } else {
            root.edgeDirection = 0;
            edgeStepTimer.stop();
        }
    }

    function finishWindowDrag() {
        edgeStepTimer.stop();
        const win = root.draggingWindow;
        const pill = root.hoveredWsPill;
        const edge = root.edgeDirection;
        const targetWs = root.dragTargetWorkspace;
        root.draggingWindow = null;
        root.hoveredWsPill = -1;
        root.edgeDirection = 0;
        if (!win) return;
        if (pill > 0) {
            root.moveWindowToWorkspace(win, pill, false);
        } else if (edge !== 0) {
            const stepWs = Math.max(1, Math.min(10, targetWs + edge));
            root.moveWindowToWorkspace(win, stepWs, true);
        } else if (targetWs !== win.wsId || win.isMinimized) {
            root.moveWindowToWorkspace(win, targetWs, true);
        }
    }

    function cancelWindowDrag() {
        edgeStepTimer.stop();
        root.draggingWindow = null;
        root.hoveredWsPill = -1;
        root.edgeDirection = 0;
    }

    function focusSearch() {
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function launchEntry(entry) {
        if (!entry) return;
        GlobalStates.overviewOpen = false;
        if (entry.runInTerminal) {
            const cmdStr = Array.isArray(entry.command) ? entry.command.join(" ") : "";
            if (cmdStr) {
                Quickshell.execDetached(["bash", "-c", `${Config.options.apps.terminal} -e '${StringUtils.shellSingleQuoteEscape(cmdStr)}'`]);
                return;
            }
        }
        if (entry.execute) {
            entry.execute();
        } else if (entry.id) {
            Quickshell.execDetached(["gtk-launch", entry.id]);
        }
    }

    function activateWindowItem(item) {
        if (!item) return;
        GlobalStates.overviewOpen = false;
        if (item.isMinimized) {
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${root.activeWorkspaceId}", window = "address:${item.address}" })`);
        }
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${item.address}" })`);
    }

    function closeWindowItem(item) {
        if (!item) return;
        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${item.address}" })`);
    }

    readonly property var workspaceStats: {
        const map = {};
        const wins = HyprlandData.windowList ?? [];
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            if (!w || !w.mapped || w.hidden) continue;
            const wsName = w.workspace?.name || "";
            const wsId = w.workspace?.id ?? 0;
            if (wsName === "special:minimized") {
                map["min"] = (map["min"] || 0) + 1;
            } else if (wsId > 0) {
                map[wsId] = (map[wsId] || 0) + 1;
            }
        }
        return map;
    }

    readonly property var openWindows: {
        const tlMap = {};
        const tls = ToplevelManager.toplevels.values;
        for (let i = 0; i < tls.length; i++) {
            const t = tls[i];
            const rawAddr = t?.HyprlandToplevel?.address;
            if (rawAddr) {
                const s = String(rawAddr).toLowerCase();
                tlMap[s.startsWith("0x") ? s : ("0x" + s)] = t;
            }
        }
        const wins = (HyprlandData.windowList ?? []).filter(w => {
            if (!w || !w.mapped || w.hidden) return false;
            const wsName = w.workspace?.name || "";
            const wsId = w.workspace?.id ?? 0;
            return wsId > 0 || wsName === "special:minimized";
        });
        const mapped = wins.map(w => {
            const wsName = w.workspace?.name || "";
            const isMin = wsName === "special:minimized";
            const wsId = w.workspace?.id ?? 0;
            const appClass = w.class || w.initialClass || "";
            return {
                address: w.address,
                title: w.title || w.initialTitle || appClass || "Window",
                appClass: appClass,
                iconPath: Quickshell.iconPath(AppSearch.guessIcon(appClass), "application-x-executable"),
                wsId: wsId,
                isMinimized: isMin,
                wsLabel: isMin ? "Min" : `W${wsId}`,
                focusOrder: w.focusHistoryID ?? 999,
                toplevel: tlMap[String(w.address || "").toLowerCase()] ?? null
            };
        });
        mapped.sort((a, b) => {
            if (a.isMinimized !== b.isMinimized) return a.isMinimized ? 1 : -1;
            const aActive = !a.isMinimized && a.wsId === root.activeWorkspaceId;
            const bActive = !b.isMinimized && b.wsId === root.activeWorkspaceId;
            if (aActive !== bActive) return aActive ? -1 : 1;
            if (a.focusOrder !== b.focusOrder) return a.focusOrder - b.focusOrder;
            return a.wsId - b.wsId;
        });
        return mapped;
    }

    readonly property var categoriesModel: ["All", "Kanso", "Internet", "Dev", "Media", "Graphics", "System"]

    readonly property var filteredDrawerApps: {
        const cat = root.selectedCategory;
        const all = (AppSearch.list ?? []).filter(e => e && !e.noDisplay && e.name && e.id);
        const filtered = all.filter(e => {
            if (cat === "All") return true;
            const idLow = (e.id || "").toLowerCase();
            const nameLow = (e.name || "").toLowerCase();
            const cats = e.categories || [];
            if (cat === "Kanso") return idLow.includes("kanso") || nameLow.includes("kanso");
            if (cat === "Internet") return cats.includes("Network");
            if (cat === "Dev") return cats.includes("Development");
            if (cat === "Media") return cats.includes("AudioVideo") || cats.includes("Video") || cats.includes("Audio");
            if (cat === "Graphics") return cats.includes("Graphics");
            if (cat === "System") return cats.includes("System") || cats.includes("Settings") || cats.includes("Utility");
            return true;
        });
        filtered.sort((a, b) => a.name.localeCompare(b.name));
        return filtered;
    }

    onSearchingTextChanged: {
        if (LauncherSearch.query !== root.searchingText) {
            LauncherSearch.query = root.searchingText;
        }
        if (searchResultsList.count > 0) {
            searchResultsList.currentIndex = 0;
        }
    }

    Connections {
        target: LauncherSearch
        function onQueryChanged() {
            if (root.searchingText !== LauncherSearch.query) {
                root.searchingText = LauncherSearch.query;
            }
            if (searchInput.text !== LauncherSearch.query) {
                searchInput.text = LauncherSearch.query;
            }
        }
        function onResultsChanged() {
            searchResultsModel.values = (LauncherSearch.results ?? []).slice(0, 30);
            if (searchResultsList.count > 0) {
                searchResultsList.currentIndex = 0;
            }
        }
    }

    StyledRectangularShadow {
        target: cardRect
        opacity: 0.72
    }

    Rectangle {
        id: cardRect
        anchors.centerIn: parent
        width: root.cardWidth
        height: root.cardHeight
        radius: 28
        color: Appearance.m3colors.m3surface
        border.width: 1
        border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

        scale: GlobalStates.overviewOpen ? 1.0 : 0.96
        opacity: GlobalStates.overviewOpen ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        // Swallow background clicks inside card so backdrop MouseArea only closes outside the card
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            // =========================================================================
            // 1. HEADER: GNOME Search Pill + Android/GNOME Workspace Strip + Matrix Toggle
            // =========================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                // Search Pill
                Rectangle {
                    id: searchPill
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: 22
                    color: Appearance.m3colors.m3surfaceDim
                    border.width: searchInput.activeFocus ? 1.5 : 1
                    border.color: searchInput.activeFocus
                        ? Appearance.colors.colPrimary
                        : Qt.alpha(Appearance.colors.colOutlineVariant, 0.3)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 10
                        spacing: 10

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "search"
                            iconSize: 20
                            color: searchInput.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            color: Appearance.colors.colOnLayer0
                            selectionColor: Appearance.colors.colPrimary
                            selectedTextColor: Appearance.m3colors.m3onPrimary
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.normal
                            clip: true
                            verticalAlignment: TextInput.AlignVCenter

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: searchInput.text.length === 0
                                text: "Search apps, windows, or =calc..."
                                font: searchInput.font
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }

                            onTextChanged: {
                                root.searchingText = text;
                                LauncherSearch.query = text;
                            }

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    if (searchInput.text.length > 0) {
                                        searchInput.text = "";
                                        LauncherSearch.query = "";
                                    } else {
                                        GlobalStates.overviewOpen = false;
                                    }
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Down) {
                                    if (root.isSearching && searchResultsList.count > 0) {
                                        searchResultsList.currentIndex = Math.min(searchResultsList.count - 1, searchResultsList.currentIndex + 1);
                                        event.accepted = true;
                                    }
                                } else if (event.key === Qt.Key_Up) {
                                    if (root.isSearching && searchResultsList.count > 0) {
                                        searchResultsList.currentIndex = Math.max(0, searchResultsList.currentIndex - 1);
                                        event.accepted = true;
                                    }
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (root.isSearching) {
                                        const res = LauncherSearch.results ?? [];
                                        const idx = Math.max(0, Math.min(searchResultsList.currentIndex, res.length - 1));
                                        if (res[idx]) {
                                            GlobalStates.overviewOpen = false;
                                            res[idx].execute();
                                        }
                                    } else if (root.filteredDrawerApps.length > 0) {
                                        root.launchEntry(root.filteredDrawerApps[0]);
                                    }
                                    event.accepted = true;
                                }
                            }
                        }

                        RippleButton {
                            visible: searchInput.text.length === 0
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 30
                            implicitHeight: 30
                            buttonRadius: 15
                            colBackground: Appearance.m3colors.m3surfaceContainerLowest
                            colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                            onClicked: {
                                GlobalStates.overviewOpen = false;
                                Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "region", "search"]);
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "image_search"
                                iconSize: 18
                                color: Appearance.colors.colPrimary
                            }
                            StyledToolTip {
                                text: "Google Lens (Circle to Search)"
                            }
                        }

                        RippleButton {
                            visible: root.isClipboardMode && root.clipboardQueryText.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            colBackground: Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.3)
                            onClicked: {
                                Cliphist.pinTextNote(root.clipboardQueryText);
                                searchInput.text = Config.options.search.prefix.clipboard;
                                root.moveToastText = "Note pinned to clipboard";
                                toastTimer.restart();
                                searchInput.forceActiveFocus();
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "keep"
                                iconSize: 16
                                color: Appearance.colors.colPrimary
                            }
                            StyledToolTip {
                                text: "Pin note to clipboard"
                            }
                        }

                        RippleButton {
                            visible: searchInput.text.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 28
                            implicitHeight: 28
                            buttonRadius: 14
                            colBackground: Appearance.m3colors.m3surfaceContainerLowest
                            onClicked: {
                                searchInput.text = "";
                                LauncherSearch.query = "";
                                searchInput.forceActiveFocus();
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 16
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                // Compact Workspace Strip (W1..W5 + Minimized counter)
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: wsStripRow.implicitWidth + 8
                    implicitHeight: 44
                    radius: 22
                    color: Appearance.m3colors.m3surfaceDim
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.25)

                    RowLayout {
                        id: wsStripRow
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: [1, 2, 3, 4, 5]
                            delegate: RippleButton {
                                id: wsPillBtn
                                required property int modelData
                                property int wsNumber: modelData
                                readonly property bool isActiveWs: modelData === root.activeWorkspaceId
                                readonly property bool isDropTarget: root.draggingWindow !== null && root.hoveredWsPill === modelData
                                readonly property int winCount: root.workspaceStats[modelData] ?? 0
                                implicitWidth: 34
                                implicitHeight: 34
                                buttonRadius: 17
                                scale: isDropTarget ? 1.18 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                colBackground: isDropTarget
                                    ? Appearance.colors.colPrimaryContainer
                                    : (isActiveWs
                                        ? Appearance.colors.colPrimary
                                        : (winCount > 0 ? Qt.alpha(Appearance.colors.colSecondaryContainer, 0.75) : "transparent"))
                                colBackgroundHover: isActiveWs
                                    ? Appearance.colors.colPrimaryHover
                                    : Appearance.m3colors.m3surfaceContainerLowest
                                onClicked: {
                                    GlobalStates.overviewOpen = false;
                                    Hyprland.dispatch(`hl.dsp.focus({ workspace = ${modelData} })`);
                                }
                                contentItem: Item {
                                    Rectangle {
                                        visible: wsPillBtn.isDropTarget
                                        anchors.fill: parent
                                        radius: 17
                                        color: "transparent"
                                        border.width: 2
                                        border.color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: wsPillBtn.modelData
                                        font.pixelSize: 13
                                        font.weight: (wsPillBtn.isActiveWs || wsPillBtn.isDropTarget) ? Font.Bold : Font.Medium
                                        color: wsPillBtn.isDropTarget
                                            ? Appearance.colors.colPrimary
                                            : (wsPillBtn.isActiveWs
                                                ? Appearance.m3colors.m3onPrimary
                                                : (wsPillBtn.winCount > 0 ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext))
                                    }
                                    Rectangle {
                                        visible: !wsPillBtn.isActiveWs && !wsPillBtn.isDropTarget && wsPillBtn.winCount > 0
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 3
                                        width: 4
                                        height: 4
                                        radius: 2
                                        color: Appearance.colors.colPrimary
                                    }
                                }
                            }
                        }

                        RippleButton {
                            id: newWsPillBtn
                            property int wsNumber: root.nextEmptyWorkspaceId
                            readonly property bool isDropTarget: root.draggingWindow !== null && root.hoveredWsPill === wsNumber
                            visible: root.draggingWindow !== null
                            implicitWidth: 34
                            implicitHeight: 34
                            buttonRadius: 17
                            scale: isDropTarget ? 1.18 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            colBackground: isDropTarget
                                ? Appearance.colors.colPrimaryContainer
                                : Qt.alpha(Appearance.colors.colSecondaryContainer, 0.5)
                            contentItem: Item {
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 17
                                    color: "transparent"
                                    border.width: newWsPillBtn.isDropTarget ? 2 : 1
                                    border.color: Appearance.colors.colPrimary
                                }
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "add"
                                    iconSize: 18
                                    color: Appearance.colors.colPrimary
                                }
                            }
                            StyledToolTip {
                                text: `Move to Desktop ${newWsPillBtn.wsNumber}`
                            }
                        }

                        RippleButton {
                            visible: (root.workspaceStats["min"] ?? 0) > 0
                            implicitWidth: minRow.implicitWidth + 14
                            implicitHeight: 34
                            buttonRadius: 17
                            colBackground: Appearance.m3colors.m3surfaceContainerLowest
                            onClicked: {
                                // Bring the first minimized window into active workspace
                                const firstMin = root.openWindows.find(w => w.isMinimized);
                                if (firstMin) root.activateWindowItem(firstMin);
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: minRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "minimize"
                                        iconSize: 14
                                        color: Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: String(root.workspaceStats["min"] ?? 0)
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                            StyledToolTip {
                                text: "Restore minimized window"
                            }
                        }
                    }
                }

                // Workspace Matrix Switcher button (opens drag & drop multi-workspace grid on demand)
                RippleButton {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 44
                    implicitHeight: 44
                    buttonRadius: 22
                    colBackground: Appearance.m3colors.m3surfaceDim
                    colBackgroundHover: Appearance.m3colors.m3surfaceContainerLowest
                    onClicked: root.toggleWorkspaceMatrixRequested()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "grid_view"
                        iconSize: 20
                        color: Appearance.colors.colOnLayer0
                    }
                    StyledToolTip {
                        text: "Workspaces Overview"
                    }
                }
            }

            // =========================================================================
            // 2. ANDROID RECENTS / GNOME LIVE OPEN WINDOWS CAROUSEL
            // =========================================================================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: !root.isSearching && root.openWindows.length > 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        text: "Open Windows"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colSubtext
                    }

                    Rectangle {
                        implicitWidth: winCountLbl.implicitWidth + 12
                        implicitHeight: 20
                        radius: 10
                        color: Appearance.m3colors.m3surfaceDim
                        StyledText {
                            id: winCountLbl
                            anchors.centerIn: parent
                            text: String(root.openWindows.length)
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: Appearance.colors.colPrimary
                        }
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: "Drag onto a desktop or edges to move · Middle-click to close"
                        font.pixelSize: 11
                        color: Appearance.colors.colSubtext
                        opacity: 0.75
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 168

                    ListView {
                        id: windowsList
                        anchors.fill: parent
                        orientation: ListView.Horizontal
                        spacing: 12
                        clip: true
                        model: root.openWindows

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)
                                    ? event.angleDelta.x
                                    : event.angleDelta.y;
                                const maxScroll = Math.max(0, windowsList.contentWidth - windowsList.width);
                                windowsList.contentX = Math.max(0, Math.min(maxScroll, windowsList.contentX - delta));
                            }
                        }

                        delegate: Item {
                            id: winCardWrap
                            required property var modelData
                            required property int index
                            width: 236
                            height: 168

                            readonly property bool isBeingDragged: root.draggingWindow !== null && root.draggingWindow.address === winCardWrap.modelData.address
                            readonly property bool cardHovered: winCardMouse.containsMouse || closeWinBtn.hovered || movePrevBtn.hovered || moveNextBtn.hovered

                            Rectangle {
                                id: winCard
                                anchors.fill: parent
                                radius: 18
                                opacity: winCardWrap.isBeingDragged ? 0.35 : 1.0
                                color: winCardWrap.cardHovered
                                    ? Appearance.m3colors.m3surfaceContainerLowest
                                    : Appearance.m3colors.m3surfaceDim
                                border.width: winCardWrap.cardHovered ? 1.5 : 1
                                border.color: winCardWrap.cardHovered
                                    ? Appearance.colors.colPrimary
                                    : Qt.alpha(Appearance.colors.colOutlineVariant, 0.25)
                                scale: (winCardMouse.pressed && !winCardWrap.isBeingDragged) ? 0.97 : 1.0
                                Behavior on scale { NumberAnimation { duration: 100 } }
                                Behavior on color { ColorAnimation { duration: 130 } }
                                Behavior on opacity { NumberAnimation { duration: 120 } }

                                MouseArea {
                                    id: winCardMouse
                                    anchors.fill: parent
                                    z: 0
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: winCardWrap.isBeingDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                    property real pressX: 0
                                    property real pressY: 0
                                    property bool didDrag: false

                                    onPressed: mouse => {
                                        pressX = mouse.x;
                                        pressY = mouse.y;
                                        didDrag = false;
                                    }
                                    onPositionChanged: mouse => {
                                        if ((mouse.buttons & Qt.LeftButton) !== 0) {
                                            if (!didDrag && Math.hypot(mouse.x - pressX, mouse.y - pressY) > 8) {
                                                didDrag = true;
                                                root.draggingWindow = winCardWrap.modelData;
                                                root.dragTargetWorkspace = root.activeWorkspaceId;
                                            }
                                            if (didDrag) {
                                                const pt = winCardMouse.mapToItem(cardRect, mouse.x, mouse.y);
                                                root.updateDragPointer(pt.x, pt.y);
                                            }
                                        }
                                    }
                                    onReleased: mouse => {
                                        if (didDrag) {
                                            didDrag = false;
                                            root.finishWindowDrag();
                                            return;
                                        }
                                        if (mouse.button === Qt.MiddleButton) {
                                            root.closeWindowItem(winCardWrap.modelData);
                                        } else if (containsMouse) {
                                            root.activateWindowItem(winCardWrap.modelData);
                                        }
                                    }
                                    onCanceled: {
                                        if (didDrag) {
                                            didDrag = false;
                                            root.cancelWindowDrag();
                                        }
                                    }
                                }

                                ColumnLayout {
                                    z: 1
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 6

                                    // Card Top Header (App Icon + Title + Workspace Badge + Close X)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        IconImage {
                                            Layout.alignment: Qt.AlignVCenter
                                            implicitSize: 16
                                            source: winCardWrap.modelData.iconPath
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                            text: winCardWrap.modelData.title
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            color: Appearance.colors.colOnLayer0
                                        }

                                        Rectangle {
                                            Layout.alignment: Qt.AlignVCenter
                                            implicitWidth: wsBadgeText.implicitWidth + 10
                                            implicitHeight: 18
                                            radius: 9
                                            color: winCardWrap.modelData.isMinimized
                                                ? Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                : Appearance.m3colors.m3surface
                                            StyledText {
                                                id: wsBadgeText
                                                anchors.centerIn: parent
                                                text: winCardWrap.modelData.wsLabel
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: winCardWrap.modelData.isMinimized
                                                    ? Appearance.colors.colPrimary
                                                    : Appearance.colors.colSubtext
                                            }
                                        }

                                        RippleButton {
                                            id: closeWinBtn
                                            z: 5
                                            Layout.alignment: Qt.AlignVCenter
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            buttonRadius: 11
                                            opacity: winCardWrap.cardHovered ? 1.0 : 0.45
                                            colBackground: "transparent"
                                            colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.25)
                                            onClicked: root.closeWindowItem(winCardWrap.modelData)
                                            contentItem: MaterialSymbol {
                                                anchors.centerIn: parent
                                                text: "close"
                                                iconSize: 14
                                                color: closeWinBtn.hovered ? Appearance.colors.colError : Appearance.colors.colSubtext
                                            }
                                        }
                                    }

                                    // Live Window Screencopy Preview
                                    Item {
                                        id: previewWell
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 12
                                            color: Appearance.m3colors.m3surfaceContainerLowest
                                        }

                                        // Fallback / Minimized centered emblem
                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 4
                                            IconImage {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                implicitSize: 38
                                                source: winCardWrap.modelData.iconPath
                                                opacity: winCardWrap.modelData.isMinimized ? 0.9 : 0.55
                                            }
                                            StyledText {
                                                visible: winCardWrap.modelData.isMinimized
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: "Minimized"
                                                font.pixelSize: 10
                                                color: Appearance.colors.colSubtext
                                            }
                                        }

                                        ScreencopyView {
                                            id: livePreview
                                            anchors.centerIn: parent
                                            visible: !winCardWrap.modelData.isMinimized && winCardWrap.modelData.toplevel !== null
                                            captureSource: (GlobalStates.overviewOpen && !winCardWrap.modelData.isMinimized)
                                                ? winCardWrap.modelData.toplevel
                                                : null
                                            live: true
                                            constraintSize: Qt.size(Math.max(100, previewWell.width), Math.max(60, previewWell.height))
                                            layer.enabled: true
                                            layer.effect: OpacityMask {
                                                maskSource: Rectangle {
                                                    width: Math.max(1, livePreview.width)
                                                    height: Math.max(1, livePreview.height)
                                                    radius: 10
                                                }
                                            }
                                        }

                                        // Quick-Move pill (◀ / ▶) on hover
                                        Rectangle {
                                            visible: winCardWrap.cardHovered && root.draggingWindow === null
                                            z: 6
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 6
                                            implicitWidth: quickMoveRow.implicitWidth + 8
                                            height: 26
                                            radius: 13
                                            color: Qt.alpha(Appearance.m3colors.m3surface, 0.92)
                                            border.width: 1
                                            border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.45)

                                            RowLayout {
                                                id: quickMoveRow
                                                anchors.centerIn: parent
                                                spacing: 2

                                                RippleButton {
                                                    id: movePrevBtn
                                                    readonly property int baseWs: winCardWrap.modelData.isMinimized ? root.activeWorkspaceId : winCardWrap.modelData.wsId
                                                    enabled: baseWs > 1
                                                    implicitWidth: 22
                                                    implicitHeight: 22
                                                    buttonRadius: 11
                                                    opacity: enabled ? 1.0 : 0.35
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                    onClicked: root.moveWindowToWorkspace(winCardWrap.modelData, Math.max(1, baseWs - 1), false)
                                                    contentItem: MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "chevron_left"
                                                        iconSize: 16
                                                        color: Appearance.colors.colOnLayer0
                                                    }
                                                    StyledToolTip {
                                                        text: `Move to Desktop ${Math.max(1, movePrevBtn.baseWs - 1)}`
                                                    }
                                                }

                                                RippleButton {
                                                    id: moveNextBtn
                                                    readonly property int baseWs: winCardWrap.modelData.isMinimized ? root.activeWorkspaceId : winCardWrap.modelData.wsId
                                                    enabled: baseWs < 10
                                                    implicitWidth: 22
                                                    implicitHeight: 22
                                                    buttonRadius: 11
                                                    opacity: enabled ? 1.0 : 0.35
                                                    colBackground: "transparent"
                                                    colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                    onClicked: root.moveWindowToWorkspace(winCardWrap.modelData, Math.min(10, baseWs + 1), false)
                                                    contentItem: MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "chevron_right"
                                                        iconSize: 16
                                                        color: Appearance.colors.colOnLayer0
                                                    }
                                                    StyledToolTip {
                                                        text: `Move to Desktop ${Math.min(10, moveNextBtn.baseWs + 1)}`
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

            // =========================================================================
            // 3A. GNOME / ANDROID APP DRAWER GRID (WHEN NOT SEARCHING)
            // =========================================================================
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10
                visible: !root.isSearching

                // Category Chips Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.categoriesModel
                        delegate: RippleButton {
                            id: catChip
                            required property string modelData
                            readonly property bool isCurrent: root.selectedCategory === modelData
                            implicitWidth: catLabel.implicitWidth + 24
                            implicitHeight: 30
                            buttonRadius: 15
                            colBackground: isCurrent ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceDim
                            colBackgroundHover: isCurrent ? Appearance.colors.colPrimaryHover : Appearance.m3colors.m3surfaceContainerLowest
                            onClicked: root.selectedCategory = modelData
                            contentItem: StyledText {
                                id: catLabel
                                anchors.centerIn: parent
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: catChip.modelData
                                font.pixelSize: 12
                                font.weight: catChip.isCurrent ? Font.Bold : Font.Medium
                                color: catChip.isCurrent ? Appearance.m3colors.m3onPrimary : Appearance.colors.colSubtext
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: `${root.filteredDrawerApps.length} apps`
                        font.pixelSize: 11
                        color: Appearance.colors.colSubtext
                    }
                }

                // 6-Column GNOME App Grid
                GridView {
                    id: appGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.max(108, Math.floor(width / 6))
                    cellHeight: 96
                    model: root.filteredDrawerApps

                    delegate: Item {
                        id: appCell
                        required property var modelData
                        width: appGrid.cellWidth
                        height: appGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: 16
                            color: appMouse.containsMouse
                                ? Appearance.m3colors.m3surfaceContainerLowest
                                : (appMouse.pressed ? Appearance.m3colors.m3surfaceContainerLowest : "transparent")
                            scale: appMouse.pressed ? 0.94 : (appMouse.containsMouse ? 1.03 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 110 } }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6

                                IconImage {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitSize: 42
                                    source: Quickshell.iconPath(appCell.modelData.icon || AppSearch.guessIcon(appCell.modelData.id), "application-x-executable")
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignHCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: appCell.modelData.name || ""
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer0
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: appMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.launchEntry(appCell.modelData)
                            }
                        }
                    }
                }
            }

            // =========================================================================
            // 3B. UNIFIED SEARCH RESULTS (WHEN TYPING / CLIPBOARD / EMOJI / =MATH)
            // =========================================================================
            ListView {
                id: searchResultsList
                visible: root.isSearching
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                highlightMoveDuration: 90

                model: ScriptModel {
                    id: searchResultsModel
                    objectProp: "key"
                }

                delegate: SearchItem {
                    required property var modelData
                    required property int index
                    width: searchResultsList.width
                    entry: modelData
                    focus: index === searchResultsList.currentIndex
                    query: StringUtils.cleanOnePrefix(
                        root.searchingText,
                        [
                            Config.options.search.prefix.action,
                            Config.options.search.prefix.app,
                            Config.options.search.prefix.clipboard,
                            Config.options.search.prefix.emojis,
                            Config.options.search.prefix.math,
                            Config.options.search.prefix.shellCommand,
                            Config.options.search.prefix.webSearch
                        ]
                    )
                }
            }
        }

        // =========================================================================
        // 4. DRAG-AND-DROP OVERLAYS (EDGE RAILS, STATUS PILL, GHOST CARD, TOAST)
        // =========================================================================
        Rectangle {
            visible: root.draggingWindow !== null && root.dragTargetWorkspace > 1
            z: 50
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 8
            width: 56
            height: 168
            radius: 28
            color: root.edgeDirection === -1
                ? Qt.alpha(Appearance.colors.colPrimary, 0.26)
                : Qt.alpha(Appearance.m3colors.m3surfaceDim, 0.85)
            border.width: root.edgeDirection === -1 ? 2 : 1
            border.color: root.edgeDirection === -1
                ? Appearance.colors.colPrimary
                : Qt.alpha(Appearance.colors.colOutlineVariant, 0.4)

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "chevron_left"
                    iconSize: 28
                    color: root.edgeDirection === -1 ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: `W${Math.max(1, root.dragTargetWorkspace - 1)}`
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: root.edgeDirection === -1 ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                }
            }
        }

        Rectangle {
            visible: root.draggingWindow !== null && root.dragTargetWorkspace < 10
            z: 50
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: 8
            width: 56
            height: 168
            radius: 28
            color: root.edgeDirection === 1
                ? Qt.alpha(Appearance.colors.colPrimary, 0.26)
                : Qt.alpha(Appearance.m3colors.m3surfaceDim, 0.85)
            border.width: root.edgeDirection === 1 ? 2 : 1
            border.color: root.edgeDirection === 1
                ? Appearance.colors.colPrimary
                : Qt.alpha(Appearance.colors.colOutlineVariant, 0.4)

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "chevron_right"
                    iconSize: 28
                    color: root.edgeDirection === 1 ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: `W${Math.min(10, root.dragTargetWorkspace + 1)}`
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: root.edgeDirection === 1 ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                }
            }
        }

        Rectangle {
            visible: root.draggingWindow !== null
            z: 60
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            implicitWidth: dragStatusText.implicitWidth + 28
            height: 36
            radius: 18
            color: Appearance.colors.colPrimaryContainer
            border.width: 1.5
            border.color: Appearance.colors.colPrimary

            StyledText {
                id: dragStatusText
                anchors.centerIn: parent
                text: {
                    if (root.hoveredWsPill > 0) return `Drop on Desktop ${root.hoveredWsPill}`;
                    if (root.edgeDirection !== 0) return `Stepping to Desktop ${Math.max(1, Math.min(10, root.dragTargetWorkspace + root.edgeDirection))}…`;
                    return `Release to place on Desktop ${root.dragTargetWorkspace}`;
                }
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnPrimaryContainer
            }
        }

        Rectangle {
            visible: root.draggingWindow !== null
            z: 999
            x: root.dragPosX - width / 2
            y: root.dragPosY - height / 2
            width: 210
            height: 54
            radius: 16
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 2
            border.color: Appearance.colors.colPrimary
            opacity: 0.96

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                IconImage {
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: 22
                    source: root.draggingWindow ? root.draggingWindow.iconPath : ""
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: root.draggingWindow ? root.draggingWindow.title : ""
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                }
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: ghostBadge.implicitWidth + 10
                    implicitHeight: 20
                    radius: 10
                    color: Appearance.colors.colPrimary
                    StyledText {
                        id: ghostBadge
                        anchors.centerIn: parent
                        text: {
                            const dst = root.hoveredWsPill > 0
                                ? root.hoveredWsPill
                                : (root.edgeDirection !== 0
                                    ? Math.max(1, Math.min(10, root.dragTargetWorkspace + root.edgeDirection))
                                    : root.dragTargetWorkspace);
                            return `→ W${dst}`;
                        }
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Appearance.m3colors.m3onPrimary
                    }
                }
            }
        }

        Rectangle {
            visible: root.moveToastText !== "" && root.draggingWindow === null
            z: 60
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            implicitWidth: toastRow.implicitWidth + 24
            height: 36
            radius: 18
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

            RowLayout {
                id: toastRow
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: "check_circle"
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.moveToastText
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnLayer0
                }
            }
        }
    }
}
