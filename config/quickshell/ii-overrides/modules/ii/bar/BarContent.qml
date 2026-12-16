import qs.modules.ii.bar.weather
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

Item { // Bar content region
    id: root

    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)
    property real useShortenedForm: (Appearance.sizes.barHellaShortenScreenWidthThreshold >= screen?.width) ? 2 : (Appearance.sizes.barShortenScreenWidthThreshold >= screen?.width) ? 1 : 0
    readonly property int centerSideModuleWidth: (useShortenedForm == 2) ? Appearance.sizes.barCenterSideModuleWidthHellaShortened : (useShortenedForm == 1) ? Appearance.sizes.barCenterSideModuleWidthShortened : Appearance.sizes.barCenterSideModuleWidth

    component VerticalBarSeparator: Rectangle {
        Layout.topMargin: Appearance.sizes.baseBarHeight / 3
        Layout.bottomMargin: Appearance.sizes.baseBarHeight / 3
        Layout.fillHeight: true
        implicitWidth: 1
        color: Appearance.colors.colOutlineVariant
    }

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 1 && Config.options.bar.floatStyleShadow
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
        }
    }
    // Background
    Rectangle {
        id: barBackground
        anchors {
            fill: parent
            margins: Config.options.bar.cornerStyle === 1 ? (Appearance.sizes.hyprlandGapsOut) : 0 // idk why but +1 is needed
        }
        color: Config.options.bar.showBackground ? Appearance.colors.colLayer0 : "transparent"
        radius: Config.options.bar.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: Config.options.bar.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border
    }

    FocusedScrollMouseArea { // Left side | scroll to change brightness
        id: barLeftSideMouseArea

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: parent.left
            right: middleSection.left
        }
        implicitWidth: leftSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        onScrollDown: Brightness.decreaseBrightness()
        onScrollUp: Brightness.increaseBrightness()
        onMovedAway: GlobalStates.osdBrightnessOpen = false
        onPressed: event => {
            if (event.button === Qt.LeftButton)
                GlobalStates.sidebarLeftOpen = !GlobalStates.sidebarLeftOpen;
        }

        // Visual content
        ScrollHint {
            reveal: barLeftSideMouseArea.hovered
            icon: Hyprsunset.gamma === 100 ? "light_mode" : "wb_twilight"
            tooltipText: Translation.tr("Scroll to change brightness")
            side: "left"
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        RowLayout {
            id: leftSectionRowLayout
            anchors.fill: parent
            spacing: 0

            LeftSidebarButton { // Left sidebar button
                id: leftSidebarButton
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: Appearance.rounding.screenRounding
                colBackground: barLeftSideMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
            }

            ActiveWindow {
                Layout.leftMargin: 10 + (leftSidebarButton.visible ? 0 : Appearance.rounding.screenRounding)
                Layout.rightMargin: Appearance.rounding.screenRounding
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.useShortenedForm === 0
            }
        }
    }

    Row { // Middle section
        id: middleSection
        anchors {
            top: parent.top
            bottom: parent.bottom
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 4

        BarGroup {
            id: leftCenterGroup
            anchors.verticalCenter: parent.verticalCenter
            padding: 8

            Resources {
                alwaysShowAllResources: root.useShortenedForm === 2
                Layout.fillWidth: root.useShortenedForm === 2
            }

            Media {
                visible: root.useShortenedForm < 2
                Layout.maximumWidth: root.centerSideModuleWidth
            }
        }

        VerticalBarSeparator {
            visible: Config.options?.bar.borderless
        }

        BarGroup {
            id: middleCenterGroup
            anchors.verticalCenter: parent.verticalCenter
            padding: workspacesWidget.widgetPadding

            Workspaces {
                id: workspacesWidget
                Layout.fillHeight: true
                MouseArea {
                    // Right-click to toggle overview
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton

                    onPressed: event => {
                        if (event.button === Qt.RightButton) {
                            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                        }
                    }
                }
            }
        }

        BarGroup {
            id: snapLayoutGroup
            visible: Config.options?.bar.utilButtons.showSnapLayouts ?? true
            anchors.verticalCenter: parent.verticalCenter
            padding: 3
            RippleButton {
                implicitWidth: 28
                implicitHeight: 28
                buttonRadius: Appearance.rounding.full
                toggled: snapLayoutsPopup.show
                onClicked: snapLayoutsPopup.toggle()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "view_quilt"
                    iconSize: 17
                    color: snapLayoutsPopup.show ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer0
                }
                StyledToolTip {
                    text: Translation.tr("Snap Layouts")
                }
            }
        }

        BarGroup {
            id: utilButtonsGroup
            readonly property var defaultOrder: [
                "colorPicker", "googleLens", "screenSnip", "screenRecord",
                "ocr", "clipboard", "nightLight", "performanceProfile",
                "calculator", "micToggle", "darkMode", "keyboard"
            ]
            readonly property var visibleUtilIds: {
                const ub = Config.options?.bar.utilButtons;
                const rawOrder = (ub?.order && ub.order.length > 0) ? ub.order : defaultOrder;
                const out = [];
                for (let i = 0; i < rawOrder.length; i++) {
                    const id = rawOrder[i];
                    if (isUtilEnabled(id, ub)) out.push(id);
                }
                return out;
            }
            function isUtilEnabled(id, ub) {
                if (!ub) return true;
                switch (id) {
                    case "colorPicker": return ub.showColorPicker ?? true;
                    case "googleLens": return ub.showGoogleLens ?? true;
                    case "screenSnip": return ub.showScreenSnip ?? true;
                    case "screenRecord": return ub.showScreenRecord ?? true;
                    case "ocr": return ub.showOcr ?? true;
                    case "clipboard": return ub.showClipboard ?? true;
                    case "nightLight": return ub.showNightLight ?? true;
                    case "performanceProfile": return ub.showPerformanceProfileToggle ?? true;
                    case "calculator": return ub.showCalculator ?? true;
                    case "micToggle": return ub.showMicToggle ?? false;
                    case "darkMode": return ub.showDarkModeToggle ?? false;
                    case "keyboard": return ub.showKeyboardToggle ?? false;
                    default: return false;
                }
            }
            function triggerUtil(id) {
                switch (id) {
                    case "colorPicker": Quickshell.execDetached(["/home/lex/.local/bin/kanso-colorpick"]); break;
                    case "googleLens": Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "region", "search"]); break;
                    case "screenSnip": Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "region", "screenshot"]); break;
                    case "screenRecord": Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "region", "record"]); break;
                    case "ocr": Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "region", "ocr"]); break;
                    case "clipboard": Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "search", "clipboardToggle"]); break;
                    case "nightLight": Hyprsunset.toggleTemperature(); break;
                    case "performanceProfile":
                        if (PowerProfiles.hasPerformanceProfile) {
                            switch (PowerProfiles.profile) {
                                case PowerProfile.PowerSaver: PowerProfiles.profile = PowerProfile.Balanced; break;
                                case PowerProfile.Balanced: PowerProfiles.profile = PowerProfile.Performance; break;
                                case PowerProfile.Performance: PowerProfiles.profile = PowerProfile.PowerSaver; break;
                            }
                        } else {
                            PowerProfiles.profile = PowerProfiles.profile == PowerProfile.Balanced ? PowerProfile.PowerSaver : PowerProfile.Balanced;
                        }
                        break;
                    case "calculator": Quickshell.execDetached(["/home/lex/.local/bin/kanso-calc"]); break;
                    case "micToggle": Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_SOURCE@", "toggle"]); break;
                    case "darkMode":
                        if (Appearance.m3colors.darkmode) {
                            Quickshell.execDetached(["bash", "-c", `${Directories.wallpaperSwitchScriptPath} --mode light --noswitch`]);
                        } else {
                            Quickshell.execDetached(["bash", "-c", `${Directories.wallpaperSwitchScriptPath} --mode dark --noswitch`]);
                        }
                        break;
                    case "keyboard": GlobalStates.oskOpen = !GlobalStates.oskOpen; break;
                }
            }

            visible: root.useShortenedForm < 2 && visibleUtilIds.length > 0
            anchors.verticalCenter: parent.verticalCenter
            padding: 3

            Repeater {
                model: utilButtonsGroup.visibleUtilIds
                delegate: RippleButton {
                    id: uBtn
                    required property string modelData
                    readonly property string idKey: modelData
                    readonly property bool isToggled: (idKey === "nightLight" && Hyprsunset.temperatureActive)
                        || (idKey === "performanceProfile" && PowerProfiles.profile !== PowerProfile.Balanced)
                        || (idKey === "micToggle" && (Audio.source?.audio?.muted ?? false))
                        || (idKey === "keyboard" && GlobalStates.oskOpen)
                    readonly property bool isAccentIcon: idKey === "colorPicker" || idKey === "googleLens"
                    readonly property string iconName: {
                        switch (idKey) {
                            case "colorPicker": return "colorize";
                            case "googleLens": return "image_search";
                            case "screenSnip": return "screenshot_region";
                            case "screenRecord": return "videocam";
                            case "ocr": return "text_fields";
                            case "clipboard": return "content_paste";
                            case "nightLight": return Hyprsunset.temperatureActive ? "bedtime" : "wb_twilight";
                            case "performanceProfile":
                                switch (PowerProfiles.profile) {
                                    case PowerProfile.PowerSaver: return "energy_savings_leaf";
                                    case PowerProfile.Balanced: return "airwave";
                                    case PowerProfile.Performance: return "local_fire_department";
                                    default: return "airwave";
                                }
                            case "calculator": return "calculate";
                            case "micToggle": return (Audio.source?.audio?.muted ?? false) ? "mic_off" : "mic";
                            case "darkMode": return Appearance.m3colors.darkmode ? "light_mode" : "dark_mode";
                            case "keyboard": return "keyboard";
                            default: return "apps";
                        }
                    }
                    readonly property string tipText: {
                        switch (idKey) {
                            case "colorPicker": return Translation.tr("Color Picker (HEX / RGB / HSL)");
                            case "googleLens": return Translation.tr("Google Lens (Search Screen)");
                            case "screenSnip": return Translation.tr("Screenshot Region");
                            case "screenRecord": return Translation.tr("Record Screen Region");
                            case "ocr": return Translation.tr("Extract Text (OCR)");
                            case "clipboard": return Translation.tr("Clipboard History");
                            case "nightLight": return Translation.tr("Toggle Night Light");
                            case "performanceProfile": return Translation.tr("Cycle Power Profile");
                            case "calculator": return Translation.tr("Calculator");
                            case "micToggle": return Translation.tr("Toggle Microphone Mute");
                            case "darkMode": return Translation.tr("Toggle Dark / Light Mode");
                            case "keyboard": return Translation.tr("On-Screen Keyboard");
                            default: return "";
                        }
                    }

                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: Appearance.rounding.full
                    toggled: isToggled
                    onClicked: utilButtonsGroup.triggerUtil(idKey)
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: uBtn.iconName
                        iconSize: 17
                        color: uBtn.isToggled
                            ? Appearance.m3colors.m3onPrimary
                            : (uBtn.isAccentIcon ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0)
                    }
                    StyledToolTip {
                        text: uBtn.tipText
                    }
                }
            }
        }

        SnapLayoutsPopup {
            id: snapLayoutsPopup
        }

        SnapPreview {}

        VerticalBarSeparator {
            visible: Config.options?.bar.borderless
        }

        MouseArea {
            id: rightCenterGroup
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: rightCenterGroupContent.implicitWidth
            implicitHeight: rightCenterGroupContent.implicitHeight

            onPressed: {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }

            BarGroup {
                id: rightCenterGroupContent
                anchors.fill: parent
                padding: 10

                ClockWidget {
                    showDate: (Config.options.bar.verbose && root.useShortenedForm < 2)
                    Layout.alignment: Qt.AlignVCenter
                }

                UtilButtons {
                    visible: false
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }
    }

    FocusedScrollMouseArea { // Right side | scroll to change volume
        id: barRightSideMouseArea

        anchors {
            top: parent.top
            bottom: parent.bottom
            left: middleSection.right
            leftMargin: 8
            right: parent.right
        }
        implicitWidth: rightSectionRowLayout.implicitWidth
        implicitHeight: Appearance.sizes.baseBarHeight

        onScrollDown: Audio.decrementVolume();
        onScrollUp: Audio.incrementVolume();
        onMovedAway: GlobalStates.osdVolumeOpen = false;
        onPressed: event => {
            if (event.button === Qt.LeftButton) {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }
        }

        // Visual content
        ScrollHint {
            reveal: barRightSideMouseArea.hovered
            icon: "volume_up"
            tooltipText: Translation.tr("Scroll to change volume")
            side: "right"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
        }

        RowLayout {
            id: rightSectionRowLayout
            anchors.fill: parent
            spacing: 5
            layoutDirection: Qt.RightToLeft

            RippleButton { // Power / Session quick button
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                Layout.rightMargin: Appearance.rounding.screenRounding
                implicitWidth: 32
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                colBackground: ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: GlobalStates.sessionOpen = true
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "power_settings_new"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer0
                }
            }

            BarGroup { // Battery pill in place of Volume pill
                visible: Battery.available
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                padding: 8
                BatteryIndicator {
                    implicitHeight: Appearance.sizes.baseBarHeight - 8
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            RippleButton { // Right sidebar button
                id: rightSidebarButton

                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                Layout.fillWidth: false

                implicitWidth: indicatorsRowLayout.implicitWidth + 10 * 2
                implicitHeight: indicatorsRowLayout.implicitHeight + 5 * 2

                buttonRadius: Appearance.rounding.full
                colBackground: barRightSideMouseArea.hovered ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colRipple: Appearance.colors.colLayer1Active
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                colRippleToggled: Appearance.colors.colSecondaryContainerActive
                toggled: GlobalStates.sidebarRightOpen
                property color colText: toggled ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colOnLayer0

                Behavior on colText {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                onPressed: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                RowLayout {
                    id: indicatorsRowLayout
                    anchors.centerIn: parent
                    property real realSpacing: 10
                    spacing: 0

                    Revealer {
                        reveal: true
                        Layout.fillHeight: true
                        Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                        Behavior on Layout.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        MaterialSymbol {
                            text: (Audio.sink?.audio?.muted ?? false) ? "volume_off" : "volume_up"
                            iconSize: Appearance.font.pixelSize.larger
                            color: rightSidebarButton.colText
                        }
                    }
                    Revealer {
                        reveal: Audio.source?.audio?.muted ?? false
                        Layout.fillHeight: true
                        Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                        Behavior on Layout.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        MaterialSymbol {
                            text: "mic_off"
                            iconSize: Appearance.font.pixelSize.larger
                            color: rightSidebarButton.colText
                        }
                    }
                    HyprlandXkbIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.rightMargin: indicatorsRowLayout.realSpacing
                        color: rightSidebarButton.colText
                    }
                    Revealer {
                        reveal: Notifications.silent || Notifications.unread > 0
                        Layout.fillHeight: true
                        Layout.rightMargin: reveal ? indicatorsRowLayout.realSpacing : 0
                        implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                        implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                        Behavior on Layout.rightMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        NotificationUnreadCount {
                            id: notificationUnreadCount
                        }
                    }
                    MaterialSymbol {
                        text: Network.materialSymbol
                        iconSize: Appearance.font.pixelSize.larger
                        color: rightSidebarButton.colText
                    }
                    MaterialSymbol {
                        Layout.leftMargin: indicatorsRowLayout.realSpacing
                        visible: BluetoothStatus.available
                        text: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                        iconSize: Appearance.font.pixelSize.larger
                        color: rightSidebarButton.colText
                    }
                }
            }

            SysTray {
                visible: root.useShortenedForm === 0
                Layout.fillWidth: false
                Layout.fillHeight: true
                invertSide: Config?.options.bar.bottom
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            // Weather
            Loader {
                Layout.leftMargin: 4
                active: Config.options.bar.weather.enable

                sourceComponent: BarGroup {
                    WeatherBar {}
                }
            }
        }
    }
}
