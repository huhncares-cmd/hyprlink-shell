pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "settings.js" as Parts

// What the user changed in the settings. Kept outside the shell's own folder, so an update never
// touches it. settings.js knows what there is and the defaults.
Singleton {
    id: root

    property var values: read(file.text())     // before anything is shown, so nothing jumps
    readonly property bool atBottom: values.position === "bottom"
    readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"

    function read(text: string): var {
        try {
            return Parts.normalised(text.trim() === "" ? null : JSON.parse(text));
        } catch (e) {
            console.warn("Settings: " + file.path + " is not valid JSON, keeping what is set");
            return root.values ?? Parts.normalised(null);
        }
    }

    // A value of undefined goes back to the default.
    function change(patch: var) {
        root.values = Parts.normalised(Object.assign({}, root.values, patch));
        if (["keys", "apps", "desktops", "lid"].some(name => name in patch)) root.deskChanged = true;
        file.setText(JSON.stringify(root.values, null, 2) + "\n");
    }

    // ---- parts of the bar and services that are off ----------------------------
    function on(part: string): bool {
        return !root.values.off.includes(part);
    }
    function setOn(part: string, value: bool) {
        change({ off: value ? root.values.off.filter(p => p !== part) : root.values.off.concat([part]) });
    }
    function mayOpen(popup: string): bool {
        if (!on(Parts.modules.find(m => m.popup === popup)?.id ?? popup)) return false;
        const menu = Parts.menus.find(m => m.id === popup);
        return !menu || menu.sections.some(s => root.shows(menu.id, s.id));
    }

    // ---- sections and buttons of the menus --------------------------------------
    function shows(menu: string, part: string): bool {
        return !root.values.hidden.includes(menu + "." + part);
    }
    function setShows(menu: string, part: string, value: bool) {
        const name = menu + "." + part;
        change({ hidden: value ? root.values.hidden.filter(p => p !== name) : root.values.hidden.concat([name]) });
    }
    function resetMenu(menu: string) {
        change({
            menus: Object.assign({}, root.values.menus, { [menu]: undefined }),
            hidden: root.values.hidden.filter(p => !p.startsWith(menu + ".")).concat(Parts.defaultHidden.filter(p => p.startsWith(menu + ".")))
        });
    }
    function moveSection(menu: string, section: string, step: int) {
        const list = root.values.menus[menu].slice();
        const at = list.indexOf(section), to = at + step;
        if (at < 0 || to < 0 || to >= list.length) return;
        list.splice(to, 0, list.splice(at, 1)[0]);
        change({ menus: Object.assign({}, root.values.menus, { [menu]: list }) });
    }

    // ---- words next to the icons in the bar -----------------------------------
    function showsText(part: string): bool {
        return !root.values.hideText.includes(part);
    }
    function setShowsText(part: string, value: bool) {
        change({ hideText: value ? root.values.hideText.filter(p => p !== part) : root.values.hideText.concat([part]) });
    }

    property bool deskChanged: false    // Hyprland has to read the file again

    FileView {
        id: file
        path: root.configDir + "/hyprlink-shell/settings.json"
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const next = root.read(text());
            if (JSON.stringify(next) !== JSON.stringify(root.values)) root.values = next;
        }
        onSaved: {
            if (root.deskChanged) Desk.run("hyprlink_shell.reload()");
            root.deskChanged = false;
        }
        onSaveFailed: console.warn("Settings: could not write " + path)
    }
}
