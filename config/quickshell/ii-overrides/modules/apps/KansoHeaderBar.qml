import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property bool showSidebarToggle: false
    property alias leftContent: leftSlot.data
    property alias centerContent: centerSlot.data
    property alias rightContent: rightSlot.data

    signal sidebarToggleClicked()

    Layout.fillWidth: true
    implicitHeight: 52
    height: 52

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        KansoIconButton {
            visible: root.showSidebarToggle
            materialIcon: "dock_to_right"
            tooltip: "Toggle Sidebar"
            onClicked: root.sidebarToggleClicked()
        }

        RowLayout {
            id: leftSlot
            spacing: 8
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            id: centerSlot
            spacing: 8
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            id: rightSlot
            spacing: 8
        }
    }
}
