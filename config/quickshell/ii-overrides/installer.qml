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

ApplicationWindow {
    id: root
    visible: true
    onClosing: Qt.quit()
    width: 920
    height: 620
    minimumWidth: 740
    minimumHeight: 520
    color: Appearance.m3colors.m3background
    title: "Kanso Installer"

    property int step: 0 // 0: System Check, 1: Components, 2: Installing, 3: Complete
    property bool checkingDeps: true
    property var depResults: []
    property bool installing: false
    property real installProgress: 0.0
    property string installLog: ""
    property bool installSuccess: false

    property bool optRust: true
    property bool optHypr: true
    property bool optShell: true
    property bool optSession: true
    property bool optMime: true

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        depCheckProc.running = true;
    }

    Process {
        id: depCheckProc
        command: ["python3", "-c", `
import shutil, subprocess, json
checks = [
    ("Hyprland", shutil.which("hyprland") is not None, "Compositor"),
    ("Quickshell", shutil.which("qs") is not None, "Desktop Shell Runtime"),
    ("Rust / Cargo", shutil.which("cargo") is not None, "Native Binary Compiler"),
    ("GTK4 Devel", subprocess.run(["pkg-config", "--exists", "gtk4"], stderr=subprocess.DEVNULL).returncode == 0, "Native App Toolkit"),
    ("Libadwaita Devel", subprocess.run(["pkg-config", "--exists", "libadwaita-1"], stderr=subprocess.DEVNULL).returncode == 0, "UI Library"),
    ("Wayland Portal", subprocess.run(["rpm", "-q", "xdg-desktop-portal-hyprland"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0, "Screen Share & File Portals")
]
print(json.dumps([{"name": n, "ok": ok, "desc": d} for n, ok, d in checks]))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                root.checkingDeps = false;
                try { root.depResults = JSON.parse(text); } catch (e) { root.depResults = []; }
            }
        }
    }

    Process {
        id: installProc
        command: ["bash", "-c", "cd /home/lex/Desktop/Kanso && ./install.sh"]
        stdout: SplitParser {
            onRead: data => {
                root.installLog += data + "\n";
                root.installProgress = Math.min(0.95, root.installProgress + 0.08);
            }
        }
        stderr: SplitParser {
            onRead: data => {
                root.installLog += data + "\n";
            }
        }
        onExited: (code, status) => {
            root.installing = false;
            root.installProgress = 1.0;
            root.installSuccess = (code === 0);
            root.step = 3;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        // Top Bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Image {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                sourceSize: Qt.size(32, 32)
                fillMode: Image.PreserveAspectFit
                smooth: true
                source: "file:///home/lex/.local/share/icons/hicolor/scalable/apps/kanso-de.svg"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                StyledText {
                    text: "Kanso Installer"
                    font.pixelSize: Appearance.font.pixelSize.title
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Fedora Wayland Desktop Environment Setup"
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            // Step Pills
            RowLayout {
                spacing: 6
                Repeater {
                    model: ["1. Check", "2. Components", "3. Install", "4. Finish"]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        readonly property bool isCurrent: root.step === index
                        readonly property bool isDone: root.step > index
                        implicitWidth: stTxt.implicitWidth + 20
                        implicitHeight: 30
                        radius: 15
                        color: isCurrent
                            ? Appearance.colors.colPrimaryContainer
                            : (isDone ? Qt.alpha(Appearance.colors.colPrimary, 0.16) : Appearance.m3colors.m3surfaceContainerHigh)
                        border.width: 1
                        border.color: isCurrent ? Appearance.colors.colPrimary : Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)

                        StyledText {
                            id: stTxt
                            anchors.centerIn: parent
                            text: modelData
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: isCurrent ? Font.Bold : Font.Medium
                            color: isCurrent ? Appearance.colors.colOnPrimaryContainer : Appearance.m3colors.m3onSurface
                        }
                    }
                }
            }
        }

        // Main Content Card
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 14
            color: Appearance.m3colors.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)

            // Step 0: System Check
            ColumnLayout {
                visible: root.step === 0
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                StyledText {
                    text: "System & Dependency Check"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Verifying required packages and toolchains before installing Kanso."
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.depResults
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 54
                        radius: 10
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.22)

                        // Kanso accent bar
                        Rectangle {
                            width: 3
                            height: 24
                            radius: 2
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: modelData.ok ? Appearance.colors.colPrimary : "#bf616a"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 16
                            spacing: 12

                            MaterialSymbol {
                                text: modelData.ok ? "check_circle" : "error"
                                iconSize: 20
                                color: modelData.ok ? Appearance.colors.colPrimary : "#bf616a"
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    font.weight: Font.DemiBold
                                    color: Appearance.m3colors.m3onSurface
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.desc
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            StyledText {
                                text: modelData.ok ? "Ready" : "Missing"
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Bold
                                color: modelData.ok ? Appearance.colors.colPrimary : "#bf616a"
                            }
                        }
                    }
                }
            }

            // Step 1: Component Selection
            ColumnLayout {
                visible: root.step === 1
                anchors.fill: parent
                anchors.margins: 22
                spacing: 12

                StyledText {
                    text: "Select Components to Install"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Choose which parts of Kanso to deploy on this system."
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ConfigSwitch {
                    buttonIcon: "terminal"
                    text: "Unified Rust Binary (/usr/local/bin/kanso & kanso-tiler)"
                    checked: root.optRust
                    onClicked: root.optRust = !root.optRust
                }
                ConfigSwitch {
                    buttonIcon: "tune"
                    text: "Hyprland 0.57+ Lua Config (/etc/kanso/hypr/kanso.lua)"
                    checked: root.optHypr
                    onClicked: root.optHypr = !root.optHypr
                }
                ConfigSwitch {
                    buttonIcon: "layers"
                    text: "Quickshell Shell, Settings, Files, Software & Disks"
                    checked: root.optShell
                    onClicked: root.optShell = !root.optShell
                }
                ConfigSwitch {
                    buttonIcon: "login"
                    text: "GDM Wayland Session Entry (kanso.desktop)"
                    checked: root.optSession
                    onClicked: root.optSession = !root.optSession
                }
                ConfigSwitch {
                    buttonIcon: "folder"
                    text: "Set Kanso Files as Default File Manager (FileManager1 D-Bus)"
                    checked: root.optMime
                    onClicked: root.optMime = !root.optMime
                }
                Item { Layout.fillHeight: true }
            }

            // Step 2: Installing
            ColumnLayout {
                visible: root.step === 2
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                StyledText {
                    text: "Installing Kanso..."
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 8
                    radius: 4
                    color: Appearance.m3colors.m3surfaceContainerHigh
                    Rectangle {
                        width: parent.width * root.installProgress
                        height: parent.height
                        radius: 4
                        color: Appearance.colors.colPrimary
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 10
                    color: "#101216"
                    border.width: 1
                    border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)

                    ScrollView {
                        anchors.fill: parent
                        anchors.margins: 12
                        TextArea {
                            readOnly: true
                            text: root.installLog || "Running installer..."
                            color: "#d8dee9"
                            font.family: "JetBrains Mono"
                            font.pixelSize: 12
                            background: null
                        }
                    }
                }
            }

            // Step 3: Complete
            ColumnLayout {
                visible: root.step === 3
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                RowLayout {
                    spacing: 12
                    MaterialSymbol {
                        text: root.installSuccess ? "check_circle" : "warning"
                        iconSize: 32
                        color: root.installSuccess ? Appearance.colors.colPrimary : "#ebcb8b"
                    }
                    ColumnLayout {
                        spacing: 2
                        StyledText {
                            text: root.installSuccess ? "Kanso Installed Successfully" : "Installation Finished with Warnings"
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.Bold
                        }
                        StyledText {
                            text: "Log out and choose Kanso in GDM to start your Wayland session."
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // Footer Navigation
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            RippleButtonWithIcon {
                visible: root.step === 0
                buttonRadius: 10
                materialIcon: "refresh"
                mainText: "Re-check"
                onClicked: { root.checkingDeps = true; depCheckProc.running = true; }
            }

            RippleButtonWithIcon {
                visible: root.step === 1
                buttonRadius: 10
                materialIcon: "arrow_back"
                mainText: "Back"
                onClicked: root.step = 0
            }

            Item { Layout.fillWidth: true }

            RippleButtonWithIcon {
                visible: root.step === 0
                buttonRadius: 10
                materialIcon: "arrow_forward"
                mainText: "Continue"
                onClicked: root.step = 1
            }

            RippleButtonWithIcon {
                visible: root.step === 1
                buttonRadius: 10
                materialIcon: "download"
                mainText: "Install Kanso"
                onClicked: {
                    root.step = 2;
                    root.installing = true;
                    root.installProgress = 0.15;
                    root.installLog = "Starting Kanso installation...\n";
                    installProc.running = true;
                }
            }

            RippleButtonWithIcon {
                visible: root.step === 3
                buttonRadius: 10
                materialIcon: "close"
                mainText: "Close"
                onClicked: Qt.quit()
            }
        }
    }
}
