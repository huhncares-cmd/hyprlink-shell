pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Markdown notes the assistant keeps in ~/ai-memory.
ColumnLayout {
    id: panel
    required property var sidebar
    readonly property string folder: Quickshell.env("HOME") + "/ai-memory"
    spacing: 10

    Heading {
        title: panel.sidebar.memories.length === 0 ? "Nothing remembered yet"
            : panel.sidebar.memories.length + (panel.sidebar.memories.length === 1 ? " note" : " notes") + " in ~/ai-memory"
        IconButton { icon: "folder_open"; onClicked: Quickshell.execDetached(["xdg-open", panel.folder]) }
    }

    Group {
        Repeater {
            model: panel.sidebar.memories
            delegate: ListItem {
                id: note
                required property var modelData
                title: modelData.title || modelData.filename
                subtitle: modelData.filename + (modelData.updated_at ? ", " + modelData.updated_at : "")
                onClicked: Quickshell.execDetached(["xdg-open", panel.folder + "/" + modelData.filename])

                IconButton {
                    visible: note.hovered
                    size: 32
                    icon: "delete_outline"
                    danger: true
                    onClicked: panel.sidebar.sessionAction(["--delete-memory", note.modelData.filename], true)
                }
            }
        }
    }
}
