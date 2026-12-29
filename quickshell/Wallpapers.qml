pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The pictures in ~/.config/hypr/wallpapers and the one in use.
Singleton {
    id: root

    readonly property string dir: Quickshell.env("HOME") + "/.config/hypr/wallpapers"
    property var files: []
    property string current: ""
    property bool shuffling: false

    function refresh() {
        list.running = true;
    }

    function apply(name: string) {
        root.current = name;
        Quickshell.execDetached(["sh", "-c",
            "cp -f \"$1\" \"$HOME/.config/hypr/wallpaper\" && python3 \"$2\"; pkill -x swaybg; setsid -f swaybg -m fill -i \"$HOME/.config/hypr/wallpaper\" >/dev/null 2>&1",
            "sh", root.dir + "/" + name, Theme.script("theme-sync.py")]);
    }

    // Any other one than now; the folder is read first, there may be new pictures.
    function shuffle() {
        root.shuffling = true;
        refresh();
    }

    Process {
        id: list
        command: ["sh", "-c", "for f in \"$HOME\"/.config/hypr/wallpapers/*; do [ -f \"$f\" ] || continue; " +
                  "if cmp -s \"$f\" \"$HOME/.config/hypr/wallpaper\"; then echo \"*${f##*/}\"; else echo \"${f##*/}\"; fi; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const names = [];
                for (const line of text.split("\n")) {
                    const name = line.replace(/^\*/, "");
                    if (!/\.(png|jpe?g|webp)$/i.test(name)) continue;
                    if (line.startsWith("*")) root.current = name;
                    names.push(name);
                }
                root.files = names;
                const others = names.filter(n => n !== root.current);
                if (root.shuffling && others.length > 0) root.apply(others[Math.floor(Math.random() * others.length)]);
                root.shuffling = false;
            }
        }
    }
}
