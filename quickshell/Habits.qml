pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "search.js" as Search

// Which apps and emoji are used often, so that they come first. Only names and counts, only on this
// computer: ~/.local/state/hyprlink-shell/habits.json.
Singleton {
    id: root

    property var values: read(file.text())
    readonly property int tone: Math.max(0, Math.min(5, Number(values.tone) || 0))    // skin tone of emoji, 0 = yellow

    function read(text: string): var {
        try {
            const given = text.trim() === "" ? {} : JSON.parse(text);
            const map = v => v !== null && typeof v === "object" && !Array.isArray(v) ? v : {};
            return { apps: map(given.apps), emoji: map(given.emoji), tone: given.tone };
        } catch (e) {
            return { apps: {}, emoji: {}, tone: 0 };
        }
    }

    function today(): int {
        return Math.floor(Date.now() / 86400000);
    }
    function change(patch: var) {
        root.values = Object.assign({}, root.values, patch);
        file.setText(JSON.stringify(root.values) + "\n");
    }
    function use(kind: string, name: string) {
        change({ [kind]: Search.used(root.values[kind], name, today()) });
    }
    function weight(kind: string, name: string): real {
        return Search.weight(root.values[kind][name], today());
    }
    function most(kind: string): var {
        return Search.mostUsed(root.values[kind], today());
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/hyprlink-shell/habits.json"
        blockLoading: true
        printErrors: false
        onSaveFailed: console.warn("Habits: could not write " + path)
    }
}
