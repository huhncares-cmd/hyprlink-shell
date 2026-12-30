pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui
import "../settings.js" as Parts

// Shortcuts of the shell, of windows and desktops, and for programs. hyprland/keys.lua sets them.
FocusScope {
    id: root
    implicitHeight: page.implicitHeight
    focus: true

    property string target: ""      // what is recorded: "key:settings" or "app:3"
    property int at: -1
    property string note: ""
    property bool adding: false
    readonly property var apps: Settings.values.apps ?? Desk.apps

    Component.onDestruction: if (target !== "") Desk.run("hyprlink_shell.keys.record(false)")

    // ---- lists ------------------------------------------------------------------
    function keysOf(target: string): var {
        const id = target.slice(4);
        return Array.from(target.startsWith("app:") ? root.apps[Number(id)]?.keys ?? [] : Settings.values.keys?.[id] ?? Desk.keys[id] ?? []);
    }
    function nameOf(target: string): string {
        const id = target.slice(4);
        if (target.startsWith("app:")) return root.apps[Number(id)]?.name ?? "";
        return I18n.tr(Parts.actions().find(i => i.id === id)?.name ?? "");
    }
    // Several at once: { "key:lock": [ … ], "app:0": [ … ] }
    function setKeys(changes: var) {
        const patch = {};
        for (const target in changes) {
            const id = target.slice(4);
            if (target.startsWith("app:")) {
                patch.apps = (patch.apps ?? root.apps).map((app, i) => i === Number(id) ? Object.assign({}, app, { keys: changes[target] }) : app);
            } else {
                patch.keys = Object.assign({}, patch.keys ?? Settings.values.keys, { [id]: changes[target] });
            }
        }
        Settings.change(patch);
    }
    function addApp(name: string, command: string) {
        root.adding = false;
        Settings.change({ apps: [{ name: name, command: command, keys: [] }].concat(root.apps) });
        record("app:0", 0);
    }

    // ---- recording ----------------------------------------------------------------
    function record(target: string, index: int) {
        root.note = "";
        const start = index >= 0 && !(target === root.target && index === root.at);
        root.target = start ? target : "";
        root.at = start ? index : -1;
        Desk.run("hyprlink_shell.keys.record(" + start + ")");
        if (start) {
            catcher.forceActiveFocus();
            giveUp.restart();
        }
    }
    function pressed(event: var) {
        const digits = root.target.startsWith("key:") && Parts.actions().find(i => i.id === root.target.slice(4))?.digits === true;
        const held = [[Qt.MetaModifier, "SUPER"], [Qt.ControlModifier, "CTRL"], [Qt.AltModifier, "ALT"], [Qt.ShiftModifier, "SHIFT"]]
            .filter(m => event.modifiers & m[0]).map(m => m[1]);
        const key = Parts.pressedKey(event.key, event.nativeScanCode);
        if (key === "") return;
        if (key === "ESCAPE" && held.length === 0) {
            record("", -1);
            return;
        }
        if (digits && !/^\d$/.test(key)) {
            root.note = I18n.tr("Hold the keys and press a number.");
            return;
        }
        if (Parts.needsModifier(key) && !held.some(m => m !== "SHIFT")) {
            root.note = I18n.tr("Hold Super, Ctrl or Alt as well, otherwise you could not type this key any more.");
            return;
        }
        const target = root.target, index = root.at;
        const keys = (digits ? held : held.concat([key])).join(" + ");
        const changes = {};
        const taken = [];
        // Whatever used these keys until now gives them up.
        const others = Parts.actions().filter(i => (i.digits === true) === digits).map(i => "key:" + i.id)
            .concat(digits ? [] : root.apps.map((_, i) => "app:" + i));
        for (const other of others) {
            const list = root.keysOf(other), rest = list.filter(k => !Parts.sameKeys(k, keys));
            if (rest.length === list.length || other === target) continue;
            changes[other] = rest;
            taken.push(root.nameOf(other));
        }
        const own = root.keysOf(target);
        own[index] = keys;
        changes[target] = own.filter((k, i) => own.findIndex(o => Parts.sameKeys(o, k)) === i);
        record("", -1);
        setKeys(changes);
        if (taken.length > 0) root.note = I18n.tr("{keys} no longer belongs to: {names}.", { keys: Parts.keyLabel(keys, digits, I18n.tr), names: taken.join(", ") });
        else if (!digits) used.look(keys);
    }

    Timer { id: giveUp; interval: 14000; onTriggered: if (root.target !== "") root.record("", -1) }

    Item {
        id: catcher
        focus: true
        Keys.onPressed: (event) => {
            if (root.target === "") return;
            event.accepted = true;
            root.pressed(event);
        }
        Keys.onShortcutOverride: (event) => event.accepted = root.target !== ""
        onActiveFocusChanged: if (!activeFocus && root.target !== "") root.record("", -1)
    }

    // Shortcuts written in hyprland.lua itself are not in the lists above. Looked up once the new one is set.
    Timer { id: wait; interval: 700; onTriggered: used.exec(["hyprctl", "binds", "-j"]) }
    JsonCommand {
        id: used
        property string keys: ""
        function look(keys: string) {
            used.keys = keys;
            wait.restart();
        }
        onResult: (data) => {
            const count = Theme.list(data).filter(b => b.submap === "" && Parts.sameKeys(Parts.bindKeys(b), used.keys)).length;
            if (count > 1) root.note = I18n.tr("{keys} is also set in your hyprland.lua. Both will happen.", { keys: Parts.keyLabel(used.keys, false, I18n.tr) });
        }
    }

    // ---- page ---------------------------------------------------------------------
    ColumnLayout {
        id: page
        width: root.width
        spacing: 10

        SetupHint { visible: !Desk.ready }
        Hint {
            visible: Desk.ready
            problem: Desk.problem !== ""
            text: problem ? Desk.problem : root.note !== "" ? root.note : I18n.tr("Click a shortcut to change it, or + to add one.")
        }

        Heading {
            visible: Desk.ready
            title: I18n.tr("Apps")
            Button {
                text: root.adding ? I18n.tr("Cancel") : I18n.tr("Add app")
                icon: root.adding ? "" : "add"
                implicitHeight: 34
                onClicked: {
                    root.adding = !root.adding;
                    if (root.adding) search.focusInput();
                    search.text = "";
                }
            }
        }
        ColumnLayout {
            id: picker
            readonly property string wanted: search.text.trim().toLowerCase()
            visible: Desk.ready && root.adding
            Layout.fillWidth: true
            spacing: 8
            TextField {
                id: search
                Layout.fillWidth: true
                placeholder: I18n.tr("Search an app or type a command")
                onCancelled: root.adding = false
            }
            Group {
                Repeater {
                    model: !root.adding ? [] : DesktopEntries.applications.values
                        .filter(app => !app.noDisplay && app.name.toLowerCase().includes(picker.wanted))
                        .sort((a, b) => a.name.localeCompare(b.name)).slice(0, 6)
                    delegate: ListItem {
                        required property var modelData
                        thumbnail: Quickshell.iconPath(modelData.icon, true)
                        framed: false
                        icon: "web_asset"
                        title: modelData.name
                        onClicked: root.addApp(modelData.name, Parts.appCommand(modelData.execString, modelData.runInTerminal))
                    }
                }
                ListItem {
                    visible: picker.wanted !== ""
                    icon: "terminal"
                    title: I18n.tr("Run “{command}”", { command: search.text.trim() })
                    subtitle: I18n.tr("As a command")
                    onClicked: root.addApp(search.text.trim(), search.text.trim())
                }
            }
        }
        Group {
            visible: Desk.ready && root.apps.length > 0
            Repeater {
                model: root.apps
                delegate: KeyRow {
                    id: app
                    required property var modelData
                    required property int index
                    title: modelData.name
                    subtitle: modelData.command !== modelData.name ? modelData.command : ""
                    keys: modelData.keys
                    recording: root.target === "app:" + index ? root.at : -1
                    onRecord: (i) => root.record("app:" + index, i)
                    onRemove: (i) => root.setKeys({ ["app:" + index]: modelData.keys.filter((_, k) => k !== i) })
                    IconButton {
                        icon: "delete_outline"
                        size: 32
                        danger: true
                        onClicked: Settings.change({ apps: root.apps.filter((_, i) => i !== app.index) })
                    }
                }
            }
        }

        Repeater {
            model: Desk.ready ? Parts.shortcuts : []
            delegate: ColumnLayout {
                id: group
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                Heading { title: I18n.tr(group.modelData.group) }
                Group {
                    Repeater {
                        model: group.modelData.items
                        delegate: KeyRow {
                            required property var modelData
                            readonly property string target: "key:" + modelData.id
                            title: I18n.tr(modelData.name)
                            digits: modelData.digits === true
                            keys: root.keysOf(target)
                            recording: root.target === target ? root.at : -1
                            onRecord: (i) => root.record(target, i)
                            onRemove: (i) => root.setKeys({ [target]: keys.filter((_, k) => k !== i) })
                        }
                    }
                }
            }
        }

        Button {
            Layout.topMargin: 8
            visible: Desk.ready
            text: I18n.tr("Reset all shortcuts")
            icon: "restart_alt"
            onClicked: Settings.change({ keys: undefined, apps: undefined })
        }
    }
}
