import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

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
