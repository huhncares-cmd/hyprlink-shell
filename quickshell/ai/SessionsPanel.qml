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
        if (diff < 60) return I18n.tr("now");
        if (diff < 3600) return I18n.tr("{n} min", { n: Math.floor(diff / 60) });
        if (diff < 86400) return I18n.tr("{n} h", { n: Math.floor(diff / 3600) });
        if (diff < 7 * 86400) return I18n.tr("{n} d", { n: Math.floor(diff / 86400) });
        return I18n.date(new Date(ts * 1000), "yyyy-MM-dd");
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

    TextField {
        Layout.fillWidth: true
        placeholder: I18n.tr("Search chats")
        onEdited: (t) => { panel.query = t.trim(); debounce.restart(); }
    }

    UiText {
        Layout.leftMargin: 8
        visible: list.count === 0
        text: panel.query ? I18n.tr("No matches") : I18n.tr("No chats yet")
        muted: true
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 3
        model: panel.query ? panel.results : panel.sidebar.sessions
        delegate: ListItem {
            id: row
            required property var modelData
            required property int index
            first: index === 0
            last: index === list.count - 1
            width: list.width
            title: modelData.title || I18n.tr("New Chat")
            subtitle: modelData.match || modelData.preview || ""
            selected: modelData.id === panel.sidebar.sessionId
            onClicked: panel.sidebar.sessionAction(["--session-switch", modelData.id])
            onRightClicked: panel.editingId = modelData.id

            // Inline rename (pencil or right click): Enter saves, Esc / focus loss cancels.
            TextField {
                parent: row
                anchors { fill: parent; margins: 5 }
                visible: panel.editingId === row.modelData.id
                text: row.modelData.title || ""
                onVisibleChanged: if (visible) { text = row.modelData.title || ""; input.selectAll(); focusInput(); }
                onAccepted: panel.rename(row.modelData.id, text)
                onCancelled: panel.editingId = ""
                onFocusLost: if (panel.editingId === row.modelData.id) panel.editingId = ""
            }

            UiText { visible: !row.hovered; text: panel.ago(row.modelData.updated || 0); size: 13; color: row.selected ? Theme.textOnPrimary : Theme.textDim }
            IconButton {
                visible: row.hovered
                size: 32
                icon: "edit"
                ink: row.selected ? Theme.textOnPrimary : Theme.textDim
                onClicked: panel.editingId = row.modelData.id
            }
            IconButton {
                visible: row.hovered
                size: 32
                icon: "delete_outline"
                ink: row.selected ? Theme.textOnPrimary : Theme.textDim
                danger: true
                onClicked: {
                    panel.sidebar.sessionAction(["--session-delete", row.modelData.id], true);
                    panel.results = panel.results.filter(s => s.id !== row.modelData.id);
                }
            }
        }
    }
}
