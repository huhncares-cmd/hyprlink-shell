pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.ui
import "settings.js" as Parts

// What the Hyprland side of the shell (hyprland/init.lua) says about screens, desktops and shortcuts.
// Without the line in hyprland.lua that loads it there is nothing to read and `ready` stays false.
Singleton {
    id: root

    property bool ready: false
    property var info: ({})
    property var screens: []            // all in use, mirrors included, as hyprctl lists them
    property string problem: ""
    readonly property string primary: info.primary ?? ""
    readonly property bool shared: info.shared !== false
    readonly property int count: info.count ?? 5
    readonly property var keys: info.keys ?? ({})
    readonly property var apps: info.apps ?? []
    readonly property var lid: info.lid ?? ({})

    // Numbers of the desktops that belong to a screen
    function desktopsOf(name: string): var {
        if (root.shared) return Array.from({ length: root.count }, (_, i) => i + 1);
        return root.info.desktops?.[name] ?? [];
    }

    // First shortcut of an action as people say it, "" when it has none
    function keyText(action: string): string {
        const first = (root.keys[action] ?? [])[0];
        return first ? Parts.keyLabel(first, false, I18n.tr) : "";
    }

    // Lua for the module; only the module's own names and JSON strings belong in here.
    function run(lua: string) {
        if (!root.ready) return;
        root.queue = root.queue.concat([lua]);
        next();
    }
    property var queue: []
    function next() {
        if (evaluate.running || root.queue.length === 0) return;
        evaluate.command = ["hyprctl", "eval", root.queue[0]];
        root.queue = root.queue.slice(1);
        evaluate.running = true;
    }

    Process {
        id: evaluate
        stdout: StdioCollector {
            onStreamFinished: {
                const reply = text.trim();
                root.problem = reply === "ok" ? "" : I18n.tr("Hyprland could not change this: {reason}", { reason: reply.replace(/^error: /, "") });
                look.restart();
            }
        }
        onExited: Qt.callLater(root.next)
    }

    FileView {
        id: file
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "/hyprlink-shell.json"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: gone.restart()
        onLoaded: {
            gone.stop();
            try {
                root.info = JSON.parse(text());
                root.ready = true;
            } catch (e) {
                look.restart(); // half-written
            }
        }
    }

    JsonCommand {
        id: query
        onResult: (data) => root.screens = Theme.list(data).filter(m => !m.disabled && m.name !== "FALLBACK")
    }
    Timer {
        id: look
        interval: 400
        running: true
        onTriggered: {
            file.reload();
            query.exec(["hyprctl", "monitors", "all", "-j"]);
        }
    }
    Timer { id: gone; interval: 1000; onTriggered: root.ready = false } // it is away for a moment at every reload
    Timer { id: again; interval: 1600; onTriggered: look.restart() } // a dock takes a moment
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name.startsWith("monitor") || event.name === "configreloaded") {
                look.restart();
                again.restart();
            }
        }
    }
}
