pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    // property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.cargo/bin/stash`)
    property string cliphistBinary: FileUtils.trimFileProtocol(`${Directories.home}/.local/bin/cliphist`)
    property real pasteDelay: 0.05
    property string pressPasteCommand: "ydotool key -d 1 29:1 47:1 47:0 29:0"
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property real scoreThreshold: 0.2
    property list<string> entries: []
    property var pinnedItems: []
    readonly property string pinnedDir: FileUtils.trimFileProtocol(`${Directories.home}/.local/share/cliphist/pinned`)
    readonly property string pinnedFilePath: `${pinnedDir}/pinned.json`
    property bool binaryMissing: false
    readonly property var preparedEntries: entries.map(a => ({
        name: Fuzzy.prepare(`${a.replace(/^\s*\S+\s+/, "")}`),
        entry: a
    }))
    function fuzzyQuery(search: string): var {
        if (search.trim() === "") {
            return entries;
        }
        if (root.sloppySearch) {
            const results = entries.slice(0, 100).map(str => ({
                entry: str,
                score: Levendist.computeTextMatchScore(str.toLowerCase(), search.toLowerCase())
            })).filter(item => item.score > root.scoreThreshold)
                .sort((a, b) => b.score - a.score)
            return results
                .map(item => item.entry)
        }

        return Fuzzy.go(search, preparedEntries, {
            all: true,
            key: "name"
        }).map(r => {
            return r.obj.entry
        });
    }

    function entryIsImage(entry) {
        return !!(/^\d+\t\[\[.*binary data.*\d+x\d+.*\]\]$/.test(entry))
    }

    function refresh() {
        readProc.buffer = []
        readProc.running = true
    }

    function copy(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy`]);
        }
    }

    function paste(entry) {
        if (root.cliphistBinary.includes("cliphist")) // Classic cliphist
            Quickshell.execDetached(["bash", "-c", `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && wl-paste`]);
        else { // Stash
            const entryNumber = entry.split("\t")[0];
            Quickshell.execDetached(["bash", "-c", `${root.cliphistBinary} decode ${entryNumber} | wl-copy; ${root.pressPasteCommand}`]);
        }
    }

    function superpaste(count, isImage = false) {
        // Find entries
        const targetEntries = entries.filter(entry => {
            if (!isImage) return true;
            return entryIsImage(entry);
        }).slice(0, count)
        const pasteCommands = [...targetEntries].reverse().map(entry => `printf '${StringUtils.shellSingleQuoteEscape(entry)}' | ${root.cliphistBinary} decode | wl-copy && sleep ${root.pasteDelay} && ${root.pressPasteCommand}`)
        // Act
        Quickshell.execDetached(["bash", "-c", pasteCommands.join(` && sleep ${root.pasteDelay} && `)]);
    }

    Process {
        id: deleteProc
        property string entry: ""
        command: ["bash", "-c", `echo '${StringUtils.shellSingleQuoteEscape(deleteProc.entry)}' | ${root.cliphistBinary} delete`]
        function deleteEntry(entry) {
            deleteProc.entry = entry;
            deleteProc.running = true;
            deleteProc.entry = "";
        }
        onExited: (exitCode, exitStatus) => {
            root.refresh();
        }
    }

    function deleteEntry(entry) {
        deleteProc.deleteEntry(entry);
    }

    Process {
        id: wipeProc
        command: [root.cliphistBinary, "wipe"]
        onExited: (exitCode, exitStatus) => {
            root.refresh();
        }
    }

    function wipe() {
        wipeProc.running = true;
    }

    function savePinned() {
        pinnedFileView.setText(JSON.stringify(root.pinnedItems));
    }

    function filterPinned(search: string): var {
        const q = search.trim().toLowerCase();
        if (q === "") return root.pinnedItems;
        return root.pinnedItems.filter(item => {
            if (item.isImage) return "image immagine".includes(q) || (item.dimensions ?? "").toLowerCase().includes(q);
            return (item.text ?? "").toLowerCase().includes(q);
        });
    }

    function isEntryPinned(entry: string): bool {
        if (!entry) return false;
        const clean = root.entryIsImage(entry) ? "" : StringUtils.cleanCliphistEntry(entry).trim();
        return root.pinnedItems.some(item =>
            item.sourceEntry === entry
            || (clean.length > 0 && !item.isImage && (item.text ?? "").trim() === clean)
        );
    }

    function pinTextNote(noteText: string) {
        const trimmed = (noteText ?? "").trim();
        if (trimmed === "") return;
        if (root.pinnedItems.some(p => !p.isImage && (p.text ?? "").trim() === trimmed)) return;
        const id = `${Date.now()}_${Math.floor(Math.random() * 10000)}`;
        const item = { id: id, isImage: false, imagePath: "", dimensions: "", text: trimmed, sourceEntry: "" };
        root.pinnedItems = [item].concat(root.pinnedItems);
        root.savePinned();
    }

    function pinEntry(entry: string) {
        if (root.isEntryPinned(entry)) return;
        const id = `${Date.now()}_${Math.floor(Math.random() * 10000)}`;
        const escapedEntry = StringUtils.shellSingleQuoteEscape(entry);
        if (root.entryIsImage(entry)) {
            const match = entry.match(/(\d+x\d+)/);
            const dims = match ? match[1] : "";
            const imgPath = `${root.pinnedDir}/${id}.png`;
            pinProc.pendingItem = { id: id, isImage: true, imagePath: imgPath, dimensions: dims, text: "", sourceEntry: entry };
            pinProc.command = ["bash", "-c", `mkdir -p '${root.pinnedDir}' && printf '${escapedEntry}' | '${root.cliphistBinary}' decode > '${imgPath}'`];
            pinProc.running = true;
        } else {
            pinProc.pendingItem = { id: id, isImage: false, imagePath: "", dimensions: "", text: "", sourceEntry: entry };
            pinProc.textBuffer = "";
            pinProc.command = ["bash", "-c", `mkdir -p '${root.pinnedDir}' && printf '${escapedEntry}' | '${root.cliphistBinary}' decode`];
            pinProc.running = true;
        }
    }

    function unpinItem(id: string) {
        const target = root.pinnedItems.find(item => item.id === id);
        if (target && target.isImage && target.imagePath) {
            Quickshell.execDetached(["rm", "-f", target.imagePath]);
        }
        root.pinnedItems = root.pinnedItems.filter(item => item.id !== id);
        root.savePinned();
    }

    function togglePinEntry(entry: string) {
        const clean = root.entryIsImage(entry) ? "" : StringUtils.cleanCliphistEntry(entry).trim();
        const existing = root.pinnedItems.find(item =>
            item.sourceEntry === entry
            || (clean.length > 0 && !item.isImage && (item.text ?? "").trim() === clean)
        );
        if (existing) {
            root.unpinItem(existing.id);
        } else {
            root.pinEntry(entry);
        }
    }

    function copyPinned(item) {
        if (item.isImage) {
            Quickshell.execDetached(["bash", "-c", `wl-copy < '${StringUtils.shellSingleQuoteEscape(item.imagePath)}'`]);
        } else {
            Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(item.text)}' | wl-copy`]);
        }
    }

    Process {
        id: pinProc
        property var pendingItem: null
        property string textBuffer: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (pinProc.pendingItem && !pinProc.pendingItem.isImage) {
                    pinProc.textBuffer = this.text;
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && pinProc.pendingItem) {
                const item = pinProc.pendingItem;
                if (!item.isImage) {
                    item.text = pinProc.textBuffer;
                    if (root.pinnedItems.some(p => !p.isImage && p.text === item.text)) {
                        pinProc.pendingItem = null;
                        return;
                    }
                }
                root.pinnedItems = [item].concat(root.pinnedItems);
                root.savePinned();
            }
            pinProc.pendingItem = null;
        }
    }

    FileView {
        id: pinnedFileView
        path: Qt.resolvedUrl(root.pinnedFilePath)
        onLoaded: {
            try {
                const parsed = JSON.parse(pinnedFileView.text());
                if (Array.isArray(parsed)) root.pinnedItems = parsed;
            } catch (e) {
                root.pinnedItems = [];
            }
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                Quickshell.execDetached(["mkdir", "-p", root.pinnedDir]);
                root.pinnedItems = [];
                pinnedFileView.setText("[]");
            }
        }
    }

    Connections {
        target: Quickshell
        function onClipboardTextChanged() {
            delayedUpdateTimer.restart()
        }
    }

    Timer {
        id: delayedUpdateTimer
        interval: Config.options.hacks.arbitraryRaceConditionDelay
        repeat: false
        onTriggered: {
            if (!root.binaryMissing) root.refresh()
        }
    }

    Process {
        id: readProc
        property list<string> buffer: []

        command: [root.cliphistBinary, "list"]

        stdout: SplitParser {
            onRead: (line) => {
                readProc.buffer.push(line)
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.binaryMissing = false;
                root.entries = readProc.buffer
            } else {
                root.binaryMissing = true
            }
        }
    }

    Process {
        id: watchTextProc
        running: true
        command: ["wl-paste", "--type", "text", "--watch", root.cliphistBinary, "store"]
    }

    Process {
        id: watchImageProc
        running: true
        command: ["wl-paste", "--type", "image", "--watch", root.cliphistBinary, "store"]
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.pinnedDir]);
        root.refresh();
    }

    IpcHandler {
        target: "cliphistService"

        function update(): void {
            root.refresh()
        }

        function toggle(): void {
            GlobalStates.clipboardOpen = !GlobalStates.clipboardOpen
        }
    }
}
