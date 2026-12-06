pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false
    readonly property string dir: Quickshell.env("HOME") + "/.config/hypr/wallpapers"
    property var files: []
    property string current: ""

    function apply(name: string) {
        root.current = name;
        const src = root.dir + "/" + name;
        Quickshell.execDetached(["sh", "-c",
            "cp -f \"$1\" \"$HOME/.config/hypr/wallpaper\" && python3 \"$2\"; pkill -x swaybg; setsid -f swaybg -m fill -i \"$HOME/.config/hypr/wallpaper\" >/dev/null 2>&1",
            "sh", src, Theme.script("theme-sync.py")]);
    }

    Process {
        running: true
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
            }
        }
    }

    SectionHeader {
        Layout.fillWidth: true
        title: "Wallpaper"
        icon: "󰸉"
        UiText { text: "Dynamic palette"; muted: true; small: true }
        Toggle {
            checked: Theme.colorMode === "dynamic"
            onToggled: (v) => Theme.setColorMode(v ? "dynamic" : "default")
        }
        IconButton {
            icon: "󰒝"
            onClicked: if (root.files.length) root.apply(root.files[Math.floor(Math.random() * root.files.length)])
        }
        IconButton {
            icon: "󰉋"
            onClicked: {
                Theme.closePopup();
                Quickshell.execDetached(["nautilus", root.dir]);
            }
        }
    }

    GridLayout {
        id: grid
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: root.files
            delegate: Rectangle {
                id: tile
                required property string modelData
                readonly property bool chosen: root.current === modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 86
                radius: Theme.radiusSmall
                color: Theme.bgSurface
                border.width: chosen ? 2 : 0
                border.color: Theme.accent
                clip: true

                Image {
                    anchors { fill: parent; margins: tile.chosen ? 2 : 0 }
                    source: "file://" + root.dir + "/" + tile.modelData
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize { width: 240; height: 140 }
                    opacity: tileMa.containsMouse || tile.chosen ? 1 : 0.85
                }
                MouseArea {
                    id: tileMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.apply(tile.modelData)
                }
            }
        }
    }
}
