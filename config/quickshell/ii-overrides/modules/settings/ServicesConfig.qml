import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.apps

Flickable {
    id: root
    anchors.fill: parent
    contentHeight: contentCol.implicitHeight + 48
    clip: true
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    property var defaultApps: []
    property bool loadingDefaults: true
    property string statusMsg: ""

    Component.onCompleted: {
        loadDefaultsProc.running = true;
    }

    function candidateIndex(cat) {
        if (!cat || !cat.candidates || cat.candidates.length === 0 || !cat.currentId) return -1;
        for (let i = 0; i < cat.candidates.length; i++) {
            if (cat.candidates[i].id === cat.currentId) return i;
        }
        return -1;
    }

    Process {
        id: loadDefaultsProc
        command: ["/home/lex/.local/bin/kanso-files-helper", "default-apps"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingDefaults = false;
                try {
                    const parsed = JSON.parse(text.trim() || "[]");
                    root.defaultApps = Array.isArray(parsed) ? parsed : [];
                } catch (e) {
                    root.defaultApps = [];
                }
            }
        }
    }

    Process {
        id: setDefaultProc
        property string catKey: ""
        property string desktopId: ""
        property string appName: ""
        command: ["/home/lex/.local/bin/kanso-files-helper", "set-default-category", catKey, desktopId]
        onExited: {
            root.statusMsg = "Updated default to " + setDefaultProc.appName;
            loadDefaultsProc.running = false;
            loadDefaultsProc.running = true;
        }
    }

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Default Applications")
            description: Translation.tr("Choose which applications open web links, images, PDFs, documents, media, and files by default.")

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: root.loadingDefaults
                        ? Translation.tr("Loading installed applications...")
                        : (root.statusMsg.length > 0 ? root.statusMsg : Translation.tr("Changes apply immediately to Kanso Files and XDG apps."))
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.bodySmall
                    color: root.statusMsg.length > 0 ? Theme.primary : Theme.onSurfaceVariant
                }

                KansoPillButton {
                    text: Translation.tr("Refresh")
                    materialIcon: "refresh"
                    implicitHeight: 32
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: {
                        root.loadingDefaults = true;
                        root.statusMsg = "";
                        loadDefaultsProc.running = false;
                        loadDefaultsProc.running = true;
                    }
                }
            }

            Repeater {
                model: root.defaultApps
                delegate: KansoActionRow {
                    id: defRow
                    required property var modelData
                    iconName: modelData.icon || "apps"
                    title: Translation.tr(modelData.label)
                    subtitle: modelData.currentName || Translation.tr("Not set")

                    KansoDropdown {
                        Layout.preferredWidth: 230
                        model: (defRow.modelData.candidates || []).map(c => ({ displayName: c.name, value: c.id }))
                        currentIndex: root.candidateIndex(defRow.modelData)
                        placeholder: Translation.tr("Choose app...")
                        onSelected: (idx, val) => {
                            if (!val) return;
                            const chosen = (defRow.modelData.candidates || [])[idx];
                            setDefaultProc.catKey = defRow.modelData.key;
                            setDefaultProc.desktopId = String(val);
                            setDefaultProc.appName = chosen ? chosen.name : String(val);
                            setDefaultProc.running = false;
                            setDefaultProc.running = true;
                        }
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("System Resources & Captures")

            KansoActionRow {
                iconName: "av_timer"
                title: Translation.tr("Polling Interval")
                subtitle: Translation.tr("Interval between CPU & memory samples")
                KansoSlider {
                    from: 500; to: 10000; stepSize: 500; suffix: "ms"
                    value: Config.options.resources.updateInterval
                    onMoved: (v) => Config.options.resources.updateInterval = Math.round(v)
                }
            }

            KansoActionRow {
                iconName: "videocam"
                title: Translation.tr("Screen Recording Save Path")
                Rectangle {
                    implicitWidth: 260; implicitHeight: 36; radius: 18; color: Theme.surface
                    TextInput {
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                        verticalAlignment: Text.AlignVCenter
                        text: Config.options.screenRecord.savePath
                        color: Theme.onSurface; font.family: Theme.fontFamily; font.pixelSize: Theme.bodyMedium; clip: true
                        onTextEdited: Config.options.screenRecord.savePath = text
                    }
                }
            }

            KansoActionRow {
                iconName: "spellcheck"
                title: Translation.tr("Fuzzy / Levenshtein Search")
                subtitle: Translation.tr("Use edit-distance matching in app launcher")
                KansoSwitch {
                    checked: Config.options.search.sloppy
                    onToggled: (c) => Config.options.search.sloppy = c
                }
            }
        }
    }
}
