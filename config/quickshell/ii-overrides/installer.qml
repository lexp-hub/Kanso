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
    width: 980
    height: 660
    minimumWidth: 780
    minimumHeight: 560
    color: Appearance.m3colors.m3background
    title: "Kanso Installer"

    // 0: Language & Keyboard, 1: Time & Region, 2: Identity & Style, 3: System Check & Components, 4: Installing, 5: Complete
    property int step: 0
    property string selectedLang: "en_US"
    property string selectedKb: "it"
    property string selectedTz: "Europe/Rome"
    property string selectedTimeFmt: "hh:mm"
    property string deviceName: "kanso-pc"
    property bool darkMode: true
    property string logoChoice: "kanso-k" // "kanso-k" | "kanji"

    property string detectedDistro: "Linux"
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
distro = "Linux"
try:
    with open("/etc/os-release") as f:
        for line in f:
            if line.startswith("PRETTY_NAME="):
                distro = line.split("=", 1)[1].strip().strip('"')
                break
except Exception:
    pass
checks = [
    ("Hyprland", shutil.which("hyprland") is not None, "Wayland Compositor"),
    ("Quickshell", shutil.which("qs") is not None, "Desktop Shell Runtime"),
    ("Rust / Cargo", shutil.which("cargo") is not None, "Native Binary Compiler"),
    ("GTK4 Devel", subprocess.run(["pkg-config", "--exists", "gtk4"], stderr=subprocess.DEVNULL).returncode == 0, "Native App Toolkit"),
    ("Libadwaita", subprocess.run(["pkg-config", "--exists", "libadwaita-1"], stderr=subprocess.DEVNULL).returncode == 0, "Adaptive UI Library"),
    ("Wayland Portal", shutil.which("xdg-desktop-portal") is not None, "Screen Share & File Portals")
]
print(json.dumps({"distro": distro, "checks": [{"name": n, "ok": ok, "desc": d} for n, ok, d in checks]}))
`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.detectedDistro = data.distro || "Linux";
                    root.depResults = data.checks || [];
                } catch (e) {
                    root.depResults = [];
                }
            }
        }
    }

    Process {
        id: installProc
        command: ["bash", "-c", "cd /home/lex/Desktop/Kanso && ./install.sh"]
        stdout: SplitParser {
            onRead: data => {
                root.installLog += data + "\n";
                root.installProgress = Math.min(0.95, root.installProgress + 0.07);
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
            // Apply user preferences selected during setup
            Config.options.time.format = root.selectedTimeFmt;
            if (root.selectedLang !== "en_US") Config.options.language.ui = root.selectedLang;
            Quickshell.execDetached(["hyprctl", "keyword", "input:kb_layout", root.selectedKb]);
            root.step = 5;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14

        // Top Header + Step Pills
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Image {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                sourceSize: Qt.size(34, 34)
                fillMode: Image.PreserveAspectFit
                smooth: true
                source: "file:///home/lex/.local/share/icons/hicolor/scalable/apps/kanso-de.svg"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                StyledText {
                    text: "Kanso System Installer"
                    font.pixelSize: Appearance.font.pixelSize.title
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: root.detectedDistro + "  •  Wayland Desktop Setup"
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            RowLayout {
                spacing: 5
                Repeater {
                    model: ["Language", "Time", "Identity", "System", "Install", "Done"]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        readonly property bool isCurrent: root.step === index
                        readonly property bool isDone: root.step > index
                        implicitWidth: stTxt.implicitWidth + 16
                        implicitHeight: 28
                        radius: 14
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

        // Main Stage Card
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 14
            color: Appearance.m3colors.m3surfaceContainerLow
            border.width: 1
            border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)

            // Step 0: Language & Keyboard
            ColumnLayout {
                visible: root.step === 0
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                StyledText {
                    text: "Welcome to Kanso"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Choose your interface language and keyboard layout for the desktop session."
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ContentSubsection {
                    title: "Interface Language"
                    Layout.fillWidth: true
                    StyledComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "language"
                        textRole: "label"
                        model: [
                            { label: "English (United States)", val: "en_US" },
                            { label: "Italiano (Italia)", val: "it_IT" },
                            { label: "Français (France)", val: "fr_FR" },
                            { label: "Deutsch (Deutschland)", val: "de_DE" },
                            { label: "Español (España)", val: "es_ES" }
                        ]
                        currentIndex: Math.max(0, model.findIndex(x => x.val === root.selectedLang))
                        onActivated: idx => root.selectedLang = model[idx].val
                    }
                }

                ContentSubsection {
                    title: "Keyboard Layout"
                    Layout.fillWidth: true
                    StyledComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "keyboard"
                        textRole: "label"
                        model: [
                            { label: "Italian (IT)", val: "it" },
                            { label: "English (US)", val: "us" },
                            { label: "English (UK)", val: "gb" },
                            { label: "French (FR)", val: "fr" },
                            { label: "German (DE)", val: "de" },
                            { label: "Spanish (ES)", val: "es" }
                        ]
                        currentIndex: Math.max(0, model.findIndex(x => x.val === root.selectedKb))
                        onActivated: idx => root.selectedKb = model[idx].val
                    }
                }
                Item { Layout.fillHeight: true }
            }

            // Step 1: Timezone & Clock
            ColumnLayout {
                visible: root.step === 1
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                StyledText {
                    text: "Date, Time & Timezone"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Configure your region timezone and preferred clock display format."
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ContentSubsection {
                    title: "Timezone"
                    Layout.fillWidth: true
                    StyledComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "public"
                        textRole: "label"
                        model: [
                            { label: "Europe / Rome (CET)", val: "Europe/Rome" },
                            { label: "Europe / London (GMT)", val: "Europe/London" },
                            { label: "Europe / Berlin (CET)", val: "Europe/Berlin" },
                            { label: "America / New York (EST)", val: "America/New_York" },
                            { label: "Asia / Tokyo (JST)", val: "Asia/Tokyo" },
                            { label: "UTC", val: "UTC" }
                        ]
                        currentIndex: Math.max(0, model.findIndex(x => x.val === root.selectedTz))
                        onActivated: idx => root.selectedTz = model[idx].val
                    }
                }

                ContentSubsection {
                    title: "Clock Format"
                    Layout.fillWidth: true
                    ConfigSelectionArray {
                        currentValue: root.selectedTimeFmt
                        onSelected: v => root.selectedTimeFmt = v
                        options: [
                            { displayName: "24-hour", icon: "schedule", value: "hh:mm" },
                            { displayName: "12-hour (AM/PM)", icon: "schedule", value: "h:mm AP" }
                        ]
                    }
                }
                Item { Layout.fillHeight: true }
            }

            // Step 2: Identity, Logo & Theme
            ColumnLayout {
                visible: root.step === 2
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                StyledText {
                    text: "System Identity & Appearance"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    text: "Personalize your device name, brand emblem, and default visual theme."
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                ContentSubsection {
                    title: "Device Hostname"
                    Layout.fillWidth: true
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 44
                        radius: 10
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1
                        border.color: hostInput.activeFocus ? Appearance.colors.colPrimary : Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.25)
                        TextInput {
                            id: hostInput
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: Text.AlignVCenter
                            color: Appearance.m3colors.m3onSurface
                            text: root.deviceName
                            onTextChanged: root.deviceName = text
                        }
                    }
                }

                ContentSubsection {
                    title: "System Emblem"
                    Layout.fillWidth: true
                    ConfigSelectionArray {
                        currentValue: root.logoChoice
                        onSelected: v => root.logoChoice = v
                        options: [
                            { displayName: "Kanso K (Official)", icon: "verified", value: "kanso-k" },
                            { displayName: "Kanji 簡素", icon: "translate", value: "kanji" }
                        ]
                    }
                }

                ConfigSwitch {
                    buttonIcon: "dark_mode"
                    text: "Use Dark Theme by Default"
                    checked: root.darkMode
                    onClicked: root.darkMode = !root.darkMode
                }
                Item { Layout.fillHeight: true }
            }

            // Step 3: Dependency Check & Components
            ColumnLayout {
                visible: root.step === 3
                anchors.fill: parent
                anchors.margins: 24
                spacing: 12

                StyledText {
                    text: "System Check & Components"
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.weight: Font.Bold
                    color: Appearance.m3colors.m3onSurface
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 205
                    clip: true
                    spacing: 4
                    model: root.depResults
                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 44
                        radius: 10
                        color: Appearance.m3colors.m3surfaceContainerHigh
                        border.width: 1
                        border.color: Qt.alpha(Appearance.m3colors.m3outlineVariant, 0.22)

                        Rectangle {
                            width: 3
                            height: 20
                            radius: 2
                            anchors.left: parent.left
                            anchors.leftMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: modelData.ok ? Appearance.colors.colPrimary : "#bf616a"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 14
                            spacing: 10
                            MaterialSymbol {
                                text: modelData.ok ? "check_circle" : "error"
                                iconSize: 18
                                color: modelData.ok ? Appearance.colors.colPrimary : "#bf616a"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.name + "  —  " + modelData.desc
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.m3colors.m3onSurface
                                elide: Text.ElideRight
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

                ConfigSwitch {
                    buttonIcon: "terminal"
                    text: "Unified Rust Binary + Hyprland Lua + Quickshell Apps"
                    checked: root.optRust && root.optHypr && root.optShell
                    onClicked: {
                        const next = !(root.optRust && root.optHypr && root.optShell);
                        root.optRust = next; root.optHypr = next; root.optShell = next;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "login"
                    text: "Register Display Manager Session & Default File Manager"
                    checked: root.optSession && root.optMime
                    onClicked: {
                        const next = !(root.optSession && root.optMime);
                        root.optSession = next; root.optMime = next;
                    }
                }
            }

            // Step 4: Installing
            ColumnLayout {
                visible: root.step === 4
                anchors.fill: parent
                anchors.margins: 24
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

            // Step 5: Complete
            ColumnLayout {
                visible: root.step === 5
                anchors.fill: parent
                anchors.margins: 24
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
                            text: root.installSuccess ? "Kanso Setup Complete" : "Setup Finished with Warnings"
                            font.pixelSize: Appearance.font.pixelSize.larger
                            font.weight: Font.Bold
                        }
                        StyledText {
                            text: `Language: ${root.selectedLang} • Keyboard: ${root.selectedKb} • Timezone: ${root.selectedTz}`
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // Footer Buttons
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            RippleButtonWithIcon {
                visible: root.step > 0 && root.step < 4
                buttonRadius: 10
                materialIcon: "arrow_back"
                mainText: "Back"
                onClicked: root.step = root.step - 1
            }

            Item { Layout.fillWidth: true }

            RippleButtonWithIcon {
                visible: root.step < 3
                buttonRadius: 10
                materialIcon: "arrow_forward"
                mainText: "Next"
                onClicked: root.step = root.step + 1
            }

            RippleButtonWithIcon {
                visible: root.step === 3
                buttonRadius: 10
                materialIcon: "download"
                mainText: "Install Kanso"
                onClicked: {
                    root.step = 4;
                    root.installing = true;
                    root.installProgress = 0.12;
                    root.installLog = `Configuring (${root.selectedLang}, ${root.selectedKb}, ${root.selectedTz})...\n`;
                    installProc.running = true;
                }
            }

            RippleButtonWithIcon {
                visible: root.step === 5
                buttonRadius: 10
                materialIcon: "close"
                mainText: "Finish"
                onClicked: Qt.quit()
            }
        }
    }
}
