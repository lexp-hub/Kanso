pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF

Item {
    id: root

    readonly property var cfg: Config.options.background.widgets.extra
    readonly property bool panelExpanded: Config.options.background.widgets.panel.expanded

    // Parse simple CSS-like overrides: "bg=#2e3440; border=#4c566a; accent=#88c0d0; radius=18; opacity=1.0"
    function parseStyleValue(key) {
        const raw = (cfg.customStyle || "").trim();
        if (!raw) return "";
        const parts = raw.split(";");
        for (let i = 0; i < parts.length; i++) {
            const idx = parts[i].indexOf("=");
            if (idx > 0) {
                const k = parts[i].slice(0, idx).trim().toLowerCase();
                const v = parts[i].slice(idx + 1).trim();
                if (k === key) return v;
            }
        }
        return "";
    }

    readonly property string customBg: parseStyleValue("bg")
    readonly property string customBorder: parseStyleValue("border")
    readonly property string customAccent: parseStyleValue("accent")
    readonly property string customRadiusStr: parseStyleValue("radius")
    readonly property string customOpacityStr: parseStyleValue("opacity")

    readonly property int cardRadius: {
        const parsed = parseInt(customRadiusStr);
        return (!isNaN(parsed) && parsed >= 0) ? parsed : cfg.cornerRadius;
    }

    readonly property real cardTransparency: {
        const op = parseFloat(customOpacityStr);
        if (!isNaN(op) && op >= 0 && op <= 1) return 1.0 - op;
        return cfg.opaque ? 0.0 : Math.max(0.0, Math.min(0.85, cfg.transparency));
    }

    readonly property color cardBgColor: {
        const base = customBg ? Qt.color(customBg) : Appearance.colors.colLayer0;
        return cardTransparency <= 0.001 ? base : CF.ColorUtils.transparentize(base, cardTransparency);
    }

    readonly property color cardBorderColor: customBorder
        ? Qt.color(customBorder)
        : CF.ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

    readonly property color accentColor: customAccent ? Qt.color(customAccent) : Appearance.colors.colPrimary

    property real diskUsedRatio: 0.0
    property string diskUsedText: "--"
    property string diskTotalText: "--"
    property int remainingSec: Math.max(1, cfg.focusMinutes) * 60
    property bool timerRunning: false

    readonly property real volumeVal: Audio.sink?.audio?.volume ?? 0
    readonly property bool volumeMuted: Audio.sink?.audio?.muted ?? false

    function formatTimer(sec) {
        const m = Math.floor(sec / 60);
        const s = sec % 60;
        return `${m < 10 ? "0" : ""}${m}:${s < 10 ? "0" : ""}${s}`;
    }

    Connections {
        target: cfg
        function onFocusMinutesChanged() {
            if (!root.timerRunning) {
                root.remainingSec = Math.max(1, cfg.focusMinutes) * 60;
            }
        }
    }

    implicitWidth: 308
    implicitHeight: cardsClip.implicitHeight

    Component.onCompleted: {
        diskProc.running = true;
    }

    Timer {
        interval: 30000
        running: cfg.enable && cfg.showStorage
        repeat: true
        onTriggered: {
            diskProc.running = false;
            diskProc.running = true;
        }
    }

    Process {
        id: diskProc
        command: ["sh", "-c", "df -B1 --output=used,size / | tail -n 1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(/\s+/);
                if (parts.length >= 2) {
                    const used = parseFloat(parts[0]);
                    const total = parseFloat(parts[1]);
                    if (total > 0) {
                        root.diskUsedRatio = Math.max(0, Math.min(1, used / total));
                        root.diskUsedText = (used / (1024 * 1024 * 1024)).toFixed(0) + " GB";
                        root.diskTotalText = (total / (1024 * 1024 * 1024)).toFixed(0) + " GB";
                    }
                }
            }
        }
    }

    Timer {
        interval: 1000
        running: root.timerRunning
        repeat: true
        onTriggered: {
            if (root.remainingSec > 0) {
                root.remainingSec -= 1;
            } else {
                root.timerRunning = false;
            }
        }
    }

    component ExtraCard: Rectangle {
        id: cardRoot
        property bool hovered: cardHover.hovered
        Layout.fillWidth: true
        radius: root.cardRadius
        color: root.cardBgColor
        border.width: 1
        border.color: hovered
            ? CF.ColorUtils.transparentize(root.accentColor, 0.45)
            : root.cardBorderColor
        scale: hovered ? 1.012 : 1.0

        Behavior on border.color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(cardRoot)
        }
        Behavior on scale {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(cardRoot)
        }

        HoverHandler { id: cardHover }

        StyledRectangularShadow {
            target: cardRoot
            opacity: 0.5
        }
    }

    component QuickTile: RippleButton {
        required property string iconName
        required property string labelText
        required property string cmdText

        Layout.fillWidth: true
        implicitHeight: 54
        buttonRadius: Appearance.rounding.normal
        colBackground: Appearance.colors.colLayer1
        onClicked: {
            if (cmdText && cmdText.trim().length > 0) {
                Quickshell.execDetached(["sh", "-c", cmdText]);
            }
        }
        contentItem: Item {
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 3
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: iconName || "apps"
                    iconSize: 19
                    color: root.accentColor
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: labelText || "App"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnLayer0
                }
            }
        }
    }

    Item {
        id: cardsClip
        width: root.width
        implicitHeight: root.panelExpanded ? cardsColumn.implicitHeight : 0
        height: implicitHeight
        opacity: root.panelExpanded ? 1 : 0
        visible: height > 1
        clip: true

        Behavior on implicitHeight {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(cardsClip)
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(cardsClip)
        }

        ColumnLayout {
            id: cardsColumn
            width: cardsClip.width
            spacing: 12

            // 1. Storage & Network Card
            ExtraCard {
                visible: root.cfg.showStorage
                implicitHeight: storageContent.implicitHeight + 28

                ColumnLayout {
                    id: storageContent
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 14
                    }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 28
                            radius: 9
                            color: CF.ColorUtils.transparentize(root.accentColor, 0.85)
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "hard_drive"
                                iconSize: 17
                                color: root.accentColor
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                text: "Storage & Network"
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                text: `${root.diskUsedText} / ${root.diskTotalText} used`
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }

                        StyledText {
                            text: `${Math.round(root.diskUsedRatio * 100)}%`
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Bold
                            color: root.accentColor
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 7
                        radius: Appearance.rounding.full
                        color: Appearance.colors.colLayer1

                        Rectangle {
                            width: Math.max(7, parent.width * root.diskUsedRatio)
                            height: parent.height
                            radius: Appearance.rounding.full
                            color: root.diskUsedRatio > 0.85 ? Appearance.colors.colError : root.accentColor
                            Behavior on width {
                                animation: Appearance.animation.elementMove.numberAnimation.createObject(cardsClip)
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5
                            MaterialSymbol {
                                text: Network.materialSymbol || "wifi"
                                iconSize: 15
                                color: Network.wifiEnabled || Network.ethernet ? root.accentColor : Appearance.colors.colSubtext
                            }
                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: Network.ethernet ? "Ethernet" : (Network.networkName || (Network.wifiEnabled ? "Wi-Fi Ready" : "Offline"))
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }

                        RowLayout {
                            spacing: 4
                            MaterialSymbol {
                                text: "schedule"
                                iconSize: 14
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: DateTime.uptime
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }

            // 2. Quick Apps Card (fully customizable labels, icons, commands)
            ExtraCard {
                visible: root.cfg.showQuickApps
                implicitHeight: appsContent.implicitHeight + 28

                ColumnLayout {
                    id: appsContent
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 14
                    }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 28
                            radius: 9
                            color: CF.ColorUtils.transparentize(root.accentColor, 0.85)
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "apps"
                                iconSize: 17
                                color: root.accentColor
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: "Quick Apps"
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer0
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 8
                        rowSpacing: 8

                        QuickTile { labelText: root.cfg.app1Label; iconName: root.cfg.app1Icon; cmdText: root.cfg.app1Cmd }
                        QuickTile { labelText: root.cfg.app2Label; iconName: root.cfg.app2Icon; cmdText: root.cfg.app2Cmd }
                        QuickTile { labelText: root.cfg.app3Label; iconName: root.cfg.app3Icon; cmdText: root.cfg.app3Cmd }
                        QuickTile { labelText: root.cfg.app4Label; iconName: root.cfg.app4Icon; cmdText: root.cfg.app4Cmd }
                        QuickTile { labelText: root.cfg.app5Label; iconName: root.cfg.app5Icon; cmdText: root.cfg.app5Cmd }
                        QuickTile { labelText: root.cfg.app6Label; iconName: root.cfg.app6Icon; cmdText: root.cfg.app6Cmd }
                    }
                }
            }

            // 3. Focus Timer & Quick Audio Card
            ExtraCard {
                visible: root.cfg.showFocus
                implicitHeight: focusContent.implicitHeight + 28

                ColumnLayout {
                    id: focusContent
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 14
                    }
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitWidth: 28
                            implicitHeight: 28
                            radius: 9
                            color: CF.ColorUtils.transparentize(root.accentColor, 0.85)
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: root.timerRunning ? "timelapse" : "timer"
                                iconSize: 17
                                color: root.accentColor
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                text: root.timerRunning ? "Focus Active" : "Focus Timer"
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer0
                            }
                            StyledText {
                                text: DateTime.collapsedCalendarFormat
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                            }
                        }

                        StyledText {
                            text: root.formatTimer(root.remainingSec)
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Bold
                            color: root.timerRunning ? root.accentColor : Appearance.colors.colOnLayer0
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        RippleButton {
                            Layout.fillWidth: true
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colLayer1
                            onClicked: root.timerRunning = !root.timerRunning
                            contentItem: Item {
                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 5
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.timerRunning ? "pause" : "play_arrow"
                                        iconSize: 16
                                        color: root.accentColor
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.timerRunning ? "Pause" : "Start"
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
                            colBackground: Appearance.colors.colLayer1
                            onClicked: {
                                root.timerRunning = false;
                                root.remainingSec = Math.max(1, root.cfg.focusMinutes) * 60;
                            }
                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "restart_alt"
                                    iconSize: 15
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        RippleButton {
                            implicitWidth: 82
                            implicitHeight: 30
                            buttonRadius: Appearance.rounding.normal
                            colBackground: Appearance.colors.colLayer1
                            onClicked: {
                                if (Audio.sink?.audio) {
                                    Audio.sink.audio.muted = !Audio.sink.audio.muted;
                                }
                            }
                            contentItem: Item {
                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.volumeMuted ? "volume_off" : "volume_up"
                                        iconSize: 15
                                        color: root.volumeMuted ? Appearance.colors.colError : root.accentColor
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.volumeMuted ? "Mute" : `${Math.round(root.volumeVal * 100)}%`
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        color: Appearance.colors.colOnLayer0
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
