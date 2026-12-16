pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF

Item {
    id: root

    property bool panelExpanded: true
    property bool vitalsExpanded: true

    implicitWidth: 308
    implicitHeight: mainColumn.implicitHeight

    // Subtle entrance animation
    opacity: 0
    transform: Translate {
        id: entranceSlide
        x: 24
        Behavior on x {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(root)
        }
    }
    Behavior on opacity {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(root)
    }
    Component.onCompleted: {
        opacity = 1;
        entranceSlide.x = 0;
    }

    ColumnLayout {
        id: mainColumn
        width: root.width
        spacing: 10

        // Top header pill to collapse/expand all desktop widgets
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }

            Rectangle {
                id: togglePill
                implicitWidth: toggleRow.implicitWidth + 20
                implicitHeight: 32
                radius: Appearance.rounding.full
                color: toggleMouse.containsMouse
                    ? CF.ColorUtils.transparentize(Appearance.colors.colLayer1, 0.05)
                    : CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.14)
                border.width: 1
                border.color: CF.ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
                scale: toggleMouse.pressed ? 0.96 : (toggleMouse.containsMouse ? 1.02 : 1.0)

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(togglePill)
                }
                Behavior on scale {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(togglePill)
                }

                StyledRectangularShadow {
                    target: togglePill
                    opacity: 0.45
                }

                RowLayout {
                    id: toggleRow
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialSymbol {
                        text: "widgets"
                        iconSize: 16
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        text: root.panelExpanded ? "Widgets" : "Show Widgets"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnLayer0
                    }
                    MaterialSymbol {
                        text: "expand_more"
                        iconSize: 16
                        color: Appearance.colors.colSubtext
                        rotation: root.panelExpanded ? 180 : 0
                        Behavior on rotation {
                            animation: Appearance.animation.elementMove.numberAnimation.createObject(togglePill)
                        }
                    }
                }

                MouseArea {
                    id: toggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.panelExpanded = !root.panelExpanded
                }
            }
        }

        // Collapsible cards container
        Item {
            id: cardsClip
            Layout.fillWidth: true
            clip: true
            implicitHeight: root.panelExpanded ? cardsColumn.implicitHeight + 8 : 0
            opacity: root.panelExpanded ? 1 : 0
            scale: root.panelExpanded ? 1.0 : 0.96
            transformOrigin: Item.TopRight

            Behavior on implicitHeight {
                animation: Appearance.animation.elementMove.numberAnimation.createObject(cardsClip)
            }
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(cardsClip)
            }
            Behavior on scale {
                animation: Appearance.animation.elementMove.numberAnimation.createObject(cardsClip)
            }

            ColumnLayout {
                id: cardsColumn
                width: parent.width
                spacing: 12

                // 1. System Vitals Card
                Rectangle {
                    id: vitalsCard
                    Layout.fillWidth: true
                    implicitHeight: vitalsContent.implicitHeight + 28
                    radius: Appearance.rounding.large
                    color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.12)
                    border.width: 1
                    border.color: vitalsHover.hovered
                        ? CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                        : CF.ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
                    scale: vitalsHover.hovered ? 1.012 : 1.0

                    Behavior on implicitHeight {
                        animation: Appearance.animation.elementMove.numberAnimation.createObject(vitalsCard)
                    }
                    Behavior on border.color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(vitalsCard)
                    }
                    Behavior on scale {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(vitalsCard)
                    }

                    HoverHandler { id: vitalsHover }

                    StyledRectangularShadow {
                        target: vitalsCard
                        opacity: 0.5
                    }

                    ColumnLayout {
                        id: vitalsContent
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 14
                        }
                        spacing: 12

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                implicitWidth: 28
                                implicitHeight: 28
                                radius: Appearance.rounding.small
                                color: CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82)
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "monitoring"
                                    iconSize: 17
                                    color: Appearance.colors.colPrimary
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    text: "System Vitals"
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnLayer0
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: `CPU ${Math.round(ResourceUsage.cpuUsage * 100)}% · RAM ${Math.round(ResourceUsage.memoryUsedPercentage * 100)}%`
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            Item { Layout.fillWidth: true }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                onClicked: root.vitalsExpanded = !root.vitalsExpanded
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "expand_more"
                                        iconSize: 18
                                        color: Appearance.colors.colSubtext
                                        rotation: root.vitalsExpanded ? 180 : 0
                                        Behavior on rotation {
                                            animation: Appearance.animation.elementMove.numberAnimation.createObject(vitalsCard)
                                        }
                                    }
                                }
                            }
                        }

                        // Circular rings row
                        Item {
                            Layout.fillWidth: true
                            clip: true
                            implicitHeight: root.vitalsExpanded ? ringsRow.implicitHeight : 0
                            opacity: root.vitalsExpanded ? 1 : 0

                            Behavior on implicitHeight {
                                animation: Appearance.animation.elementMove.numberAnimation.createObject(vitalsCard)
                            }
                            Behavior on opacity {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(vitalsCard)
                            }

                            RowLayout {
                                id: ringsRow
                                width: parent.width
                                spacing: 8

                                // CPU Ring
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Item {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: 58
                                        implicitHeight: 58
                                        CircularProgress {
                                            anchors.centerIn: parent
                                            implicitSize: 58
                                            lineWidth: 5
                                            value: Math.max(0.02, Math.min(1, ResourceUsage.cpuUsage))
                                            colPrimary: Appearance.colors.colPrimary
                                            colSecondary: CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.82)
                                        }
                                        StyledText {
                                            anchors.centerIn: parent
                                            text: `${Math.round(ResourceUsage.cpuUsage * 100)}%`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnLayer0
                                        }
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "CPU"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colSubtext
                                    }
                                }

                                // RAM Ring
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Item {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: 58
                                        implicitHeight: 58
                                        CircularProgress {
                                            anchors.centerIn: parent
                                            implicitSize: 58
                                            lineWidth: 5
                                            value: Math.max(0.02, Math.min(1, ResourceUsage.memoryUsedPercentage))
                                            colPrimary: Appearance.colors.colSecondary
                                            colSecondary: CF.ColorUtils.transparentize(Appearance.colors.colSecondary, 0.82)
                                        }
                                        StyledText {
                                            anchors.centerIn: parent
                                            text: `${Math.round(ResourceUsage.memoryUsedPercentage * 100)}%`
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnLayer0
                                        }
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: "Memory"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colSubtext
                                    }
                                }

                                // Battery Ring
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Item {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: 58
                                        implicitHeight: 58
                                        CircularProgress {
                                            anchors.centerIn: parent
                                            implicitSize: 58
                                            lineWidth: 5
                                            value: Battery.available ? Math.max(0.02, Math.min(1, Battery.percentage)) : 1.0
                                            colPrimary: Battery.isLow ? Appearance.colors.colError : Appearance.colors.colTertiary
                                            colSecondary: CF.ColorUtils.transparentize(Battery.isLow ? Appearance.colors.colError : Appearance.colors.colTertiary, 0.82)
                                        }
                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 1
                                            MaterialSymbol {
                                                visible: Battery.isCharging
                                                text: "bolt"
                                                iconSize: 12
                                                color: Appearance.colors.colTertiary
                                            }
                                            StyledText {
                                                text: Battery.available ? `${Math.round(Battery.percentage * 100)}%` : "AC"
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer0
                                            }
                                        }
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: Battery.isCharging ? "Charging" : "Battery"
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }

                        // Quick actions footer
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            visible: root.vitalsExpanded

                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: 30
                                buttonRadius: Appearance.rounding.normal
                                colBackground: CF.ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                                onClicked: Hyprland.dispatch("exec kanso-monitor")
                                contentItem: Item {
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        MaterialSymbol {
                                            Layout.alignment: Qt.AlignVCenter
                                            text: "speed"
                                            iconSize: 15
                                            color: Appearance.colors.colPrimary
                                        }
                                        StyledText {
                                            Layout.alignment: Qt.AlignVCenter
                                            text: "Open Monitor"
                                            font.pixelSize: Appearance.font.pixelSize.smallest
                                            font.weight: Font.Medium
                                            color: Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 32
                                implicitHeight: 30
                                buttonRadius: Appearance.rounding.normal
                                colBackground: CF.ColorUtils.transparentize(Appearance.colors.colLayer1, 0.25)
                                onClicked: Hyprland.dispatch("exec kanso-settings-ui")
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "tune"
                                        iconSize: 15
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }

                // 2. Media Player Card
                Rectangle {
                    id: mediaCard
                    Layout.fillWidth: true
                    implicitHeight: mediaContent.implicitHeight + 28
                    radius: Appearance.rounding.large
                    color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.12)
                    border.width: 1
                    border.color: mediaHover.hovered
                        ? CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                        : CF.ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
                    scale: mediaHover.hovered ? 1.012 : 1.0

                    Behavior on implicitHeight {
                        animation: Appearance.animation.elementMove.numberAnimation.createObject(mediaCard)
                    }
                    Behavior on border.color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(mediaCard)
                    }
                    Behavior on scale {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(mediaCard)
                    }

                    HoverHandler { id: mediaHover }

                    StyledRectangularShadow {
                        target: mediaCard
                        opacity: 0.5
                    }

                    RowLayout {
                        id: mediaContent
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 14
                        }
                        spacing: 12

                        // Album art / music icon badge
                        Rectangle {
                            implicitWidth: 46
                            implicitHeight: 46
                            radius: MprisController.isPlaying ? Appearance.rounding.normal : Appearance.rounding.full
                            color: CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.80)
                            clip: true

                            Behavior on radius {
                                animation: Appearance.animation.elementMove.numberAnimation.createObject(mediaCard)
                            }

                            Image {
                                anchors.fill: parent
                                source: MprisController.activePlayer?.trackArtUrl ?? ""
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready && (MprisController.activePlayer?.trackArtUrl ?? "") !== ""
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: MprisController.isPlaying ? "graphic_eq" : "music_note"
                                iconSize: 22
                                color: Appearance.colors.colPrimary
                                visible: !(MprisController.activePlayer?.trackArtUrl ?? "")
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: MprisController.activePlayer?.trackTitle || "No Media Playing"
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: MprisController.activePlayer?.trackArtist || "Play audio to control here"
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }

                        // Controls
                        RowLayout {
                            spacing: 4

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                enabled: MprisController.canGoPrevious
                                opacity: enabled ? 1.0 : 0.35
                                onClicked: MprisController.previous()
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "skip_previous"
                                        iconSize: 18
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 34
                                implicitHeight: 34
                                buttonRadius: MprisController.isPlaying ? Appearance.rounding.normal : Appearance.rounding.full
                                colBackground: Appearance.colors.colPrimary
                                pointingHandCursor: MprisController.activePlayer !== null
                                opacity: MprisController.activePlayer !== null ? 1.0 : 0.45
                                onClicked: { if (MprisController.activePlayer) MprisController.togglePlaying(); }

                                Behavior on buttonRadius {
                                    animation: Appearance.animation.elementMove.numberAnimation.createObject(mediaCard)
                                }

                                contentItem: Item {
                                    Canvas {
                                        id: playPauseCanvas
                                        anchors.centerIn: parent
                                        width: 16
                                        height: 16
                                        readonly property bool playing: MprisController.isPlaying
                                        readonly property color iconColor: Appearance.colors.colOnPrimary
                                        onPlayingChanged: requestPaint()
                                        onIconColorChanged: requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d");
                                            ctx.reset();
                                            ctx.clearRect(0, 0, width, height);
                                            ctx.fillStyle = String(iconColor);
                                            if (playing) {
                                                const barW = 3.2;
                                                const barH = 11.2;
                                                const gap = 3.2;
                                                const x1 = (width - (barW * 2 + gap)) / 2;
                                                const x2 = x1 + barW + gap;
                                                const y = (height - barH) / 2;
                                                ctx.beginPath();
                                                ctx.roundedRect(x1, y, barW, barH, 1.2, 1.2);
                                                ctx.roundedRect(x2, y, barW, barH, 1.2, 1.2);
                                                ctx.fill();
                                            } else {
                                                // Optically and mathematically centered equilateral Play triangle inside 16x16 box
                                                ctx.lineJoin = "round";
                                                ctx.lineWidth = 1.6;
                                                ctx.strokeStyle = String(iconColor);
                                                ctx.beginPath();
                                                ctx.moveTo(4.6, 3.0);
                                                ctx.lineTo(13.2, 8.0);
                                                ctx.lineTo(4.6, 13.0);
                                                ctx.closePath();
                                                ctx.fill();
                                                ctx.stroke();
                                            }
                                        }
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: Appearance.rounding.full
                                colBackground: "transparent"
                                enabled: MprisController.canGoNext
                                opacity: enabled ? 1.0 : 0.35
                                onClicked: MprisController.next()
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: "skip_next"
                                        iconSize: 18
                                        color: Appearance.colors.colOnLayer0
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. Quick Tasks (Todo) Card
                Rectangle {
                    id: todoCard
                    Layout.fillWidth: true
                    implicitHeight: todoContent.implicitHeight + 28
                    radius: Appearance.rounding.large
                    color: CF.ColorUtils.transparentize(Appearance.colors.colLayer0, 0.12)
                    border.width: 1
                    border.color: todoHover.hovered
                        ? CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.55)
                        : CF.ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
                    scale: todoHover.hovered ? 1.012 : 1.0

                    Behavior on implicitHeight {
                        animation: Appearance.animation.elementMove.numberAnimation.createObject(todoCard)
                    }
                    Behavior on border.color {
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(todoCard)
                    }
                    Behavior on scale {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(todoCard)
                    }

                    HoverHandler { id: todoHover }

                    StyledRectangularShadow {
                        target: todoCard
                        opacity: 0.5
                    }

                    ColumnLayout {
                        id: todoContent
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 14
                        }
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                implicitWidth: 26
                                implicitHeight: 26
                                radius: Appearance.rounding.small
                                color: CF.ColorUtils.transparentize(Appearance.colors.colTertiary, 0.82)
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "checklist"
                                    iconSize: 16
                                    color: Appearance.colors.colTertiary
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "Quick Tasks"
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer0
                            }

                            StyledText {
                                text: `${Todo.list.filter(t => !t.done).length} open`
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }

                        StyledText {
                            visible: Todo.list.length === 0
                            Layout.fillWidth: true
                            text: "All caught up — open Sidebar to add tasks"
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.WordWrap
                        }

                        Repeater {
                            model: Math.min(4, Todo.list.length)
                            delegate: RowLayout {
                                required property int index
                                readonly property var itemData: Todo.list[index]
                                Layout.fillWidth: true
                                spacing: 8

                                RippleButton {
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    buttonRadius: Appearance.rounding.small
                                    colBackground: "transparent"
                                    onClicked: {
                                        if (itemData.done) Todo.markUnfinished(index);
                                        else Todo.markDone(index);
                                    }
                                    contentItem: Item {
                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            text: itemData?.done ? "check_box" : "check_box_outline_blank"
                                            iconSize: 18
                                            color: itemData?.done ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: itemData?.content ?? ""
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.strikeout: itemData?.done ?? false
                                    color: itemData?.done ? Appearance.colors.colSubtext : Appearance.colors.colOnLayer0
                                    opacity: itemData?.done ? 0.6 : 1.0
                                    Behavior on opacity {
                                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(todoCard)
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
