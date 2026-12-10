//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Calculator"
    width: 480
    height: 620
    minimumWidth: 420
    minimumHeight: 540
    showNavRail: false

    property string expr: ""
    property string result: "0"
    property var history: []

    function press(ch) {
        if (ch === "C") { expr = ""; result = "0"; return; }
        if (ch === "⌫") { expr = expr.slice(0, -1); return; }
        if (ch === "=") {
            if (!expr) return;
            try {
                const safe = expr.replace(/×/g, "*").replace(/÷/g, "/").replace(/[^0-9+\-*/().% ]/g, "");
                const val = Function('"use strict";return (' + safe + ')')();
                if (val !== undefined && !isNaN(val)) {
                    const resStr = Number.isInteger(val) ? String(val) : String(parseFloat(val.toFixed(8)));
                    let h = history.slice();
                    h.unshift(`${expr} = ${resStr}`);
                    if (h.length > 20) h.pop();
                    history = h;
                    result = resStr;
                    expr = resStr;
                }
            } catch (e) {
                result = "Error";
            }
            return;
        }
        expr += ch;
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                if (e.key >= Qt.Key_0 && e.key <= Qt.Key_9) { root.press(e.text); e.accepted = true; }
                else if (["+", "-", "*", "/", "(", ")", ".", "%"].includes(e.text)) { root.press(e.text); e.accepted = true; }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { root.press("="); e.accepted = true; }
                else if (e.key === Qt.Key_Backspace) { root.press("⌫"); e.accepted = true; }
                else if (e.key === Qt.Key_Escape || e.key === Qt.Key_C) { root.press("C"); e.accepted = true; }
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 12

                Rectangle {
                    Layout.fillWidth: true; implicitHeight: 110
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 14; spacing: 4
                        StyledText {
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignRight
                            text: root.expr || " "
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.normal
                            elide: Text.ElideLeft
                        }
                        StyledText {
                            Layout.fillWidth: true; horizontalAlignment: Text.AlignRight
                            text: root.result
                            font.pixelSize: 32; font.weight: Font.Bold
                            color: Appearance.colors.colOnLayer0
                            elide: Text.ElideLeft
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    columns: 4; columnSpacing: 8; rowSpacing: 8
                    Repeater {
                        model: [
                            "C", "(", ")", "÷",
                            "7", "8", "9", "×",
                            "4", "5", "6", "-",
                            "1", "2", "3", "+",
                            "0", ".", "⌫", "="
                        ]
                        RippleButton {
                            required property string modelData
                            Layout.fillWidth: true; Layout.fillHeight: true
                            buttonRadius: Appearance.rounding.normal
                            colBackground: modelData === "=" ? Appearance.colors.colPrimary
                                : (["÷","×","-","+","C","(",")"].includes(modelData)
                                    ? Appearance.m3colors.m3surfaceContainerHighest
                                    : Appearance.m3colors.m3surfaceContainerHigh)
                            onClicked: root.press(modelData)
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: 18; font.weight: Font.Bold
                                color: modelData === "=" ? Appearance.m3colors.m3onPrimary
                                    : (["÷","×","-","+"].includes(modelData) ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0)
                            }
                        }
                    }
                }
            }
        }
    }
}
