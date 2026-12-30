pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root

    readonly property string configPath: {
        const home = Quickshell.env("HOME") || "";
        return home ? `${home}/.config/kanso/displays.json` : "";
    }

    property var profiles: ({})
    property bool loaded: false
    property bool _applyAfterRead: false
    property string lastError: ""

    function luaStr(val) {
        return String(val ?? "")
            .replace(/\\/g, "\\\\")
            .replace(/"/g, '\\"')
            .replace(/[\r\n]/g, "");
    }

    function normalizeScale(scale) {
        if (scale === "auto" || scale === null || scale === undefined || scale === "") {
            return "auto";
        }
        const n = Number(scale);
        if (!isFinite(n) || n <= 0) return "auto";
        return Math.round(n * 10000) / 10000;
    }

    function buildMonitorLua(spec) {
        const output = luaStr(spec?.output || "");
        if (!output) return "";

        if (spec.disabled === true) {
            return `hl.monitor({ output = "${output}", disabled = true })`;
        }

        const fields = [`output = "${output}"`, `disabled = false`];

        const mode = luaStr(spec.mode || "preferred");
        fields.push(`mode = "${mode}"`);

        const pos = luaStr(spec.position || "auto");
        fields.push(`position = "${pos}"`);

        const scaleVal = normalizeScale(spec.scale);
        if (scaleVal === "auto") {
            fields.push(`scale = "auto"`);
        } else {
            fields.push(`scale = ${scaleVal}`);
        }

        const transform = Math.max(0, Math.min(7, parseInt(spec.transform ?? 0) || 0));
        fields.push(`transform = ${transform}`);

        // Always emit mirror explicitly so clearing a mirror resets mirrorOf to "none".
        const mirrorTarget = luaStr(spec.mirror || "");
        fields.push(`mirror = "${mirrorTarget}"`);

        if (spec.includeVrr === true && spec.vrr !== undefined && spec.vrr !== null) {
            const vrrInt = (spec.vrr === true || Number(spec.vrr) > 0) ? 1 : 0;
            fields.push(`vrr = ${vrrInt}`);
        }

        if (spec.sdrbrightness !== undefined && spec.sdrbrightness !== null) {
            const sdr = Number(spec.sdrbrightness);
            if (isFinite(sdr)) {
                const clamped = Math.round(Math.max(0.25, Math.min(1.0, sdr)) * 100) / 100;
                fields.push(`sdrbrightness = ${clamped}`);
            }
        }

        return `hl.monitor({ ${fields.join(", ")} })`;
    }

    function load() {
        if (!root.configPath) return;
        root._applyAfterRead = true;
        readProc.running = false;
        readProc.running = true;
    }

    function refreshProfiles() {
        if (!root.configPath) return;
        root._applyAfterRead = false;
        readProc.running = false;
        readProc.running = true;
    }

    function getSavedProfile(name) {
        if (!name || !root.profiles) return null;
        return root.profiles[name] || null;
    }

    function getSavedPosition(name) {
        const p = getSavedProfile(name);
        return (p && typeof p.position === "string" && p.position.length > 0) ? p.position : "";
    }

    function _writeProfiles(nextProfiles) {
        root.profiles = nextProfiles;
        if (!root.configPath) return;
        const payload = JSON.stringify(nextProfiles, null, 2);
        const pyScript = [
            "import json, os, sys",
            "path = sys.argv[1]",
            "data = json.loads(sys.argv[2])",
            "os.makedirs(os.path.dirname(path), exist_ok=True)",
            "tmp = path + '.tmp'",
            "with open(tmp, 'w', encoding='utf-8') as f:",
            "    json.dump(data, f, indent=2)",
            "    f.write('\\n')",
            "os.replace(tmp, path)"
        ].join("\n");
        writeProc.command = ["python3", "-c", pyScript, root.configPath, payload];
        writeProc.running = false;
        writeProc.running = true;
    }

    function saveProfile(name, description, spec) {
        if (!name) return;
        const next = Object.assign({}, root.profiles || {});
        if (spec.disabled === true) {
            const prev = next[name] || {};
            next[name] = Object.assign({}, prev, {
                description: String(description || prev.description || ""),
                disabled: true
            });
        } else {
            next[name] = {
                description: String(description || ""),
                mode: String(spec.mode || "preferred"),
                position: String(spec.position || "auto"),
                scale: normalizeScale(spec.scale),
                transform: Math.max(0, Math.min(7, parseInt(spec.transform ?? 0) || 0)),
                vrr: (spec.vrr === true || Number(spec.vrr) > 0) ? 1 : 0,
                includeVrr: spec.includeVrr === true,
                mirror: String(spec.mirror || ""),
                disabled: false,
                sdrbrightness: spec.sdrbrightness !== undefined && spec.sdrbrightness !== null
                    ? Math.round(Math.max(0.25, Math.min(1.0, Number(spec.sdrbrightness))) * 100) / 100
                    : 1.0
            };
        }
        _writeProfiles(next);
    }

    function clearProfile(name) {
        if (!name || !root.profiles || !(name in root.profiles)) return;
        const next = Object.assign({}, root.profiles);
        delete next[name];
        _writeProfiles(next);
    }

    function applySavedProfiles() {
        const keys = Object.keys(root.profiles || {});
        if (keys.length === 0) return;
        applyMonitorsQueryProc.running = false;
        applyMonitorsQueryProc.running = true;
    }

    function _applyMatchingProfiles(connectedMonitors) {
        if (!Array.isArray(connectedMonitors) || connectedMonitors.length === 0) return;

        // Determine final enabled status first so we never disable all monitors.
        const plannedSpecs = [];
        let enabledCount = 0;

        for (const m of connectedMonitors) {
            const name = m.name || "";
            const desc = (m.description || "").trim();
            const saved = root.profiles ? root.profiles[name] : null;
            const matches = saved && saved.description && saved.description.trim() === desc;

            if (!matches) {
                if (!m.disabled) enabledCount++;
                continue;
            }

            if (saved.disabled === true) {
                plannedSpecs.push({ mon: m, saved: saved, wantsDisable: true });
            } else {
                enabledCount++;
                plannedSpecs.push({ mon: m, saved: saved, wantsDisable: false });
            }
        }

        const luaParts = [];
        const vrrSupported = (m) => !!(m.hardwareDetails && m.hardwareDetails.vrrCapable);

        // Apply enables/modes first, then disables.
        for (const item of plannedSpecs) {
            if (item.wantsDisable) continue;
            const s = item.saved;
            const spec = {
                output: item.mon.name,
                disabled: false,
                mode: s.mode || "preferred",
                position: s.position || "auto",
                scale: s.scale !== undefined ? s.scale : "auto",
                transform: s.transform ?? 0,
                mirror: s.mirror || "",
                includeVrr: vrrSupported(item.mon) && s.includeVrr === true,
                vrr: s.vrr ?? 0,
                sdrbrightness: s.sdrbrightness !== undefined ? s.sdrbrightness : 1.0
            };
            // Avoid mirroring a missing or self monitor.
            if (spec.mirror && (spec.mirror === spec.output || !connectedMonitors.some(cm => cm.name === spec.mirror))) {
                spec.mirror = "";
            }
            const lua = buildMonitorLua(spec);
            if (lua) luaParts.push(lua);
        }

        for (const item of plannedSpecs) {
            if (!item.wantsDisable) continue;
            if (enabledCount <= 0) continue; // Safety guard: never leave 0 enabled monitors.
            const lua = buildMonitorLua({ output: item.mon.name, disabled: true });
            if (lua) luaParts.push(lua);
        }

        if (luaParts.length === 0) return;
        applyProc.command = ["hyprctl", "-i", "0", "eval", luaParts.join("; ")];
        applyProc.running = false;
        applyProc.running = true;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "monitoradded" || event.name === "monitoraddedv2") {
                if (Object.keys(root.profiles || {}).length > 0) {
                    hotplugTimer.restart();
                }
            }
        }
    }

    Timer {
        id: hotplugTimer
        interval: 500
        repeat: false
        onTriggered: root.applySavedProfiles()
    }

    Process {
        id: readProc
        command: ["bash", "-c", `test -f "${root.configPath}" && cat "${root.configPath}" || echo '{}'`]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text.trim() || "{}");
                    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
                        root.profiles = parsed;
                    }
                } catch (e) {
                    root.lastError = `Failed to parse displays.json: ${e}`;
                }
                root.loaded = true;
                if (root._applyAfterRead) {
                    root._applyAfterRead = false;
                    root.applySavedProfiles();
                }
            }
        }
    }

    Process {
        id: applyMonitorsQueryProc
        command: ["hyprctl", "-i", "0", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (Array.isArray(parsed)) {
                        root._applyMatchingProfiles(parsed);
                    }
                } catch (e) {
                    root.lastError = `Failed to query monitors: ${e}`;
                }
            }
        }
    }

    Process {
        id: applyProc
        stdout: StdioCollector {
            onStreamFinished: {
                const out = text.trim();
                if (out && out !== "ok") {
                    root.lastError = out;
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const err = text.trim();
                if (err) {
                    root.lastError = err;
                }
            }
        }
    }

    Process {
        id: writeProc
        stderr: StdioCollector {
            onStreamFinished: {
                const err = text.trim();
                if (err) {
                    root.lastError = err;
                }
            }
        }
    }
}
