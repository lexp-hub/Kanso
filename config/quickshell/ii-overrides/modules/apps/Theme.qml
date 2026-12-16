pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

QtObject {
    id: root

    // Inverted Nord 3-Gray + 1-Accent palette from ~/.cache/kanso/palette.json
    property string mode: "dark"
    property string preset: "nord"
    property string seedHex: "#88c0d0"
    property color surface: "#2e3440"
    property color surfaceContainerLowest: "#2e3440"
    property color surfaceContainerLow: "#2e3440"
    property color surfaceContainer: "#242933"
    property color surfaceContainerHigh: "#242933"
    property color surfaceContainerHighest: "#1d212a"
    property color onSurface: Qt.color("#eceff4")
    property color onSurfaceVariant: Qt.color("#b4bece")

    property color primary: Qt.color("#88c0d0")
    property color onPrimary: Qt.color("#242933")
    property color primaryContainer: Qt.color("#2a3d49")
    property color onPrimaryContainer: Qt.color("#eceff4")
    property color secondary: Qt.color("#88c0d0")
    property color secondaryContainer: Qt.color("#2a3d49")
    property color onSecondaryContainer: Qt.color("#eceff4")
    property color tertiary: Qt.color("#88c0d0")
    property color tertiaryContainer: Qt.color("#2a3d49")
    property color onTertiaryContainer: Qt.color("#eceff4")
    property color outline: Qt.color("#6d7788")
    property color outlineVariant: Qt.color("#1d212a")
    property color error: Qt.color("#e06c75")
    property color errorContainer: Qt.color("#5c2830")
    property color onErrorContainer: Qt.color("#ffe0e3")
    property color success: Qt.color("#a3be8c")

    // Spacing tokens
    readonly property int space4: 4
    readonly property int space8: 8
    readonly property int space12: 12
    readonly property int space16: 16
    readonly property int space20: 20
    readonly property int space24: 24
    readonly property int space28: 28

    // Radius tokens
    readonly property int radiusPill: 9999
    readonly property int radiusLarge: 28
    readonly property int radiusCard: 20
    readonly property int radiusMedium: 16
    readonly property int radiusSmall: 8

    // Typography tokens
    readonly property string fontFamily: Appearance.font ? Appearance.font.family.main : "Inter"
    readonly property string monoFont: Appearance.font ? Appearance.font.family.monospace : "JetBrains Mono NF"
    readonly property int titleLarge: 22
    readonly property int titleMedium: 16
    readonly property int bodyLarge: 15
    readonly property int bodyMedium: 13
    readonly property int bodySmall: 12
    readonly property int labelLarge: 13

    function applyPaletteJson(raw) {
        try {
            if (!raw || !raw.trim()) return;
            const p = JSON.parse(raw);
            if (p.mode) root.mode = p.mode;
            if (p.preset) root.preset = p.preset;
            if (p.seedHex) root.seedHex = p.seedHex;
            if (p.surface) root.surface = p.surface;
            if (p.surfaceContainerLowest) root.surfaceContainerLowest = p.surfaceContainerLowest;
            if (p.surfaceContainerLow) root.surfaceContainerLow = p.surfaceContainerLow;
            if (p.surfaceContainer) root.surfaceContainer = p.surfaceContainer;
            if (p.surfaceContainerHigh) root.surfaceContainerHigh = p.surfaceContainerHigh;
            if (p.surfaceContainerHighest) root.surfaceContainerHighest = p.surfaceContainerHighest;
            if (p.onSurface) root.onSurface = p.onSurface;
            if (p.onSurfaceVariant) root.onSurfaceVariant = p.onSurfaceVariant;
            if (p.primary) root.primary = p.primary;
            if (p.onPrimary) root.onPrimary = p.onPrimary;
            if (p.primaryContainer) root.primaryContainer = p.primaryContainer;
            if (p.onPrimaryContainer) root.onPrimaryContainer = p.onPrimaryContainer;
            if (p.secondary) root.secondary = p.secondary;
            if (p.secondaryContainer) root.secondaryContainer = p.secondaryContainer;
            if (p.onSecondaryContainer) root.onSecondaryContainer = p.onSecondaryContainer;
            if (p.tertiary) root.tertiary = p.tertiary;
            if (p.tertiaryContainer) root.tertiaryContainer = p.tertiaryContainer;
            if (p.onTertiaryContainer) root.onTertiaryContainer = p.onTertiaryContainer;
            if (p.outline) root.outline = p.outline;
            if (p.outlineVariant) root.outlineVariant = p.outlineVariant;
            if (p.error) root.error = p.error;
            if (p.errorContainer) root.errorContainer = p.errorContainer;
            if (p.onErrorContainer) root.onErrorContainer = p.onErrorContainer;
            if (p.success) root.success = p.success;
        } catch (e) {}
    }

    function reloadPalette() {
        _paletteWatcher.reload();
    }

    property var _paletteWatcher: FileView {
        path: (Quickshell.env("HOME") || "/home/lex") + "/.cache/kanso/palette.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.applyPaletteJson(text())
    }
}
