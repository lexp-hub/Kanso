//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.apps

ApplicationWindow {
    id: win
    visible: true
    onClosing: Qt.quit()
    minimumWidth: 820
    minimumHeight: 540
    width: 1120
    height: 740
    color: Theme.surface
    title: "Files"

    FileBrowserCore {
        anchors.fill: parent
        mode: "browser"
        initialDir: {
            const d = Quickshell.env("KANSO_FILES_DIR") || "";
            return d.length > 0 ? d : (Quickshell.env("HOME") || "/home/lex");
        }
        onTitleChangedOut: (newTitle) => {
            win.title = newTitle ? `${newTitle} — Files` : "Files";
        }
    }
}
