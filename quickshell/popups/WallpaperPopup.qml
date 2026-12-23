pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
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

    Title {
        title: "Wallpaper"
        IconButton {
            icon: "shuffle"
            onClicked: if (root.files.length) root.apply(root.files[Math.floor(Math.random() * root.files.length)])
        }
        IconButton {
            icon: "folder_open"
            onClicked: {
                Theme.closePopup();
                Quickshell.execDetached(["nautilus", root.dir]);
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 6
        rowSpacing: 6

        Repeater {
            model: root.files
            delegate: Rectangle {
                id: tile
                required property string modelData
                readonly property bool chosen: root.current === modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 94
                radius: 22
                color: chosen ? Theme.primary : "transparent"

                ClippingRectangle {
                    anchors { fill: parent; margins: tile.chosen ? 4 : 0 }
                    radius: tile.chosen ? 18 : tileMa.containsMouse ? 28 : 22
                    color: Theme.containerHigh
                    Behavior on radius { NumberAnimation { duration: 140 } }
                    Image {
                        anchors.fill: parent
                        source: "file://" + root.dir + "/" + tile.modelData
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize { width: 320; height: 190 }
                    }
                }
                Rectangle {
                    visible: tile.chosen
                    anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
                    width: 28
                    height: 28
                    radius: 14
                    color: Theme.primary
                    Icon { anchors.centerIn: parent; icon: "check"; size: 18; color: Theme.textOnPrimary }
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

    Group {
        ListItem {
            title: "Colours from the wallpaper"
            subtitle: "For the bar, windows, lock screen and phone"
            icon: "palette"
            interactive: false
            Toggle {
                checked: Theme.colorMode === "dynamic"
                onToggled: (v) => Theme.setColorMode(v ? "dynamic" : "default")
            }
        }
    }
}
