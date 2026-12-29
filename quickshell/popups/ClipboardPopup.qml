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

    Title {
        title: I18n.tr("Clipboard")
        IconButton { icon: "refresh"; onClicked: cmd.exec(Theme.bridge(["--clipboard-list"])) }
        IconButton { icon: "delete_sweep"; danger: true; onClicked: cmd.exec(Theme.bridge(["--clipboard-clear"])) }
    }

    UiText {
        Layout.leftMargin: 8
        visible: root.history.length === 0
        text: I18n.tr("Nothing copied yet")
        muted: true
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 460

        Repeater {
            model: root.history
            delegate: ListItem {
                id: entry
                required property var modelData
                title: (modelData.filename || modelData.text || "").replace(/\s+/g, " ")
                subtitle: (modelData.kind === "image" || modelData.kind === "file")
                    ? ((modelData.kind === "image" ? I18n.tr("Image") : I18n.tr("File")) + (modelData.time ? ", " + modelData.time : ""))
                    : ""
                thumbnail: (modelData.kind === "image" && modelData.path) ? ("file://" + modelData.path) : ""
                icon: modelData.kind === "image" ? "image" : modelData.kind === "file" ? "insert_drive_file" : ""
                onClicked: {
                    if (modelData.kind !== "image" && modelData.kind !== "file") {
                        Quickshell.clipboardText = modelData.text;
                    }
                    Quickshell.execDetached(Theme.bridge(["--clipboard-select", modelData.id]));
                    Theme.closePopup();
                }

                UiText { visible: !entry.hovered && entry.subtitle === ""; text: entry.modelData.time || ""; muted: true; small: true }
                IconButton {
                    visible: entry.hovered || !!entry.modelData.pinned
                    size: 32
                    icon: "push_pin"
                    active: !!entry.modelData.pinned
                    onClicked: cmd.exec(Theme.bridge(["--clipboard-pin", entry.modelData.id]))
                }
                IconButton {
                    visible: entry.hovered
                    size: 32
                    icon: "delete_outline"
                    danger: true
                    onClicked: cmd.exec(Theme.bridge(["--clipboard-delete", entry.modelData.id]))
                }
            }
        }
    }
}
