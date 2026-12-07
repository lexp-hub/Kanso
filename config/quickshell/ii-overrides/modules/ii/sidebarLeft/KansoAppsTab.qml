pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

Item {
    id: root
    property string searchQuery: ""

    readonly property var filteredApps: {
        const q = root.searchQuery.trim().toLowerCase();
        const apps = Array.from(DesktopEntries.applications.values)
            .filter(e => e && !e.noDisplay && e.name && e.id);
        apps.sort((a, b) => a.name.localeCompare(b.name));
        if (!q) return apps;
        return apps.filter(e =>
            e.name.toLowerCase().includes(q) ||
            e.id.toLowerCase().includes(q) ||
            (e.genericName && e.genericName.toLowerCase().includes(q))
        );
    }

    function focusSearch() {
        searchField.forceActiveFocus();
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 8

        // Compact search bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 36
            radius: Appearance.rounding.small
            color: Appearance.m3colors.m3surfaceContainer
            border.width: 1
            border.color: searchField.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colLayer0Border

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8

                MaterialSymbol {
                    text: "search"
                    iconSize: 18
                    color: Appearance.colors.colSubtext
                }
                TextField {
                    id: searchField
                    Layout.fillWidth: true
                    verticalAlignment: TextInput.AlignVCenter
                    placeholderText: "Search applications..."
                    placeholderTextColor: Appearance.colors.colSubtext
                    color: Appearance.colors.colOnLayer0
                    font.pixelSize: Appearance.font.pixelSize.small
                    background: Item {}
                    onTextChanged: root.searchQuery = text
                    Keys.onReturnPressed: {
                        if (root.filteredApps.length > 0) {
                            Quickshell.execDetached(["gtk-launch", root.filteredApps[0].id]);
                            GlobalStates.sidebarLeftOpen = false;
                        }
                    }
                }
                RippleButton {
                    visible: searchField.text.length > 0
                    implicitWidth: 24
                    implicitHeight: 24
                    buttonRadius: Appearance.rounding.full
                    onClicked: {
                        searchField.text = "";
                        root.searchQuery = "";
                    }
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 14
                        color: Appearance.colors.colSubtext
                    }
                }
            }
        }

        // Compact app list
        ListView {
            id: appsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 4
            clip: true
            model: root.filteredApps

            delegate: RippleButton {
                id: appBtn
                required property var modelData
                width: appsList.width
                implicitHeight: 42
                buttonRadius: Appearance.rounding.small
                onClicked: {
                    Quickshell.execDetached(["gtk-launch", appBtn.modelData.id]);
                    GlobalStates.sidebarLeftOpen = false;
                }

                contentItem: RowLayout {
                    spacing: 10
                    IconImage {
                        source: Quickshell.iconPath(appBtn.modelData.icon || AppSearch.guessIcon(appBtn.modelData.id), "application-x-executable")
                        implicitSize: 24
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: appBtn.modelData.name
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer0
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: Boolean(appBtn.modelData.genericName)
                            text: appBtn.modelData.genericName || ""
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                    RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: Appearance.rounding.small
                        toggled: TaskbarApps.isPinned(appBtn.modelData.id)
                        onClicked: TaskbarApps.togglePin(appBtn.modelData.id)
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "keep"
                            iconSize: 14
                            color: TaskbarApps.isPinned(appBtn.modelData.id) ? Appearance.m3colors.m3onPrimary : Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
    }
}
