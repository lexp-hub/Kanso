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
    appTitle: "Kanso Software"
    currentPage: 0

    property string sourceFilter: "ALL" // ALL | RPM | FLATPAK | SNAP
    property string installedQuery: ""
    property string searchQuery: ""

    property bool loadingInstalled: true
    property bool searching: false
    property bool checkingUpdates: false
    property var installedApps: []
    property var searchResults: []
    property var updateItems: []
    property string statusBanner: ""

    Component.onCompleted: {
        installedProc.running = true;
        updatesProc.running = true;
    }

    Process {
        id: installedProc
        command: ["python3", "-c", `
import subprocess, json

items = []

# Flatpak apps
try:
    out = subprocess.check_output(["flatpak", "list", "--app", "--columns=name,application,version,origin"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines():
        parts = line.split("\\t")
        if len(parts) >= 2:
            items.append({"name": parts[0], "id": parts[1], "version": parts[2] if len(parts) > 2 else "", "source": "FLATPAK"})
except Exception:
    pass

# Snap packages
try:
    out = subprocess.check_output(["snap", "list"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[1:]:
        parts = line.split()
        if len(parts) >= 2 and parts[0] not in ("bare", "core20", "core22", "core24", "snapd"):
            items.append({"name": parts[0], "id": parts[0], "version": parts[1], "source": "SNAP"})
except Exception:
    pass

# User-installed RPM GUI apps (via desktop files -> rpm -qf or dnf repoquery --userinstalled)
try:
    out = subprocess.check_output(["dnf", "repoquery", "--userinstalled", "--qf", "%{name}\\t%{version}\\t%{summary}"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[:120]:
        parts = line.split("\\t")
        if len(parts) >= 2:
            items.append({"name": parts[0], "id": parts[0], "version": parts[1], "summary": parts[2] if len(parts) > 2 else "", "source": "RPM"})
except Exception:
    pass

items.sort(key=lambda x: x["name"].lower())
print(json.dumps(items))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingInstalled = false;
                try { root.installedApps = JSON.parse(text); } catch (e) { root.installedApps = []; }
            }
        }
    }

    Process {
        id: searchProc
        property string query: ""
        command: ["python3", "-c", `
import subprocess, json, sys
q = sys.argv[1].strip()
if not q:
    print("[]")
    sys.exit(0)
res = []
try:
    out = subprocess.check_output(["flatpak", "search", "--columns=name,application,version,description", q], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[:25]:
        parts = line.split("\\t")
        if len(parts) >= 2 and parts[1] != "Application ID":
            res.append({"name": parts[0], "id": parts[1], "version": parts[2] if len(parts)>2 else "", "summary": parts[3] if len(parts)>3 else "", "source": "FLATPAK"})
except Exception:
    pass
try:
    out = subprocess.check_output(["snap", "find", q], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[1:20]:
        parts = line.split(None, 4)
        if len(parts) >= 2:
            res.append({"name": parts[0], "id": parts[0], "version": parts[1], "summary": parts[4] if len(parts)>4 else "", "source": "SNAP"})
except Exception:
    pass
try:
    out = subprocess.check_output(["dnf", "-q", "search", q], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[:25]:
        if ":" in line and not line.startswith("="):
            pkg, desc = line.split(":", 1)
            pkg_name = pkg.strip().split(".")[0]
            res.append({"name": pkg_name, "id": pkg_name, "version": "", "summary": desc.strip(), "source": "RPM"})
except Exception:
    pass
print(json.dumps(res))
`, query]
        stdout: StdioCollector {
            onStreamFinished: {
                root.searching = false;
                try { root.searchResults = JSON.parse(text); } catch (e) { root.searchResults = []; }
            }
        }
    }

    Process {
        id: updatesProc
        command: ["python3", "-c", `
import subprocess, json
items = []
try:
    out = subprocess.check_output(["flatpak", "remote-ls", "--updates", "--columns=name,application,version"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines():
        parts = line.split("\\t")
        if len(parts) >= 2:
            items.append({"name": parts[0], "id": parts[1], "version": parts[2] if len(parts)>2 else "", "source": "FLATPAK"})
except Exception:
    pass
try:
    out = subprocess.check_output(["dnf", "-q", "check-update"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines():
        parts = line.split()
        if len(parts) >= 2 and not parts[0].startswith(("Last", "Obsoleting")):
            items.append({"name": parts[0].split(".")[0], "id": parts[0], "version": parts[1], "source": "RPM"})
except subprocess.CalledProcessError as e:
    if e.returncode == 100 and e.output:
        for line in e.output.strip().splitlines():
            parts = line.split()
            if len(parts) >= 2 and not parts[0].startswith(("Last", "Obsoleting")):
                items.append({"name": parts[0].split(".")[0], "id": parts[0], "version": parts[1], "source": "RPM"})
except Exception:
    pass
try:
    out = subprocess.check_output(["snap", "refresh", "--list"], text=True, stderr=subprocess.DEVNULL)
    for line in out.strip().splitlines()[1:]:
        parts = line.split()
        if len(parts) >= 2:
            items.append({"name": parts[0], "id": parts[0], "version": parts[1], "source": "SNAP"})
except Exception:
    pass
print(json.dumps(items))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                root.checkingUpdates = false;
                try { root.updateItems = JSON.parse(text); } catch (e) { root.updateItems = []; }
            }
        }
    }

    function installApp(item) {
        if (item.source === "FLATPAK") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `flatpak install -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else if (item.source === "SNAP") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo snap install "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo dnf install -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        }
        root.statusBanner = "Opened installer for " + item.name + " (" + item.source + ")";
    }

    function removeApp(item) {
        if (item.source === "FLATPAK") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `flatpak uninstall -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else if (item.source === "SNAP") {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo snap remove "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        } else {
            Quickshell.execDetached(["ghostty", "-e", "bash", "-c", `sudo dnf remove -y "${item.id}"; echo; read -p 'Press Enter to close...'`]);
        }
        root.statusBanner = "Opened uninstaller for " + item.name + " (" + item.source + ")";
    }

    function sourceColor(src) {
        if (src === "FLATPAK") return "#88c0d0";
        if (src === "SNAP") return "#ebcb8b";
        return "#a3be8c";
    }

    pages: [
        { name: "Installed", icon: "apps", component: installedComp },
        { name: "Discover", icon: "search", component: discoverComp },
        { name: "Updates (" + root.updateItems.length + ")", icon: "system_update", component: updatesComp }
    ]

    component SourceFilterBar: Flow {
        Layout.fillWidth: true
        spacing: 8
        Repeater {
            model: [
                { label: "All Sources", val: "ALL" },
                { label: "RPM (DNF)", val: "RPM" },
                { label: "Flatpak", val: "FLATPAK" },
                { label: "Snap", val: "SNAP" }
            ]
            delegate: Rectangle {
                required property var modelData
                readonly property bool active: root.sourceFilter === modelData.val
                width: lbl.implicitWidth + 28
                height: 36
                radius: 18
                color: active ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
                StyledText {
                    id: lbl
                    anchors.centerIn: parent
                    text: modelData.label
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: active ? Font.Bold : Font.Normal
                    color: active ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.sourceFilter = modelData.val
                }
            }
        }
    }

    Component {
        id: installedComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    TextInput {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        verticalAlignment: Text.AlignVCenter
                        color: Appearance.colors.colOnLayer0
                        text: root.installedQuery
                        onTextChanged: root.installedQuery = text
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Filter installed packages..."
                            color: Appearance.colors.colSubtext
                            visible: !parent.text
                        }
                    }
                }
                RippleButtonWithIcon {
                    implicitWidth: 112
                    implicitHeight: 40
                    buttonRadius: 20
                    materialIcon: "refresh"
                    mainText: "Refresh"
                    onClicked: { root.loadingInstalled = true; installedProc.running = true; }
                }
            }

            SourceFilterBar {}

            StyledText {
                visible: root.statusBanner.length > 0
                text: root.statusBanner
                color: Appearance.colors.colPrimary
                font.pixelSize: Appearance.font.pixelSize.small
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: root.installedApps.filter(a => {
                    if (root.sourceFilter !== "ALL" && a.source !== root.sourceFilter) return false;
                    const q = root.installedQuery.trim().toLowerCase();
                    return !q || a.name.toLowerCase().includes(q) || a.id.toLowerCase().includes(q);
                })
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 56
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText { text: modelData.name; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            StyledText { text: modelData.id + (modelData.version ? (" • v" + modelData.version) : ""); color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        Rectangle {
                            implicitWidth: srcTxt.implicitWidth + 16
                            implicitHeight: 24
                            radius: 12
                            color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                            StyledText {
                                id: srcTxt
                                anchors.centerIn: parent
                                text: modelData.source
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: root.sourceColor(modelData.source)
                            }
                        }
                        Rectangle {
                            implicitWidth: 88
                            implicitHeight: 32
                            radius: 16
                            color: rmMouse.containsMouse ? "#d07079" : "#bf616a"
                            StyledText { anchors.centerIn: parent; text: "Uninstall"; color: "#eceff4"; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold }
                            MouseArea { id: rmMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.removeApp(modelData) }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: discoverComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 20
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        verticalAlignment: Text.AlignVCenter
                        color: Appearance.colors.colOnLayer0
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                        Keys.onReturnPressed: {
                            root.searching = true;
                            searchProc.query = root.searchQuery;
                            searchProc.running = false;
                            searchProc.running = true;
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Search RPM, Flatpak & Snap packages (press Enter)..."
                            color: Appearance.colors.colSubtext
                            visible: !parent.text
                        }
                    }
                }
                RippleButtonWithIcon {
                    buttonRadius: Appearance.rounding.full
                    materialIcon: "search"
                    mainText: root.searching ? "Searching..." : "Search"
                    onClicked: {
                        root.searching = true;
                        searchProc.query = root.searchQuery;
                        searchProc.running = false;
                        searchProc.running = true;
                    }
                }
            }
            SourceFilterBar {}
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: root.searchResults.filter(a => root.sourceFilter === "ALL" || a.source === root.sourceFilter)
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 62
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText { text: modelData.name + (modelData.version ? ("  (" + modelData.version + ")") : ""); font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                            StyledText { text: modelData.summary || modelData.id; color: Appearance.colors.colSubtext; font.pixelSize: Appearance.font.pixelSize.smaller; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        Rectangle {
                            implicitWidth: dSrcTxt.implicitWidth + 16
                            implicitHeight: 24
                            radius: 12
                            color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                            StyledText { id: dSrcTxt; anchors.centerIn: parent; text: modelData.source; font.pixelSize: 11; font.weight: Font.Bold; color: root.sourceColor(modelData.source) }
                        }
                        Rectangle {
                            implicitWidth: 82
                            implicitHeight: 32
                            radius: 16
                            color: instMouse.containsMouse ? "#9dd0de" : Appearance.colors.colPrimary
                            StyledText { anchors.centerIn: parent; text: "Install"; color: "#2e3440"; font.pixelSize: Appearance.font.pixelSize.smaller; font.weight: Font.Bold }
                            MouseArea { id: instMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.installApp(modelData) }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: updatesComp
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                StyledText {
                    Layout.fillWidth: true
                    text: root.checkingUpdates ? "Checking RPM, Flatpak & Snap..." : (root.updateItems.length === 0 ? "All packages are up to date!" : (root.updateItems.length + " update(s) available"))
                    font.weight: Font.DemiBold
                }
                RippleButtonWithIcon {
                    buttonRadius: Appearance.rounding.full
                    materialIcon: "refresh"
                    mainText: "Check Again"
                    onClicked: { root.checkingUpdates = true; updatesProc.running = true; }
                }
                RippleButtonWithIcon {
                    buttonRadius: Appearance.rounding.full
                    materialIcon: "download"
                    mainText: "Update All"
                    onClicked: Quickshell.execDetached(["ghostty", "-e", "bash", "-c", "sudo dnf upgrade --refresh && flatpak update && sudo snap refresh; echo; read -p 'Done! Press Enter to close...'"])
                }
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: root.updateItems
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: 50
                    radius: 12
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12
                        StyledText { text: modelData.name; font.weight: Font.DemiBold; Layout.fillWidth: true }
                        StyledText { text: modelData.version; color: Appearance.colors.colSubtext }
                        Rectangle {
                            implicitWidth: uSrcTxt.implicitWidth + 16
                            implicitHeight: 24
                            radius: 12
                            color: Qt.alpha(root.sourceColor(modelData.source), 0.2)
                            StyledText { id: uSrcTxt; anchors.centerIn: parent; text: modelData.source; font.pixelSize: 11; font.weight: Font.Bold; color: root.sourceColor(modelData.source) }
                        }
                    }
                }
            }
        }
    }
}
