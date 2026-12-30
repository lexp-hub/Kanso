pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: clipScope

    property string searchQuery: ""
    property string selectedTab: "all" // "all" | "pinned" | "history"
    property bool showAddNote: false
    property string toastText: ""

    readonly property var filteredPinned: Cliphist.filterPinned(clipScope.searchQuery)
    readonly property var filteredHistory: Cliphist.fuzzyQuery(clipScope.searchQuery)
    readonly property bool searchAlreadyPinned: {
        const q = clipScope.searchQuery.trim();
        if (!q) return false;
        return Cliphist.pinnedItems.some(p => !p.isImage && (p.text ?? "").trim() === q);
    }

    function showToast(msg) {
        clipScope.toastText = msg;
        toastTimer.restart();
    }

    function closePanel() {
        GlobalStates.clipboardOpen = false;
    }

    Timer {
        id: toastTimer
        interval: 1800
        onTriggered: clipScope.toastText = ""
    }

    PanelWindow {
        id: panelWindow
        visible: GlobalStates.clipboardOpen

        WlrLayershell.namespace: "quickshell:clipboard"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: GlobalStates.clipboardOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: GlobalStates.clipboardOpen ? Qt.alpha("#0f1217", 0.28) : "transparent"

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: clipScope.closePanel()
        }

        Connections {
            target: GlobalStates
            function onClipboardOpenChanged() {
                if (GlobalStates.clipboardOpen) {
                    GlobalStates.overviewOpen = false;
                    clipScope.searchQuery = "";
                    clipScope.showAddNote = false;
                    searchInput.text = "";
                    Cliphist.refresh();
                    GlobalFocusGrab.addDismissable(panelWindow);
                    Qt.callLater(() => searchInput.forceActiveFocus());
                } else {
                    GlobalFocusGrab.dismiss();
                }
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                if (GlobalStates.clipboardOpen) {
                    GlobalStates.clipboardOpen = false;
                }
            }
        }

        Item {
            id: cardWrap
            focus: true
            anchors.centerIn: parent
            width: 480 + Appearance.sizes.elevationMargin * 2
            height: Math.min(650, (panelWindow.screen ? panelWindow.screen.height : 1080) - 96) + Appearance.sizes.elevationMargin * 2

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (clipScope.showAddNote) {
                        clipScope.showAddNote = false;
                        searchInput.forceActiveFocus();
                    } else {
                        clipScope.closePanel();
                    }
                    event.accepted = true;
                }
            }

            StyledRectangularShadow {
                target: cardRect
                opacity: 0.72
            }

            Rectangle {
                id: cardRect
                anchors.centerIn: parent
                width: 480
                height: Math.min(650, (panelWindow.screen ? panelWindow.screen.height : 1080) - 96)
                radius: 24
                color: Appearance.m3colors.m3surface
                border.width: 1
                border.color: Qt.alpha(Appearance.colors.colOutlineVariant, 0.35)

                // Swallow clicks inside card
                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: {}
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    // 1. Header Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "content_paste"
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: "Clipboard & Notes"
                            font.pixelSize: 16
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer0
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: totalBadge.implicitWidth + 12
                            implicitHeight: 20
                            radius: 10
                            color: Appearance.m3colors.m3surfaceDim
                            StyledText {
                                id: totalBadge
                                anchors.centerIn: parent
                                text: String(Cliphist.pinnedItems.length + Cliphist.entries.length)
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Appearance.colors.colPrimary
                            }
                        }

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            id: addNoteBtn
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: addNoteRow.implicitWidth + 18
                            implicitHeight: 32
                            buttonRadius: 16
                            colBackground: clipScope.showAddNote
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.32)
                            onClicked: {
                                clipScope.showAddNote = !clipScope.showAddNote;
                                if (clipScope.showAddNote) {
                                    Qt.callLater(() => noteInput.forceActiveFocus());
                                } else {
                                    Qt.callLater(() => searchInput.forceActiveFocus());
                                }
                            }
                            contentItem: Item {
                                RowLayout {
                                    id: addNoteRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "add_notes"
                                        iconSize: 15
                                        color: clipScope.showAddNote
                                            ? Appearance.m3colors.m3onPrimary
                                            : Appearance.colors.colPrimary
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "Note"
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: clipScope.showAddNote
                                            ? Appearance.m3colors.m3onPrimary
                                            : Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                            }
                            StyledToolTip { text: "Add a pinned note" }
                        }

                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: 16
                            colBackground: "transparent"
                            colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.2)
                            onClicked: {
                                Cliphist.wipe();
                                clipScope.showToast("History cleared (pinned kept)");
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete_sweep"
                                iconSize: 18
                                color: Appearance.colors.colSubtext
                            }
                            StyledToolTip { text: "Clear unpinned history" }
                        }

                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 32
                            implicitHeight: 32
                            buttonRadius: 16
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.m3colors.m3surfaceDim
                            onClicked: clipScope.closePanel()
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 18
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }

                    // 2. Dedicated Clipboard Search Bar (searches ONLY pinned notes & clipboard history)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        radius: 21
                        color: Appearance.m3colors.m3surfaceDim
                        border.width: searchInput.activeFocus ? 1.5 : 1
                        border.color: searchInput.activeFocus
                            ? Appearance.colors.colPrimary
                            : Qt.alpha(Appearance.colors.colOutlineVariant, 0.3)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 8
                            spacing: 8

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                text: "search"
                                iconSize: 18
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
                                font.pixelSize: 13
                                clip: true
                                verticalAlignment: TextInput.AlignVCenter

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: searchInput.text.length === 0
                                    text: "Search pinned notes & clipboard..."
                                    font: searchInput.font
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                }

                                onTextChanged: clipScope.searchQuery = text

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        if (searchInput.text.length > 0) {
                                            searchInput.text = "";
                                        } else {
                                            clipScope.closePanel();
                                        }
                                        event.accepted = true;
                                    }
                                }
                            }

                            RippleButton {
                                visible: clipScope.searchQuery.trim().length > 0 && !clipScope.searchAlreadyPinned
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: Appearance.colors.colPrimaryContainer
                                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.3)
                                onClicked: {
                                    Cliphist.pinTextNote(clipScope.searchQuery.trim());
                                    searchInput.text = "";
                                    clipScope.showToast("Pinned as note");
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "keep"
                                    iconSize: 15
                                    color: Appearance.colors.colPrimary
                                }
                                StyledToolTip { text: "Pin this text as a note" }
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
                                    searchInput.forceActiveFocus();
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 15
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }

                    // 3. Inline Quick-Note Creator
                    Rectangle {
                        visible: clipScope.showAddNote
                        Layout.fillWidth: true
                        implicitHeight: 46
                        radius: 14
                        color: Appearance.m3colors.m3surfaceContainerLowest
                        border.width: 1
                        border.color: Qt.alpha(Appearance.colors.colPrimary, 0.45)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 6
                            spacing: 8

                            TextInput {
                                id: noteInput
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                color: Appearance.colors.colOnLayer0
                                selectionColor: Appearance.colors.colPrimary
                                selectedTextColor: Appearance.m3colors.m3onPrimary
                                font.family: Appearance.font.family.main
                                font.pixelSize: 13
                                clip: true
                                verticalAlignment: TextInput.AlignVCenter

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: noteInput.text.length === 0
                                    text: "Write a note to pin..."
                                    font: noteInput.font
                                    color: Appearance.colors.colSubtext
                                }

                                Keys.onReturnPressed: {
                                    const t = noteInput.text.trim();
                                    if (t.length > 0) {
                                        Cliphist.pinTextNote(t);
                                        noteInput.text = "";
                                        clipScope.showAddNote = false;
                                        clipScope.showToast("Note pinned");
                                        searchInput.forceActiveFocus();
                                    }
                                }
                            }

                            RippleButton {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: pinBtnLabel.implicitWidth + 24
                                implicitHeight: 32
                                leftPadding: 0
                                rightPadding: 0
                                topPadding: 0
                                bottomPadding: 0
                                buttonRadius: 16
                                enabled: noteInput.text.trim().length > 0
                                opacity: enabled ? 1.0 : 0.45
                                colBackground: Appearance.colors.colPrimary
                                colBackgroundHover: Appearance.colors.colPrimaryHover
                                onClicked: {
                                    const t = noteInput.text.trim();
                                    if (t.length > 0) {
                                        Cliphist.pinTextNote(t);
                                        noteInput.text = "";
                                        clipScope.showAddNote = false;
                                        clipScope.showToast("Note pinned");
                                        searchInput.forceActiveFocus();
                                    }
                                }
                                contentItem: Item {
                                    StyledText {
                                        id: pinBtnLabel
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Pin"
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: Appearance.m3colors.m3onPrimary
                                    }
                                }
                            }
                        }
                    }

                    // 4. Filter Tabs
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "all", label: "All" },
                                { id: "pinned", label: `Pinned (${clipScope.filteredPinned.length})` },
                                { id: "history", label: `History (${clipScope.filteredHistory.length})` }
                            ]
                            delegate: RippleButton {
                                id: tabBtn
                                required property var modelData
                                readonly property bool active: clipScope.selectedTab === modelData.id
                                implicitWidth: tabLabel.implicitWidth + 24
                                implicitHeight: 30
                                leftPadding: 0
                                rightPadding: 0
                                topPadding: 0
                                bottomPadding: 0
                                buttonRadius: 15
                                colBackground: active ? Appearance.colors.colSecondaryContainer : Appearance.m3colors.m3surfaceDim
                                colBackgroundHover: Appearance.m3colors.m3surfaceContainerLowest
                                onClicked: clipScope.selectedTab = modelData.id
                                contentItem: Item {
                                    StyledText {
                                        id: tabLabel
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: tabBtn.modelData.label
                                        font.pixelSize: 12
                                        font.weight: tabBtn.active ? Font.Bold : Font.Medium
                                        color: tabBtn.active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // 5. Scrollable Pinned Notes & Clipboard History
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: listCol.implicitHeight + 8
                        clip: true
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        ColumnLayout {
                            id: listCol
                            width: parent.width
                            spacing: 8

                            // Pinned Section Header
                            RowLayout {
                                visible: clipScope.selectedTab !== "history" && clipScope.filteredPinned.length > 0
                                Layout.fillWidth: true
                                Layout.topMargin: 2
                                spacing: 6
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "keep"
                                    iconSize: 14
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    text: "Pinned Notes"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colPrimary
                                }
                            }

                            // Pinned Items
                            Repeater {
                                model: clipScope.selectedTab !== "history" ? clipScope.filteredPinned : []
                                delegate: Rectangle {
                                    id: pinnedCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: pinnedRow.implicitHeight + 16
                                    radius: 14
                                    color: pinnedMouse.containsMouse
                                        ? Appearance.m3colors.m3surfaceContainerLowest
                                        : Qt.alpha(Appearance.colors.colPrimaryContainer, 0.28)
                                    border.width: 1
                                    border.color: pinnedMouse.containsMouse
                                        ? Appearance.colors.colPrimary
                                        : Qt.alpha(Appearance.colors.colPrimary, 0.30)

                                    MouseArea {
                                        id: pinnedMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Cliphist.copyPinned(pinnedCard.modelData);
                                            clipScope.closePanel();
                                        }
                                    }

                                    RowLayout {
                                        id: pinnedRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            StyledText {
                                                visible: !pinnedCard.modelData.isImage
                                                Layout.fillWidth: true
                                                text: (pinnedCard.modelData.text ?? "").trim()
                                                font.pixelSize: 13
                                                color: Appearance.colors.colOnLayer0
                                                wrapMode: Text.WordWrap
                                                maximumLineCount: 3
                                                elide: Text.ElideRight
                                            }

                                            Image {
                                                visible: pinnedCard.modelData.isImage === true
                                                Layout.maximumWidth: 260
                                                Layout.maximumHeight: 110
                                                fillMode: Image.PreserveAspectFit
                                                source: (pinnedCard.modelData.isImage && pinnedCard.modelData.imagePath)
                                                    ? ("file://" + pinnedCard.modelData.imagePath)
                                                    : ""
                                                asynchronous: true
                                            }
                                        }

                                        RowLayout {
                                            z: 2
                                            Layout.alignment: Qt.AlignVCenter
                                            spacing: 2

                                            RippleButton {
                                                implicitWidth: 30
                                                implicitHeight: 30
                                                buttonRadius: 15
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                onClicked: {
                                                    Cliphist.copyPinned(pinnedCard.modelData);
                                                    clipScope.showToast("Copied!");
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "content_copy"
                                                    iconSize: 16
                                                    color: Appearance.colors.colOnLayer0
                                                }
                                                StyledToolTip { text: "Copy" }
                                            }

                                            RippleButton {
                                                implicitWidth: 30
                                                implicitHeight: 30
                                                buttonRadius: 15
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.22)
                                                onClicked: {
                                                    Cliphist.unpinItem(pinnedCard.modelData.id);
                                                    clipScope.showToast("Unpinned");
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "keep_off"
                                                    iconSize: 16
                                                    color: Appearance.colors.colPrimary
                                                }
                                                StyledToolTip { text: "Unpin" }
                                            }
                                        }
                                    }
                                }
                            }

                            // History Section Header
                            RowLayout {
                                visible: clipScope.selectedTab !== "pinned" && clipScope.filteredHistory.length > 0
                                Layout.fillWidth: true
                                Layout.topMargin: clipScope.filteredPinned.length > 0 && clipScope.selectedTab === "all" ? 6 : 2
                                spacing: 6
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "history"
                                    iconSize: 14
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    text: "Recent History"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            // History Items
                            Repeater {
                                model: clipScope.selectedTab !== "pinned" ? clipScope.filteredHistory.slice(0, 40) : []
                                delegate: Rectangle {
                                    id: histCard
                                    required property string modelData
                                    readonly property bool isImg: Cliphist.entryIsImage(modelData)
                                    readonly property bool isPinned: Cliphist.isEntryPinned(modelData)
                                    Layout.fillWidth: true
                                    implicitHeight: histRow.implicitHeight + 16
                                    radius: 14
                                    color: histMouse.containsMouse
                                        ? Appearance.m3colors.m3surfaceContainerLowest
                                        : Appearance.m3colors.m3surfaceDim
                                    border.width: 1
                                    border.color: histMouse.containsMouse
                                        ? Qt.alpha(Appearance.colors.colPrimary, 0.55)
                                        : Qt.alpha(Appearance.colors.colOutlineVariant, 0.22)

                                    MouseArea {
                                        id: histMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Cliphist.copy(histCard.modelData);
                                            clipScope.closePanel();
                                        }
                                    }

                                    RowLayout {
                                        id: histRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 8
                                        spacing: 8

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            StyledText {
                                                visible: !histCard.isImg
                                                Layout.fillWidth: true
                                                text: StringUtils.cleanCliphistEntry(histCard.modelData)
                                                font.pixelSize: 13
                                                color: Appearance.colors.colOnLayer0
                                                wrapMode: Text.WordWrap
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }

                                            Loader {
                                                active: histCard.isImg
                                                Layout.fillWidth: true
                                                sourceComponent: CliphistImage {
                                                    entry: histCard.modelData
                                                    maxWidth: 280
                                                    maxHeight: 110
                                                    blur: false
                                                }
                                            }
                                        }

                                        RowLayout {
                                            z: 2
                                            Layout.alignment: Qt.AlignVCenter
                                            spacing: 2

                                            RippleButton {
                                                implicitWidth: 30
                                                implicitHeight: 30
                                                buttonRadius: 15
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                onClicked: {
                                                    Cliphist.togglePinEntry(histCard.modelData);
                                                    clipScope.showToast(histCard.isPinned ? "Unpinned" : "Pinned");
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: histCard.isPinned ? "keep_off" : "keep"
                                                    iconSize: 16
                                                    color: histCard.isPinned ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                }
                                                StyledToolTip { text: histCard.isPinned ? "Unpin" : "Pin note" }
                                            }

                                            RippleButton {
                                                implicitWidth: 30
                                                implicitHeight: 30
                                                buttonRadius: 15
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colPrimary, 0.22)
                                                onClicked: {
                                                    Cliphist.copy(histCard.modelData);
                                                    clipScope.showToast("Copied!");
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "content_copy"
                                                    iconSize: 16
                                                    color: Appearance.colors.colSubtext
                                                }
                                                StyledToolTip { text: "Copy" }
                                            }

                                            RippleButton {
                                                implicitWidth: 30
                                                implicitHeight: 30
                                                buttonRadius: 15
                                                colBackground: "transparent"
                                                colBackgroundHover: Qt.alpha(Appearance.colors.colError, 0.22)
                                                onClicked: {
                                                    Cliphist.deleteEntry(histCard.modelData);
                                                    clipScope.showToast("Deleted");
                                                }
                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: "delete"
                                                    iconSize: 16
                                                    color: Appearance.colors.colSubtext
                                                }
                                                StyledToolTip { text: "Delete" }
                                            }
                                        }
                                    }
                                }
                            }

                            // Empty State
                            ColumnLayout {
                                visible: {
                                    if (clipScope.selectedTab === "pinned") return clipScope.filteredPinned.length === 0;
                                    if (clipScope.selectedTab === "history") return clipScope.filteredHistory.length === 0;
                                    return clipScope.filteredPinned.length === 0 && clipScope.filteredHistory.length === 0;
                                }
                                Layout.fillWidth: true
                                Layout.topMargin: 48
                                spacing: 8

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: clipScope.selectedTab === "pinned" ? "keep" : "content_paste_off"
                                    iconSize: 40
                                    color: Appearance.colors.colSubtext
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: clipScope.searchQuery.trim().length > 0
                                        ? "No matching clipboard entries or notes"
                                        : (clipScope.selectedTab === "pinned" ? "No pinned notes yet" : "Clipboard is empty")
                                    font.pixelSize: 13
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }
                    }
                }

                // Toast
                Rectangle {
                    visible: clipScope.toastText !== ""
                    z: 20
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 16
                    implicitWidth: toastLabel.implicitWidth + 24
                    height: 32
                    radius: 16
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    border.width: 1
                    border.color: Qt.alpha(Appearance.colors.colPrimary, 0.55)

                    StyledText {
                        id: toastLabel
                        anchors.centerIn: parent
                        text: clipScope.toastText
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnLayer0
                    }
                }
            }
        }
    }
}
