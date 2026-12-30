pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.ui
import "search.js" as Search
import "settings.js" as Parts

// Starts apps, finds files, calculates, searches the web and runs commands.
Overlay {
    id: win
    readonly property int rows: 8
    readonly property string typed: search.text.trim()
    readonly property string wanted: Search.fold(typed)
    // "f report" looks for files
    readonly property string fileName: /^f\s+\S/.test(typed) ? typed.replace(/^f\s+/, "") : ""
    property var files: []
    // { title, subtitle, icon, thumbnail, run(), other() }; other() is for Shift + Enter
    readonly property var results: find()
    property int at: 0
    onTypedChanged: at = 0
    onFileNameChanged: {
        files = [];
        fileDelay.restart();
    }

    implicitWidth: 620
    implicitHeight: card.height
    margins {
        left: Math.floor((screenWidth - implicitWidth) / 2)
        top: Math.floor(screenHeight * 0.2)
    }

    function find(): var {
        if (win.typed === "") return Habits.most("apps").map(id => DesktopEntries.byId(id)).filter(app => app && !app.noDisplay).slice(0, 5).map(app => asApp(app));
        if (win.typed.startsWith(">")) return [asCommand(win.typed.slice(1).trim())];
        if (win.fileName !== "") return win.files.map(path => asFile(path));
        const [, key, text] = win.typed.match(/^(\S+)\s+(\S.*)$/) ?? ["", "", ""];
        const site = Search.sites.find(s => s.key === key.toLowerCase());
        if (site) return [asSearch(site, text)];

        const out = [];
        const value = Search.calculate(win.typed);
        if (value !== null) out.push(asSum(Search.rounded(value)));
        const address = Search.address(win.typed);
        if (address !== "") out.push({ title: I18n.tr("Open {address}", { address: win.typed }), icon: "public", run: () => open(address) });

        const found = [];
        for (const app of DesktopEntries.applications.values) {
            if (app.noDisplay) continue;
            const fits = Search.best(win.wanted, [[Search.fold(app.name), 1], [Search.fold(app.genericName), 0.75], [Search.fold(app.keywords.join(" ")), 0.65], [Search.fold(app.id), 0.6]], true);
            if (fits > 0) found.push({ fits: fits + Math.min(15, 5 * Math.log2(1 + Habits.weight("apps", app.id))), item: () => asApp(app) });
        }
        for (const action of Session.actions) {
            const fits = Search.best(win.wanted, [[Search.fold(I18n.tr(action.name)), 0.9], [Search.fold(action.name), 0.8]], false);
            if (fits > 0) found.push({ fits: fits, item: () => ({ title: I18n.tr(action.name), icon: action.icon, run: () => Session.run(action.id) }) });
        }
        found.sort((a, b) => b.fits - a.fits);
        const ends = [asSearch(Search.sites[0], win.typed), asCommand(win.typed)];
        return out.concat(found.slice(0, win.rows - out.length - ends.length).map(f => f.item()), ends);
    }

    function asApp(app: var): var {
        return {
            title: app.name, subtitle: app.genericName || app.comment, icon: "web_asset", thumbnail: Quickshell.iconPath(app.icon, true),
            run: () => {
                Habits.use("apps", app.id);
                shell(Parts.appCommand(app.execString, app.runInTerminal), app.workingDirectory);
            }
        };
    }
    function asCommand(command: string): var {
        return {
            title: I18n.tr("Run “{command}”", { command: command }), subtitle: I18n.tr("In the terminal, without it with Shift"), icon: "terminal",
            run: () => { if (command !== "") Quickshell.execDetached(["sh", "-c", "exec ${TERMINAL:-xterm} -e \"${SHELL:-sh}\" -ic \"$1; exec ${SHELL:-sh}\"", "_", command]); },
            other: () => shell(command, "")
        };
    }
    function asSearch(site: var, text: string): var {
        return { title: I18n.tr("Search “{text}”", { text: text }), subtitle: site.name, icon: "search", run: () => open(Search.siteUrl(site, text, I18n.language)) };
    }
    function asSum(value: string): var {
        const shown = I18n.language === "de" ? value.replace(".", ",") : value;
        return { title: shown, subtitle: I18n.tr("Enter copies it"), icon: "content_copy", run: () => Quickshell.clipboardText = shown };
    }
    function asFile(path: string): var {
        const plain = path.replace(/\/$/, ""), folder = plain.slice(0, plain.lastIndexOf("/"));
        return {
            title: plain.slice(folder.length + 1), subtitle: folder.replace(Quickshell.env("HOME"), "~"), icon: path.endsWith("/") ? "folder" : "insert_drive_file",
            run: () => open(plain),
            other: () => open(folder)
        };
    }

    function shell(command: string, folder: string) {
        Quickshell.execDetached({ command: ["sh", "-c", command], workingDirectory: folder || Quickshell.env("HOME") });
    }
    function open(address: string) {
        Quickshell.execDetached(["xdg-open", address]);
    }
    function start(index: int, other: bool) {
        const result = win.results[index];
        if (!result) return;
        Theme.closePopup();
        if (other && result.other) result.other();
        else result.run();
    }

    // ---- files -------------------------------------------------------------------------------------
    Timer {
        id: fileDelay
        interval: 150
        onTriggered: {
            fileSearch.running = false;
            if (win.fileName === "") return;
            fileSearch.command = ["sh", "-c",
                "if command -v fd >/dev/null; then fd -iF --max-results 400 --exclude node_modules -- \"$1\" \"$HOME\"; " +
                "else find \"$HOME\" -name '.?*' -prune -o -name node_modules -prune -o -iname \"*$2*\" \\( -type d -printf '%p/\\n' -o -printf '%p\\n' \\) 2>/dev/null | head -n 400; fi",
                "_", win.fileName, win.fileName.replace(/[\\*?[\]]/g, "\\$&")];
            fileSearch.running = true;
        }
    }
    Process {
        id: fileSearch
        stdout: StdioCollector {
            onStreamFinished: {
                const wanted = Search.fold(win.fileName);
                const depth = path => path.split("/").length;
                win.files = text.split("\n").filter(p => p !== "")
                    .map(p => ({ path: p, fits: Search.best(wanted, [[Search.fold(p.replace(/\/$/, "").split("/").pop()), 1]], false) - depth(p) }))
                    .sort((a, b) => b.fits - a.fits).slice(0, win.rows).map(f => f.path);
            }
        }
    }

    Rectangle {
        id: card
        width: parent.width
        height: content.implicitHeight + 28
        radius: Theme.radiusOuter
        color: Theme.surface
        border.width: 1
        border.color: Theme.containerHigh

        ColumnLayout {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10

            TextField {
                id: search
                Layout.fillWidth: true
                implicitHeight: 50
                Component.onCompleted: focusInput()
                onAccepted: win.start(win.at, false)
                onCancelled: Theme.closePopup()
                onKeyPressed: (e) => {
                    const step = e.key === Qt.Key_Down || e.key === Qt.Key_Tab ? 1 : e.key === Qt.Key_Up || e.key === Qt.Key_Backtab ? -1 : 0;
                    if (step !== 0) win.at = (win.at + step + win.results.length) % Math.max(1, win.results.length);
                    else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) win.start(win.at, true);
                    else return;
                    e.accepted = true;
                }
            }
            Group {
                visible: win.results.length > 0
                Repeater {
                    model: win.results.length
                    delegate: ListItem {
                        id: row
                        required property int index
                        readonly property var result: win.results[index] ?? ({})
                        title: result.title ?? ""
                        subtitle: result.subtitle ?? ""
                        icon: result.icon ?? ""
                        thumbnail: result.thumbnail ?? ""
                        framed: false
                        selected: index === win.at
                        onHoveredChanged: if (hovered) win.at = index
                        onClicked: win.start(index, false)
                    }
                }
            }
            UiText {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.bottomMargin: 2
                visible: win.typed === ""
                text: I18n.tr("Also: 3 * 14,  f file,  g Google,  wiki Wikipedia,  > command")
                muted: true
                small: true
            }
        }
    }
}
