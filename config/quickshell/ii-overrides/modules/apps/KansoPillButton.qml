import QtQuick
import QtQuick.Templates as T
import qs.modules.common.widgets

T.Button {
    id: control
    enum Variant { Filled, Tonal, Outlined, Text, Danger }
    property int variant: KansoPillButton.Variant.Filled
    property string iconSource: ""
    property string materialIcon: ""

    readonly property color fgColor: {
        if (control.variant === KansoPillButton.Variant.Filled) return Theme.onPrimary;
        if (control.variant === KansoPillButton.Variant.Danger) return Theme.onErrorContainer;
        if (control.variant === KansoPillButton.Variant.Tonal) return Theme.onSecondaryContainer;
        return Theme.primary;
    }

    implicitWidth: Math.max(38, contentRow.implicitWidth + leftPadding + rightPadding)
    implicitHeight: 38
    leftPadding: text.length > 0 ? 20 : 10
    rightPadding: text.length > 0 ? 20 : 10
    topPadding: 0
    bottomPadding: 0
    opacity: enabled ? 1.0 : 0.45

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    contentItem: Item {
        implicitWidth: contentRow.implicitWidth
        implicitHeight: contentRow.implicitHeight

        Row {
            id: contentRow
            anchors.centerIn: parent
            spacing: 8

            Image {
                source: control.iconSource
                visible: control.iconSource !== ""
                width: 18
                height: 18
                anchors.verticalCenter: parent.verticalCenter
            }

            MaterialSymbol {
                visible: control.iconSource === "" && control.materialIcon !== ""
                text: control.materialIcon
                iconSize: 18
                anchors.verticalCenter: parent.verticalCenter
                color: control.fgColor
            }

            Text {
                visible: control.text !== ""
                text: control.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.labelLarge
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                anchors.verticalCenter: parent.verticalCenter
                color: control.fgColor
            }
        }
    }

    background: Rectangle {
        radius: 19
        color: {
            if (control.variant === KansoPillButton.Variant.Filled)
                return control.hovered ? Qt.lighter(Theme.primary, 1.06) : Theme.primary;
            if (control.variant === KansoPillButton.Variant.Danger)
                return control.hovered ? Qt.lighter(Theme.errorContainer, 1.15) : Theme.errorContainer;
            if (control.variant === KansoPillButton.Variant.Tonal)
                return control.hovered ? Qt.lighter(Theme.secondaryContainer, 1.10) : Theme.secondaryContainer;
            if (control.hovered)
                return Qt.alpha(Theme.onSurface, 0.08);
            return "transparent";
        }
        border.color: control.variant === KansoPillButton.Variant.Outlined ? Theme.outlineVariant : "transparent"
        border.width: control.variant === KansoPillButton.Variant.Outlined ? 1 : 0
        Behavior on color { ColorAnimation { duration: 140 } }

        KansoRipple {
            anchors.fill: parent
            pressed: control.pressed
            targetRadius: 19
            rippleColor: control.fgColor
        }
    }
}
