//@ pragma UseQApplication
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF

ApplicationWindow {
    id: root
    property string appTitle: "kansoDE App"
    property var pages: [] // [{ name, icon, component }]
    property int currentPage: 0
    property real contentPadding: 8
    property alias extraHeaderContent: extraHeaderSlot.data
    property Component customBody: null
    property bool showNavRail: pages.length > 1

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
    }

    visible: true
    onClosing: Qt.quit()
    minimumWidth: 780
    minimumHeight: 520
    width: 1080
    height: 720
    color: Appearance.m3colors.m3surface
    title: appTitle

    Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

    ColumnLayout {
        anchors {
            fill: parent
            margins: contentPadding
        }
        spacing: contentPadding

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

        // Extra header actions only (no duplicate appTitle since hyprbars displays it)
        Item {
            visible: extraHeaderSlot.children.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: false
            implicitHeight: visible ? 38 : 0

            RowLayout {
                id: extraHeaderSlot
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 12
                spacing: 6
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: contentPadding

            // NavigationRail identical to settings.qml
            Item {
                id: navRailWrapper
                visible: root.showNavRail
                Layout.fillHeight: true
                Layout.margins: 4
                clip: true
                implicitWidth: navRail.expanded ? Math.max(204, navTabArray.implicitWidth + 8) : 56
                Behavior on implicitWidth {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                NavigationRail {
                    id: navRail
                    anchors.fill: parent
                    spacing: 10
                    expanded: root.width > 860

                    NavigationRailExpandButton {
                        focus: root.visible
                    }

                    StyledFlickable {
                        id: navScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 4
                        clip: true
                        contentWidth: width
                        contentHeight: navTabArray.implicitHeight + 8

                        NavigationRailTabArray {
                            id: navTabArray
                            width: navScroll.width
                            currentIndex: root.currentPage
                            expanded: navRail.expanded
                            Repeater {
                                model: root.pages
                                NavigationRailButton {
                                    required property int index
                                    required property var modelData
                                    toggled: root.currentPage === index
                                    onPressed: root.currentPage = index
                                    expanded: navRail.expanded
                                    buttonIcon: modelData.icon
                                    buttonText: modelData.name
                                    showToggledHighlight: false
                                }
                            }
                        }
                    }
                }
            }

            // Raised Material 3 tonal surface (no thin border)
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: Appearance.m3colors.m3surfaceContainerLow
                radius: 28
                clip: true

                Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }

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
                            properties: "opacity"
                            from: 1; to: 0
                            duration: 100
                            easing.type: Appearance.animation.elementMoveExit.type
                            easing.bezierCurve: Appearance.animationCurves.emphasizedFirstHalf
                        }
                        ParallelAnimation {
                            PropertyAction {
                                target: pageLoader
                                property: "sourceComponent"
                                value: root.pages.length > 0 ? root.pages[root.currentPage].component : null
                            }
                            PropertyAction {
                                target: pageLoader
                                property: "anchors.topMargin"
                                value: 20
                            }
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: pageLoader
                                properties: "opacity"
                                from: 0; to: 1
                                duration: 200
                                easing.type: Appearance.animation.elementMoveEnter.type
                                easing.bezierCurve: Appearance.animationCurves.emphasizedLastHalf
                            }
                            NumberAnimation {
                                target: pageLoader
                                properties: "anchors.topMargin"
                                to: 0
                                duration: 200
                                easing.type: Appearance.animation.elementMoveEnter.type
                                easing.bezierCurve: Appearance.animationCurves.emphasizedLastHalf
                            }
                        }
                    }
                }
            }
        }
    }
}
