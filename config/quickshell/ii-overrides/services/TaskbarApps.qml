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

    function isFolderId(appId) {
        return typeof appId === "string" && appId.startsWith("folder:");
    }

    function getFolder(folderId) {
        if (!isFolderId(folderId)) return null;
        const targetId = folderId.slice("folder:".length);
        const folders = Config.options?.dock.folders ?? [];
        for (let i = 0; i < folders.length; i++) {
            if (folders[i]?.id === targetId) return folders[i];
        }
        return null;
    }

    function createFolder(name, initialApps) {
        const slugBase = (name || "Folder").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "folder";
        const folders = (Config.options?.dock.folders ?? []).slice();
        let id = slugBase;
        let counter = 2;
        while (folders.some(f => f?.id === id)) {
            id = slugBase + "-" + counter;
            counter++;
        }
        const appsList = (initialApps || []).slice();
        folders.push({ id: id, name: name || "Folder", apps: appsList });
        Config.options.dock.folders = folders;

        const folderKey = "folder:" + id;
        let pinned = (Config.options?.dock.pinnedApps ?? []).slice();
        // Remove initialApps from top-level pinnedApps if moving them into the new folder
        pinned = pinned.filter(p => !appsList.some(a => a.toLowerCase() === p.toLowerCase()));
        pinned.push(folderKey);
        Config.options.dock.pinnedApps = pinned;
        return folderKey;
    }

    function createFolderFromDrop(targetAppId, draggedAppId) {
        if (!targetAppId || !draggedAppId || targetAppId.toLowerCase() === draggedAppId.toLowerCase()) return "";
        const targetIdx = findPinnedIndex(targetAppId);
        const folders = (Config.options?.dock.folders ?? []).slice();
        let id = "folder";
        let counter = 1;
        while (folders.some(f => f?.id === id)) {
            id = "folder-" + counter;
            counter++;
        }
        folders.push({ id: id, name: "Folder", apps: [targetAppId, draggedAppId] });
        Config.options.dock.folders = folders;

        const folderKey = "folder:" + id;
        let pinned = (Config.options?.dock.pinnedApps ?? []).slice();
        if (targetIdx >= 0 && targetIdx < pinned.length) {
            pinned[targetIdx] = folderKey;
        } else {
            pinned.push(folderKey);
        }
        pinned = pinned.filter(p => p.toLowerCase() !== draggedAppId.toLowerCase());
        Config.options.dock.pinnedApps = pinned;
        return folderKey;
    }

    function addAppToFolder(appId, folderId) {
        if (!appId || !isFolderId(folderId)) return;
        const targetId = folderId.slice("folder:".length);
        const folders = (Config.options?.dock.folders ?? []).map(f => {
            if (f?.id !== targetId) return f;
            const apps = (f.apps ?? []).slice();
            if (!apps.some(a => a.toLowerCase() === appId.toLowerCase())) {
                apps.push(appId);
            }
            return { id: f.id, name: f.name, apps: apps };
        });
        Config.options.dock.folders = folders;
        removePin(appId);
    }

    function removeAppFromFolder(appId, folderId) {
        if (!appId || !isFolderId(folderId)) return;
        const targetId = folderId.slice("folder:".length);
        const folders = (Config.options?.dock.folders ?? []).map(f => {
            if (f?.id !== targetId) return f;
            const apps = (f.apps ?? []).filter(a => a.toLowerCase() !== appId.toLowerCase());
            return { id: f.id, name: f.name, apps: apps };
        });
        Config.options.dock.folders = folders;
    }

    function deleteFolder(folderId) {
        if (!isFolderId(folderId)) return;
        const targetId = folderId.slice("folder:".length);
        Config.options.dock.folders = (Config.options?.dock.folders ?? []).filter(f => f?.id !== targetId);
        removePin(folderId);
    }

    property list<var> apps: {
        var map = new Map();

        // Pinned apps & folders
        const pinnedApps = Config.options?.dock.pinnedApps ?? [];
        for (const appId of pinnedApps) {
            if (isFolderId(appId)) {
                const folder = getFolder(appId);
                if (folder && !map.has(appId.toLowerCase())) {
                    map.set(appId.toLowerCase(), ({
                        pinned: true,
                        isFolder: true,
                        folderName: folder.name ?? "Folder",
                        folderApps: folder.apps ?? [],
                        launchId: appId,
                        toplevels: []
                    }));
                }
            } else if (!map.has(appId.toLowerCase())) {
                map.set(appId.toLowerCase(), ({
                    pinned: true,
                    isFolder: false,
                    folderName: "",
                    folderApps: [],
                    launchId: appId,
                    toplevels: []
                }));
            }
        }

        // Separator
        if (pinnedApps.length > 0) {
            map.set("SEPARATOR", { pinned: false, isFolder: false, folderName: "", folderApps: [], launchId: "SEPARATOR", toplevels: [] });
        }

        // Ignored apps
        const ignoredRegexStrings = Config.options?.dock.ignoredAppRegexes ?? [];
        const ignoredRegexes = ignoredRegexStrings.map(pattern => new RegExp(pattern, "i"));
        // Helper to check if an app key exists directly or inside a pinned folder
        function hasPinnedAppOrFolder(appKey) {
            if (map.has(appKey)) return true;
            for (const [, pVal] of map) {
                if (pVal.isFolder && (pVal.folderApps ?? []).some(a => a.toLowerCase() === appKey)) return true;
            }
            return false;
        }

        // Open windows
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (ignoredRegexes.some(re => re.test(toplevel.appId))) continue;
            const rawKey = (toplevel.appId || "").toLowerCase();
            let key = rawKey;
            if (rawKey === "org.quickshell") {
                const t = (toplevel.title || "").toLowerCase();
                if (t.includes("files") || t.includes("open file") || t.includes("save file") || t.includes("select folder") || t.includes("choose")) key = "org.kansode.files";
                else if (t.includes("editor")) key = "org.kansode.editor";
                else if (t.includes("calculator")) key = "org.kansode.calculator";
                else if (t.includes("image viewer")) key = "org.kansode.imageviewer";
                else if (t.includes("document")) key = "org.kansode.documentviewer";
                else if (t.includes("camera")) key = "org.kansode.camera";
                else if (t.includes("system monitor")) key = "org.kansode.systemmonitor";
                else if (t.includes("software")) key = "org.kansode.software";
                else if (t.includes("disks")) key = "org.kansode.disks";
                else if (t.includes("steam theme")) key = "org.kansode.steamtheme";
                else if (t.includes("logs")) key = "org.kansode.logs";
                else if (t.includes("boxes")) key = "org.kansode.boxes";
                else if (t.includes("color profiles")) key = "org.kansode.colorprofiles";
                else if (t.includes("help")) key = "org.kansode.help";
                else if (t.includes("mermaid")) key = "org.kansode.mermaid";
                else if (t.includes("problem reporting")) key = "org.kansode.problemreporting";
                else if (t.includes("settings")) key = "org.kansode.settings";
            }
            // Match common desktop ID <-> Wayland/X11 class aliases (including apps inside folders)
            if (rawKey === "org.gnome.nautilus" && hasPinnedAppOrFolder("org.kansode.files")) key = "org.kansode.files";
            if ((key === "org.kansode.files" || rawKey === "org.kansode.files") && hasPinnedAppOrFolder("org.gnome.nautilus")) key = "org.gnome.nautilus";
            if (rawKey === "packettracer" && hasPinnedAppOrFolder("ciscopackettracer-9.0.1")) key = "ciscopackettracer-9.0.1";
            if (rawKey === "discord" && hasPinnedAppOrFolder("com.discordapp.discord")) key = "com.discordapp.discord";
            if ((rawKey === "code" || rawKey === "code-url-handler") && hasPinnedAppOrFolder("com.microsoft.vscode")) key = "com.microsoft.vscode";
            if (rawKey === "spotify" && hasPinnedAppOrFolder("com.spotify.client")) key = "com.spotify.client";
            if ((rawKey === "gimp" || rawKey.startsWith("gimp-")) && hasPinnedAppOrFolder("org.gimp.gimp")) key = "org.gimp.gimp";
            if (rawKey === "krita" && hasPinnedAppOrFolder("org.kde.krita")) key = "org.kde.krita";
            if (rawKey === "soffice.bin" && hasPinnedAppOrFolder("libreoffice-writer")) key = "libreoffice-writer";

            // Generic fallback: match pinned entry (or folder app) whose DesktopEntry startupClass or suffix matches rawKey
            if (!map.has(key) && key === rawKey) {
                for (const [pKey, pVal] of map) {
                    if (!pVal.pinned || pVal.isFolder) continue;
                    const de = DesktopEntries.heuristicLookup(pVal.launchId);
                    const wm = (de?.startupClass || "").toLowerCase();
                    if ((wm && wm === rawKey) || pKey.endsWith("." + rawKey)) {
                        key = pKey;
                        break;
                    }
                }
            }

            // If this app is inside a pinned Dash folder, attach to the folder instead of spawning a duplicate icon!
            if (!map.has(key)) {
                let matchedFolder = null;
                for (const [, pVal] of map) {
                    if (!pVal.isFolder) continue;
                    const fApps = pVal.folderApps ?? [];
                    if (fApps.some(a => {
                        const al = a.toLowerCase();
                        if (al === key || al === rawKey || al.endsWith("." + rawKey)) return true;
                        const de = DesktopEntries.heuristicLookup(a);
                        const wm = (de?.startupClass || "").toLowerCase();
                        return wm && wm === rawKey;
                    })) {
                        matchedFolder = pVal;
                        break;
                    }
                }
                if (matchedFolder) {
                    matchedFolder.toplevels.push(toplevel);
                    continue;
                }
            }

            if (!map.has(key)) map.set(key, ({
                pinned: false,
                isFolder: false,
                folderName: "",
                folderApps: [],
                launchId: key !== rawKey ? key : toplevel.appId,
                toplevels: []
            }));
            map.get(key).toplevels.push(toplevel);
        }

        var values = [];

        for (const [key, value] of map) {
            values.push(appEntryComp.createObject(null, {
                appId: key,
                launchId: value.launchId ?? key,
                toplevels: value.toplevels,
                pinned: value.pinned,
                isFolder: value.isFolder ?? false,
                folderName: value.folderName ?? "",
                folderApps: value.folderApps ?? []
            }));
        }

        return values;
    }

    component TaskbarAppEntry: QtObject {
        id: wrapper
        required property string appId
        required property string launchId
        required property list<var> toplevels
        required property bool pinned
        property bool isFolder: false
        property string folderName: ""
        property list<string> folderApps: []
    }
    Component {
        id: appEntryComp
        TaskbarAppEntry {}
    }
}
