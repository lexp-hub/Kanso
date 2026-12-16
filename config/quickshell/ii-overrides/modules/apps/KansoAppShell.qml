//@ pragma UseQApplication
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common

ApplicationWindow {
    id: root
    property string appTitle: "Kanso App"
    property var pages: [] // [{ name, icon, component }]
    property int currentPage: 0
    property real contentPadding: 8
    property alias extraHeaderContent: extraHeaderSlot.data
    property alias leftHeaderContent: leftHeaderSlot.data
    property Component customBody: null
    property bool showNavRail: pages.length > 1
    property bool sidebarCollapsed: false

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
    }

    visible: true
    onClosing: Qt.quit()
    minimumWidth: 780
    minimumHeight: 520
    width: 1080
    height: 720
    color: Theme.surface
    title: appTitle

    Behavior on color { ColorAnimation { duration: 300; easing.type: Easing.OutCubic } }

    RowLayout {
        anchors {
            fill: parent
            margins: root.contentPadding
        }
        spacing: root.contentPadding

        Keys.onPressed: (event) => {
            if (root.pages.length > 1 && event.modifiers === Qt.ControlModifier) {
                if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Tab) {
                    root.currentPage = (root.currentPage + 1) % root.pages.length;
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Backtab) {
                    root.currentPage = (root.currentPage - 1 + root.pages.length) % root.pages.length;
                    event.accepted = true;
                }
            }
        }

        KansoSidebar {
            visible: root.showNavRail
            Layout.fillHeight: true
            collapsed: root.sidebarCollapsed
            items: root.pages
            currentIndex: root.currentPage
            onItemSelected: (idx) => root.currentPage = idx
            onToggleCollapsed: root.sidebarCollapsed = !root.sidebarCollapsed
        }

        // Raised Material 3 tonal surface (radius: 28, zero borders)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceContainerLow
            radius: Theme.radiusLarge
            clip: true

            Behavior on color { ColorAnimation { duration: 300; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                KansoHeaderBar {
                    visible: (root.showNavRail && root.sidebarCollapsed)
                        || leftHeaderSlot.children.length > 0
                        || extraHeaderSlot.children.length > 0
                    showSidebarToggle: root.showNavRail && root.sidebarCollapsed
                    onSidebarToggleClicked: root.sidebarCollapsed = false
                    leftContent: RowLayout {
                        id: leftHeaderSlot
                        spacing: 8
                    }
                    rightContent: RowLayout {
                        id: extraHeaderSlot
                        spacing: 8
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Loader {
                        id: pageLoader
                        anchors.fill: parent
                        opacity: 1.0
                        active: Config.ready

                        Component.onCompleted: {
                            if (root.customBody) {
                                sourceComponent = root.customBody;
                            } else if (root.pages.length > 0) {
                                sourceComponent = root.pages[root.currentPage].component;
                            }
                        }

                        Connections {
                            target: root
                            function onCurrentPageChanged() {
                                if (!root.customBody && root.pages.length > 0) {
                                    switchAnim.complete();
                                    switchAnim.start();
                                }
                            }
                        }

                        SequentialAnimation {
                            id: switchAnim
                            NumberAnimation {
                                target: pageLoader
                                property: "opacity"
                                from: 1.0; to: 0.0
                                duration: KansoMotion.durationCrossFade
                                easing.type: Easing.OutQuad
                            }
                            PropertyAction {
                                target: pageLoader
                                property: "sourceComponent"
                                value: root.pages.length > 0 ? root.pages[root.currentPage].component : null
                            }
                            NumberAnimation {
                                target: pageLoader
                                property: "opacity"
                                from: 0.0; to: 1.0
                                duration: KansoMotion.durationCrossFade
                                easing.type: Easing.OutQuad
                            }
                        }
                    }
                }
            }
        }
    }
}
