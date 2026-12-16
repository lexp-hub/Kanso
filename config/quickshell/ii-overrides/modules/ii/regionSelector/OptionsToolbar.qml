pragma ComponentBehavior: Bound
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// GNOME-style Options Toolbar for Screenshot & Screencast
Toolbar {
    id: root

    // Synchronized with RegionSelection
    property var action
    property var selectionMode
    property var captureTarget: 0 // 0=Selection, 1=Screen, 2=Window
    property bool isVideo: false
    property bool soundEnabled: false
    property bool lensEnabled: false
    property bool ocrEnabled: false

    signal captureRequested()
    signal dismiss()

    spacing: 8

    // Target selector: Selection / Screen / Window
    ToolbarTabBar {
        id: targetTabBar
        tabButtonList: [
            { "icon": "crop_free", "name": Translation.tr("Selection") },
            { "icon": "fullscreen", "name": Translation.tr("Screen") },
            { "icon": "web_asset", "name": Translation.tr("Window") }
        ]
        currentIndex: root.captureTarget
        onCurrentIndexChanged: {
            if (root.captureTarget !== currentIndex) {
                root.captureTarget = currentIndex;
            }
        }
    }

    Rectangle {
        Layout.alignment: Qt.AlignVCenter
        width: 1
        height: 22
        color: Appearance.colors.colOutlineVariant
    }

    // Mode selector: Photo / Video
    ToolbarTabBar {
        id: mediaTabBar
        tabButtonList: [
            { "icon": "photo_camera", "name": Translation.tr("Photo") },
            { "icon": "videocam", "name": Translation.tr("Video") }
        ]
        currentIndex: root.isVideo ? 1 : 0
        onCurrentIndexChanged: {
            const wantVideo = (currentIndex === 1);
            if (root.isVideo !== wantVideo) {
                root.isVideo = wantVideo;
            }
        }
    }

    // Contextual option: Audio (Video) or OCR (Photo)
    IconToolbarButton {
        visible: root.isVideo
        toggled: root.soundEnabled
        text: root.soundEnabled ? "mic" : "mic_off"
        onClicked: root.soundEnabled = !root.soundEnabled
        StyledToolTip {
            text: root.soundEnabled ? Translation.tr("Microphone / Audio: On") : Translation.tr("Microphone / Audio: Off")
        }
    }

    IconToolbarButton {
        visible: !root.isVideo
        toggled: root.lensEnabled
        text: "image_search"
        onClicked: root.lensEnabled = !root.lensEnabled
        StyledToolTip {
            text: Translation.tr("Search with Google Lens")
        }
    }

    IconToolbarButton {
        visible: !root.isVideo
        toggled: root.ocrEnabled
        text: "text_fields"
        onClicked: root.ocrEnabled = !root.ocrEnabled
        StyledToolTip {
            text: Translation.tr("Extract Text (OCR)")
        }
    }

    // Primary Capture / Record / Lens action button
    ToolbarButton {
        id: captureBtn
        toggled: true
        implicitWidth: captureRow.implicitWidth + 24
        colBackgroundToggled: root.isVideo ? Appearance.colors.colError : Appearance.colors.colPrimary
        colBackgroundToggledHover: root.isVideo ? Appearance.colors.colErrorHover : Appearance.colors.colPrimaryHover
        onClicked: root.captureRequested()
        contentItem: Item {
            RowLayout {
                id: captureRow
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.isVideo ? "fiber_manual_record" : (root.lensEnabled ? "image_search" : "camera")
                    iconSize: 18
                    fill: 1
                    color: root.isVideo ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
                }
                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: root.isVideo
                        ? Translation.tr("Record")
                        : (root.lensEnabled ? Translation.tr("Search Lens") : (root.ocrEnabled ? Translation.tr("Extract Text") : Translation.tr("Capture")))
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: root.isVideo ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
                }
            }
        }
    }
}
