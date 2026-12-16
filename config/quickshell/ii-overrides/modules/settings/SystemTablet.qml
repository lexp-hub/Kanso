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

    readonly property var tabletCfg: Config.options.tablet

    Component.onCompleted: TabletService.refreshDevices()

    ColumnLayout {
        id: contentCol
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 48, 760)
        y: 16
        spacing: 20

        KansoPreferenceGroup {
            title: Translation.tr("Graphics Tablet")

            KansoActionRow {
                iconName: TabletService.tabletConnected ? "draw" : "stylus_note"
                title: TabletService.tabletConnected ? TabletService.tabletName : Translation.tr("No graphics tablet detected")
                subtitle: TabletService.tabletConnected
                    ? `Physical: ${TabletService.tabletWidthMm.toFixed(1)}×${TabletService.tabletHeightMm.toFixed(1)} mm`
                    : Translation.tr("Connect your XP-Pen / Wacom tablet via USB and refresh")
                KansoPillButton {
                    text: Translation.tr("Refresh")
                    materialIcon: "refresh"
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: TabletService.refreshDevices()
                }
            }

            KansoActionRow {
                iconName: "power_settings_new"
                title: Translation.tr("Enable Tablet Input")
                KansoSwitch {
                    checked: root.tabletCfg.enabled
                    onToggled: (c) => {
                        root.tabletCfg.enabled = c;
                        TabletService.applySettings();
                    }
                }
            }
        }

        KansoPreferenceGroup {
            title: Translation.tr("Mapping & Pressure")

            KansoActionRow {
                iconName: "monitor"
                title: Translation.tr("Target Monitor")
                KansoDropdown {
                    model: [{ displayName: Translation.tr("Active Monitor (Auto)"), value: "" }]
                        .concat(TabletService.monitors.map(m => ({ displayName: `${m.name} (${m.width}×${m.height})`, value: m.name })))
                    currentIndex: {
                        const idx = TabletService.monitors.findIndex(m => m.name === root.tabletCfg.output);
                        return idx >= 0 ? idx + 1 : 0;
                    }
                    onSelected: (idx, val) => { root.tabletCfg.output = val; TabletService.applySettings(); }
                }
            }

            KansoActionRow {
                iconName: "fit_screen"
                title: Translation.tr("Keep Screen Aspect Ratio")
                KansoSwitch {
                    checked: root.tabletCfg.matchAspectRatio
                    onToggled: (c) => { root.tabletCfg.matchAspectRatio = c; TabletService.applySettings(); }
                }
            }

            KansoActionRow {
                iconName: "swap_horiz"
                title: Translation.tr("Left-Handed Mode (180°)")
                KansoSwitch {
                    checked: root.tabletCfg.leftHanded
                    onToggled: (c) => { root.tabletCfg.leftHanded = c; TabletService.applySettings(); }
                }
            }

            KansoActionRow {
                iconName: "tune"
                title: Translation.tr("Minimum Pressure Threshold")
                KansoSlider {
                    from: 0.0; to: 0.5; stepSize: 0.02
                    value: root.tabletCfg.pressureMin
                    onMoved: (v) => { root.tabletCfg.pressureMin = Math.round(v * 100) / 100; TabletService.applySettings(); }
                }
            }

            KansoActionRow {
                iconName: "brush"
                title: Translation.tr("Krita Safe Preset")
                subtitle: Translation.tr("Apply optimized pen button & isolation settings")
                KansoPillButton {
                    text: Translation.tr("Apply Preset")
                    variant: KansoPillButton.Variant.Tonal
                    onClicked: TabletService.applyKritaPreset()
                }
            }
        }
    }
}
