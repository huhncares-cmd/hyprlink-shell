pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Saved chats with full-text search.
ColumnLayout {
    id: panel
    required property var sidebar
    spacing: 8

    property var results: []
    property string query: ""
    property string editingId: ""

    function rename(id: string, title: string) {
        editingId = "";
        const t = title.trim();
        if (!t) return;
        sidebar.sessionAction(["--session-rename-json=" + JSON.stringify({ id: id, title: t })], true);
        results = results.map(s => s.id === id ? Object.assign({}, s, { title: t }) : s);
    }

    function ago(ts: real): string {
        const diff = Date.now() / 1000 - ts;
        if (diff < 60) return "now";
        if (diff < 3600) return Math.floor(diff / 60) + " min";
        if (diff < 86400) return Math.floor(diff / 3600) + " h";
        if (diff < 7 * 86400) return Math.floor(diff / 86400) + " d";
        return Qt.formatDate(new Date(ts * 1000), "yyyy-MM-dd");
    }

    JsonCommand {
        id: search
        onResult: (d) => panel.results = Theme.list(d.sessions) || []
    }
    Timer {
        id: debounce
        interval: 250
        onTriggered: if (panel.query) search.exec(Theme.agent(["--sessions", "--query=" + panel.query]))
    }

    RowLayout {
        Layout.fillWidth: true
        TextField {
            id: searchField
            Layout.fillWidth: true
            placeholder: "Search chats"
            onEdited: (t) => { panel.query = t.trim(); debounce.restart(); }
        }
        Button {
            text: "New Chat"
            primary: true
            onClicked: panel.sidebar.sessionAction(["--session-new"])
        }
    }

    UiText {
        visible: list.count === 0
        text: panel.query ? "No matches" : "No chats yet"
        muted: true
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 2
        model: panel.query ? panel.results : panel.sidebar.sessions
        delegate: ListItem {
            id: row
            required property var modelData
            width: list.width
            title: modelData.title || "New Chat"
            subtitle: modelData.match || modelData.preview || ""
            selected: modelData.id === panel.sidebar.sessionId
            onClicked: panel.sidebar.sessionAction(["--session-switch", modelData.id])
            onRightClicked: panel.editingId = modelData.id

            // Inline rename (pencil or right click): Enter saves, Esc / focus loss cancels.
            TextField {
                parent: row
                anchors { fill: parent; margins: 3 }
                visible: panel.editingId === row.modelData.id
                text: row.modelData.title || ""
                onVisibleChanged: if (visible) { text = row.modelData.title || ""; input.selectAll(); focusInput(); }
                onAccepted: panel.rename(row.modelData.id, text)
                onCancelled: panel.editingId = ""
                onFocusLost: if (panel.editingId === row.modelData.id) panel.editingId = ""
            }

            UiText { visible: !row.hovered; text: panel.ago(row.modelData.updated || 0); muted: true; small: true }
            IconButton {
                visible: row.hovered
                size: 24
                iconSize: 12
                icon: "󰏫"
                onClicked: panel.editingId = row.modelData.id
            }
            IconButton {
                visible: row.hovered
                size: 24
                iconSize: 12
                icon: "󰆴"
                danger: true
                onClicked: {
                    panel.sidebar.sessionAction(["--session-delete", row.modelData.id], true);
                    panel.results = panel.results.filter(s => s.id !== row.modelData.id);
                }
            }
        }
    }
}
