//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Calculator"
    width: 520
    height: 640
    minimumWidth: 440
    minimumHeight: 540
    showNavRail: false

    property string expr: ""
    property string secondaryExpr: ""
    property string result: "0"
    property var history: []
    property bool showSidebar: false

    function press(ch) {
        if (ch === "C") { expr = ""; secondaryExpr = ""; result = "0"; return; }
        if (ch === "⌫") { expr = expr.slice(0, -1); if (!expr) result = "0"; return; }
        if (ch === "sin" || ch === "cos" || ch === "tan" || ch === "sqrt" || ch === "log") {
            expr += ch + "(";
            return;
        }
        if (ch === "π") { expr += "3.14159265"; return; }
        if (ch === "x²") { expr += "^2"; return; }
        if (ch === "%") { expr += "/100"; return; }
        if (ch === "=") {
            if (!expr) return;
            try {
                let safe = expr
                    .replace(/×/g, "*")
                    .replace(/÷/g, "/")
                    .replace(/\^/g, "**")
                    .replace(/sin\(/g, "Math.sin(")
                    .replace(/cos\(/g, "Math.cos(")
                    .replace(/tan\(/g, "Math.tan(")
                    .replace(/sqrt\(/g, "Math.sqrt(")
                    .replace(/log\(/g, "Math.log10(");
                const val = Function('"use strict";return (' + safe + ')')();
                if (val !== undefined && !isNaN(val) && isFinite(val)) {
                    const resStr = Number.isInteger(val) ? String(val) : String(parseFloat(val.toFixed(8)));
                    let h = history.slice();
                    h.unshift({ expr: expr, result: resStr });
                    if (h.length > 25) h.pop();
                    history = h;
                    secondaryExpr = expr + " =";
                    result = resStr;
                    expr = resStr;
                } else {
                    result = "Error";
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
                else if (e.text === "*") { root.press("×"); e.accepted = true; }
                else if (e.text === "/") { root.press("÷"); e.accepted = true; }
                else if (["+", "-", "(", ")", ".", "%"].includes(e.text)) { root.press(e.text); e.accepted = true; }
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { root.press("="); e.accepted = true; }
                else if (e.key === Qt.Key_Backspace) { root.press("⌫"); e.accepted = true; }
                else if (e.key === Qt.Key_Escape || e.key === Qt.Key_C) { root.press("C"); e.accepted = true; }
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // Main calculator column
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 12

                    // Display panel
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 132
                        radius: 22
                        color: Theme.surfaceContainer

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                KansoIconButton {
                                    implicitWidth: 34; implicitHeight: 34
                                    materialIcon: "history"
                                    active: root.showSidebar
                                    tonal: !root.showSidebar
                                    tooltip: "History & Scientific"
                                    onClicked: root.showSidebar = !root.showSidebar
                                }
                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    text: root.secondaryExpr || (root.expr && root.expr !== root.result ? root.expr : " ")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.bodyLarge
                                    color: Theme.onSurfaceVariant
                                    elide: Text.ElideLeft
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                text: root.expr || root.result
                                font.family: Theme.fontFamily
                                font.pixelSize: 38
                                font.weight: Font.Bold
                                color: root.result === "Error" ? Theme.error : Theme.onSurface
                                elide: Text.ElideLeft
                            }
                        }
                    }

                    // Symmetrical 4x5 keypad with 4 mathematically equal columns
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        columns: 4
                        columnSpacing: 8
                        rowSpacing: 8

                        Repeater {
                            model: [
                                "C", "(", ")", "÷",
                                "7", "8", "9", "×",
                                "4", "5", "6", "-",
                                "1", "2", "3", "+",
                                "0", ".", "⌫", "="
                            ]
                            Rectangle {
                                id: keyBtn
                                required property string modelData
                                readonly property bool isEq: modelData === "="
                                readonly property bool isOp: ["÷", "×", "-", "+", "C", "(", ")"].includes(modelData)

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                Layout.preferredHeight: 1
                                radius: isEq ? 22 : 18
                                color: {
                                    const base = isEq ? Theme.primary : (isOp ? Theme.secondaryContainer : Theme.surfaceContainerHigh);
                                    return keyMouse.pressed ? Qt.darker(base, 1.12) : (keyMouse.containsMouse ? Qt.lighter(base, 1.08) : base);
                                }
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: keyBtn.modelData
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 20
                                    font.weight: Font.Bold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    color: keyBtn.isEq ? Theme.onPrimary : (keyBtn.isOp ? Theme.onSecondaryContainer : Theme.onSurface)
                                }

                                MouseArea {
                                    id: keyMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.press(keyBtn.modelData)
                                }
                            }
                        }
                    }
                }

                // Collapsible Scientific & History Sidebar
                Rectangle {
                    visible: root.showSidebar
                    Layout.preferredWidth: 204
                    Layout.fillHeight: true
                    radius: 22
                    color: Theme.surfaceContainerHigh

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        Text {
                            text: "Scientific"
                            font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; font.weight: Font.Bold
                            color: Theme.primary
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 6
                            rowSpacing: 6
                            Repeater {
                                model: ["sin", "cos", "tan", "sqrt", "log", "π", "x²", "%"]
                                Rectangle {
                                    id: sciBtn
                                    required property string modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 36
                                    radius: 12
                                    color: sciMouse.containsMouse ? Theme.secondaryContainer : Theme.surfaceContainerHighest
                                    Text {
                                        anchors.centerIn: parent
                                        text: sciBtn.modelData
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                                        color: sciMouse.containsMouse ? Theme.onSecondaryContainer : Theme.onSurface
                                    }
                                    MouseArea {
                                        id: sciMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.press(sciBtn.modelData)
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "History"
                                font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; font.weight: Font.Bold
                                color: Theme.primary; Layout.fillWidth: true
                            }
                            KansoIconButton {
                                visible: root.history.length > 0
                                implicitWidth: 28; implicitHeight: 28
                                materialIcon: "delete_sweep"
                                onClicked: root.history = []
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 6
                            model: root.history
                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width
                                implicitHeight: 48
                                radius: 12
                                color: histMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerLow
                                MouseArea {
                                    id: histMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.expr = modelData.result;
                                        root.result = modelData.result;
                                        root.secondaryExpr = modelData.expr + " =";
                                    }
                                }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 8; spacing: 1
                                    Text {
                                        Layout.fillWidth: true; text: modelData.expr
                                        font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.onSurfaceVariant
                                        elide: Text.ElideLeft; horizontalAlignment: Text.AlignRight
                                    }
                                    Text {
                                        Layout.fillWidth: true; text: "= " + modelData.result
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.onSurface
                                        elide: Text.ElideLeft; horizontalAlignment: Text.AlignRight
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
