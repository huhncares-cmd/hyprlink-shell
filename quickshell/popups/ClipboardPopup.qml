pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false
    property var history: []

    JsonCommand {
        id: cmd
        onResult: (data) => { const h = Theme.list(data.history); if (h) root.history = h; }
    }
    Component.onCompleted: cmd.exec(Theme.bridge(["--clipboard-list"]))

    SectionHeader {
        Layout.fillWidth: true
        title: "Clipboard"
        icon: "󰅍"
        IconButton { icon: "󰑐"; onClicked: cmd.exec(Theme.bridge(["--clipboard-list"])) }
        IconButton { icon: "󰃢"; onClicked: cmd.exec(Theme.bridge(["--clipboard-clear"])) }
    }

    UiText {
        visible: root.history.length === 0
        text: "No entries yet"
        muted: true
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 420

        Repeater {
            model: root.history
            delegate: ListItem {
                id: entry
                required property var modelData
                Layout.fillWidth: true
                title: (modelData.filename || modelData.text || "").replace(/\s+/g, " ")
                subtitle: (modelData.kind === "image" || modelData.kind === "file")
                    ? ((modelData.kind === "image" ? "Image" : "File") + (modelData.time ? " · " + modelData.time : ""))
                    : ""
                thumbnail: (modelData.kind === "image" && modelData.path) ? ("file://" + modelData.path) : ""
                icon: modelData.pinned ? "󰐃" : (modelData.kind === "image" ? "󰋩" : (modelData.kind === "file" ? "󰈔" : ""))
                iconColor: modelData.pinned ? Theme.accent : Theme.textSecondary
                onClicked: {
                    if (modelData.kind !== "image" && modelData.kind !== "file") {
                        Quickshell.clipboardText = modelData.text;
                    }
                    Quickshell.execDetached(Theme.bridge(["--clipboard-select", modelData.id]));
                    Theme.closePopup();
                }

                UiText { visible: !entry.hovered; text: entry.modelData.time || ""; muted: true; small: true; mono: true }
                IconButton {
                    visible: entry.hovered
                    size: 24
                    iconSize: 12
                    icon: entry.modelData.pinned ? "󰐃" : "󰐄"
                    onClicked: cmd.exec(Theme.bridge(["--clipboard-pin", entry.modelData.id]))
                }
                IconButton {
                    visible: entry.hovered
                    size: 24
                    iconSize: 12
                    icon: "󰆴"
                    danger: true
                    onClicked: cmd.exec(Theme.bridge(["--clipboard-delete", entry.modelData.id]))
                }
            }
        }
    }
}
