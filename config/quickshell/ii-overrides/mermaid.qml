//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

KansoAppShell {
    id: root
    appTitle: "Kanso Mermaid"
    showNavRail: false

    property string codeText: "flowchart LR\n  A[Start] --> B{Decision}\n  B -->|Yes| C[Done]\n  B -->|No| D[Retry]"
    property string statusText: "Ready"

    Process {
        id: openBrowserProc
        property string payload: ""
        command: ["python3", "-c",
            "import sys, os, webbrowser\n" +
            "code = sys.argv[1]\n" +
            "html = f'''<!doctype html><html><body style=\"background:#2e3440;color:#eceff4;display:flex;justify-content:center;padding:24px;\"><pre class=\"mermaid\">{code}</pre><script type=\"module\">import mermaid from 'https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs';mermaid.initialize({{theme:'dark'}});</script></body></html>'''\n" +
            "p = '/tmp/kanso-mermaid-preview.html'\n" +
            "open(p,'w').write(html)\n" +
            "print(p)\n",
            payload
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p) {
                    Quickshell.execDetached(["xdg-open", p]);
                    root.statusText = "Opened preview: " + p;
                }
            }
        }
    }

    customBody: Component {
        Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    StyledText { text: "Mermaid Diagram Editor"; font.weight: Font.Bold; Layout.fillWidth: true }
                    RippleButton {
                        implicitHeight: 34; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        onClicked: { Quickshell.clipboardText = root.codeText; root.statusText = "Copied Mermaid code"; }
                        contentItem: StyledText { text: "Copy"; font.weight: Font.DemiBold }
                    }
                    RippleButton {
                        implicitHeight: 34; buttonRadius: Appearance.rounding.normal
                        colBackground: Appearance.colors.colPrimary
                        onClicked: { openBrowserProc.payload = root.codeText; openBrowserProc.running = true; }
                        contentItem: StyledText { text: "Render Preview"; color: Appearance.m3colors.m3onPrimary; font.weight: Font.Bold }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: Appearance.rounding.normal
                    color: Appearance.m3colors.m3surfaceContainerLowest
                    ScrollView {
                        anchors.fill: parent; anchors.margins: 10
                        TextArea {
                            text: root.codeText
                            onTextChanged: root.codeText = text
                            color: Appearance.colors.colOnLayer0
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 13
                            wrapMode: TextEdit.Wrap
                            background: null
                        }
                    }
                }
                StyledText { text: root.statusText; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller }
            }
        }
    }
}
