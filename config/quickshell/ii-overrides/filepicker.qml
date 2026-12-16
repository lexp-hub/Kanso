//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.apps

ApplicationWindow {
    id: win
    visible: true
    minimumWidth: 780
    minimumHeight: 520
    width: 980
    height: 640
    color: Theme.surface
    title: pickerTitle

    readonly property string outFile: Quickshell.env("KANSO_PICKER_OUT") || "/tmp/kanso_picker_out.json"
    readonly property string rawMode: Quickshell.env("KANSO_PICKER_MODE") || "open"
    readonly property string mappedMode: {
        if (rawMode === "save" || rawMode === "save_file") return "save_file";
        if (rawMode === "dir" || rawMode === "select_folder") return "select_folder";
        if (rawMode === "open_multiple") return "open_multiple";
        return "open_file";
    }
    readonly property string pickerTitle: Quickshell.env("KANSO_PICKER_TITLE")
        || (mappedMode === "save_file" ? "Save File" : (mappedMode === "select_folder" ? "Select Folder" : "Open Files"))
    readonly property var parsedFilters: {
        const raw = Quickshell.env("KANSO_PICKER_FILTERS") || "";
        if (!raw) return [];
        try {
            const arr = JSON.parse(raw);
            return Array.isArray(arr) ? arr : [];
        } catch (e) {
            return [];
        }
    }

    property bool finished: false

    onClosing: (close) => {
        if (!finished) {
            close.accepted = false;
            finishCancelled();
        }
    }

    function finishWithUris(uris) {
        if (finished) return;
        finished = true;
        quitFallback.start();
        writeProc.payload = JSON.stringify({ cancelled: false, uris: uris });
        writeProc.running = true;
    }

    function finishCancelled() {
        if (finished) return;
        finished = true;
        quitFallback.start();
        writeProc.payload = JSON.stringify({ cancelled: true, uris: [] });
        writeProc.running = true;
    }

    Timer {
        id: quitFallback
        interval: 1500
        onTriggered: Qt.quit()
    }

    Process {
        id: writeProc
        property string payload: "{}"
        command: ["python3", "-c", "import sys; open(sys.argv[1],'w').write(sys.argv[2])", win.outFile, payload]
        onExited: Qt.quit()
    }

    FileBrowserCore {
        anchors.fill: parent
        mode: win.mappedMode
        pickerTitle: win.pickerTitle
        defaultFileName: Quickshell.env("KANSO_PICKER_DEFAULT_NAME") || "untitled"
        filters: win.parsedFilters
        initialDir: {
            const d = Quickshell.env("KANSO_PICKER_DIR") || "";
            return d.length > 0 ? d : (Quickshell.env("HOME") || "/home/lex");
        }
        onConfirmed: (uris) => win.finishWithUris(uris)
        onCancelled: win.finishCancelled()
    }
}
