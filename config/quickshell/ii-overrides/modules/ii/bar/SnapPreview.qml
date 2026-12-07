pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell:snapPreview"
    mask: Region {}

    property string zone: "none"
    property real targetX: 0
    property real targetY: 0
    property real targetW: 0
    property real targetH: 0
    visible: previewBox.opacity > 0

    FileView {
        id: previewFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/kanso-snap-preview.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text());
                root.zone = data.zone || "none";
                if (root.zone !== "none") {
                    root.targetX = data.x || 0;
                    root.targetY = Math.max(0, (data.y || 0) - 28);
                    root.targetW = data.w || 0;
                    root.targetH = (data.h || 0) + 28;
                }
            } catch (e) {}
        }
    }

    Rectangle {
        id: previewBox
        x: root.targetX
        y: root.targetY
        width: root.targetW
        height: root.targetH
        radius: 16
        scale: root.zone !== "none" ? 1.0 : 0.95
        opacity: root.zone !== "none" ? 1 : 0
        color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)
        border.width: 2
        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.25)

        Behavior on scale {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        Behavior on x {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        Behavior on y {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        Behavior on width {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        Behavior on height {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
    }
}
