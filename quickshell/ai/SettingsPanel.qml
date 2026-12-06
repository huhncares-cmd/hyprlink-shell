pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Provider, credentials and the assistant's Markdown memory.
ColumnLayout {
    id: panel
    required property var sidebar
    spacing: 10

    property string editProvider: sidebar.provider
    readonly property var keys: sidebar.config.api_keys || ({})

    function save() {
        const patch = { provider: editProvider, model: modelField.text.trim() };
        if (editProvider !== "openai_oauth") patch.api_keys = { [editProvider]: keyField.text.trim() };
        if (editProvider === "custom") patch.base_url = urlField.text.trim();
        sidebar.saveConfig(patch);
        sidebar.panel = "";
    }

    onEditProviderChanged: {
        keyField.text = keys[editProvider] || "";
        modelField.text = (sidebar.config.provider_models || {})[editProvider] || "";
        urlField.text = sidebar.config.base_url || "";
    }
    Component.onCompleted: editProviderChanged()

    SectionHeader { Layout.fillWidth: true; title: "Provider"; icon: "󰒋" }

    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: ["openai_oauth", "openai_api", "gemini_api", "custom"]
            delegate: Rectangle {
                id: tab
                required property string modelData
                readonly property bool current: panel.editProvider === modelData
                Layout.fillWidth: true
                implicitHeight: 30
                radius: Theme.radiusSmall
                color: current ? Theme.bgElevated : (tabMa.containsMouse ? Theme.bgSurface : "transparent")
                UiText {
                    anchors.centerIn: parent
                    text: panel.sidebar.providerLabel(tab.modelData)
                    strong: tab.current
                    color: tab.current ? Theme.textPrimary : Theme.textSecondary
                }
                MouseArea {
                    id: tabMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: panel.editProvider = tab.modelData
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.editProvider === "openai_oauth"
        spacing: 6
        UiText {
            Layout.fillWidth: true
            text: panel.sidebar.oauth.connected ? "Signed in as " + panel.sidebar.oauth.email + (panel.sidebar.oauth.plan ? " (" + panel.sidebar.oauth.plan + ")" : "") : "Not signed in"
            muted: !panel.sidebar.oauth.connected
        }
        Button {
            text: panel.sidebar.oauthBusy ? "Waiting for browser…" : (panel.sidebar.oauth.connected ? "Switch account" : "Sign in with OpenAI")
            busy: panel.sidebar.oauthBusy
            onClicked: panel.sidebar.oauthLogin()
        }
    }

    TextField {
        id: keyField
        Layout.fillWidth: true
        visible: panel.editProvider !== "openai_oauth"
        placeholder: "API Key"
        password: true
        mono: true
    }

    TextField {
        id: urlField
        Layout.fillWidth: true
        visible: panel.editProvider === "custom"
        placeholder: "Base URL, e.g. https://api.moonshot.ai/v1"
        mono: true
    }

    TextField {
        id: modelField
        Layout.fillWidth: true
        placeholder: "Model ID"
        mono: true
        onAccepted: panel.save()
    }

    RowLayout {
        Layout.fillWidth: true
        Item { Layout.fillWidth: true }
        Button { text: "Save"; primary: true; onClicked: panel.save() }
    }

    Divider {}

    SectionHeader {
        Layout.fillWidth: true
        title: "Memory"
        icon: "󰠮"
        UiText { text: panel.sidebar.memories.length + " files in ~/ai-memory"; muted: true; small: true }
        IconButton { icon: "󰉋"; onClicked: Quickshell.execDetached(["xdg-open", Quickshell.env("HOME") + "/ai-memory"]) }
    }

    Repeater {
        model: panel.sidebar.memories
        delegate: ListItem {
            id: memRow
            required property var modelData
            Layout.fillWidth: true
            title: modelData.title || modelData.filename
            subtitle: modelData.filename + " · " + (modelData.updated_at || "")
            onClicked: Quickshell.execDetached(["xdg-open", Quickshell.env("HOME") + "/ai-memory/" + modelData.filename])

            IconButton {
                visible: memRow.hovered
                size: 24
                iconSize: 12
                icon: "󰆴"
                danger: true
                onClicked: panel.sidebar.sessionAction(["--delete-memory", memRow.modelData.filename], true)
            }
        }
    }
}
