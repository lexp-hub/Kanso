pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Wayland

Singleton {
    id: root

    function findPinnedIndex(appId) {
        if (!appId) return -1;
        const target = appId.toLowerCase();
        const pinned = Config.options?.dock.pinnedApps ?? [];
        for (let i = 0; i < pinned.length; i++) {
            if (pinned[i].toLowerCase() === target) return i;
        }
        return -1;
    }

    function isPinned(appId) {
        return findPinnedIndex(appId) !== -1;
    }

    function pinApp(appId) {
        if (!appId || isPinned(appId)) return;
        Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.concat([appId]);
    }

    function removePin(appId) {
        const idx = findPinnedIndex(appId);
        if (idx === -1) return;
        const pinned = Config.options.dock.pinnedApps;
        Config.options.dock.pinnedApps = pinned.slice(0, idx).concat(pinned.slice(idx + 1));
    }

    function togglePin(appId) {
        if (root.isPinned(appId)) {
            removePin(appId);
        } else {
            pinApp(appId);
        }
    }

    function moveLeft(appId) {
        const idx = findPinnedIndex(appId);
        if (idx <= 0) return;
        const pinned = Config.options.dock.pinnedApps;
        Config.options.dock.pinnedApps = pinned.slice(0, idx - 1)
            .concat([pinned[idx], pinned[idx - 1]])
            .concat(pinned.slice(idx + 1));
    }

    function moveRight(appId) {
        const idx = findPinnedIndex(appId);
        const pinned = Config.options.dock.pinnedApps;
        if (idx === -1 || idx >= pinned.length - 1) return;
        Config.options.dock.pinnedApps = pinned.slice(0, idx)
            .concat([pinned[idx + 1], pinned[idx]])
            .concat(pinned.slice(idx + 2));
    }

    function canMoveLeft(appId) {
        return findPinnedIndex(appId) > 0;
    }

    function canMoveRight(appId) {
        const idx = findPinnedIndex(appId);
        const pinned = Config.options?.dock.pinnedApps ?? [];
        return idx !== -1 && idx < pinned.length - 1;
    }

    function moveTo(appId, targetIndex) {
        const idx = findPinnedIndex(appId);
        const pinned = Config.options?.dock.pinnedApps ?? [];
        if (idx === -1 || targetIndex < 0 || targetIndex >= pinned.length || idx === targetIndex) return;
        const copy = pinned.slice();
        const item = copy.splice(idx, 1)[0];
        copy.splice(targetIndex, 0, item);
        Config.options.dock.pinnedApps = copy;
    }

    property list<var> apps: {
        var map = new Map();

        // Pinned apps
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            if (!map.has(appId.toLowerCase())) map.set(appId.toLowerCase(), ({
                pinned: true,
                launchId: appId,
                toplevels: []
            }));
        }

        // Separator
        if (pinnedApps.length > 0) {
            map.set("SEPARATOR", { pinned: false, launchId: "SEPARATOR", toplevels: [] });
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const rawKey = toplevel.appId.toLowerCase();
            let key = rawKey;
            if (rawKey === "org.quickshell" && map.has("org.kansode.settings")) key = "org.kansode.settings";
            if (rawKey === "org.gnome.nautilus" && map.has("org.kansode.files")) key = "org.kansode.files";
            if (!map.has(key)) map.set(key, ({
                pinned: false,
                launchId: toplevel.appId,
                toplevels: []
            }));
            map.get(key).toplevels.push(toplevel);
        }

        var values = [];

        for (const [key, value] of map) {
            values.push(appEntryComp.createObject(null, { appId: key, launchId: value.launchId ?? key, toplevels: value.toplevels, pinned: value.pinned }));
        }

        return values;
    }

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property string launchId
        required property list<var> toplevels
        required property bool pinned
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
