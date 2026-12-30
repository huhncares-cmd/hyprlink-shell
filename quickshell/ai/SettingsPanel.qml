pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Provider and credentials.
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

    Heading { title: I18n.tr("Provider") }

    Group {
        Repeater {
            model: ["openai_oauth", "openai_api", "gemini_api", "custom"]
            delegate: ListItem {
                required property string modelData
                title: panel.sidebar.providerLabel(modelData)
                subtitle: ({ openai_oauth: I18n.tr("With your ChatGPT account, like the Codex CLI. OpenAI may block it here."), openai_api: I18n.tr("API key"), gemini_api: I18n.tr("API key"), custom: I18n.tr("Any server that speaks the OpenAI API, also local ones") })[modelData]
                selected: panel.editProvider === modelData
                onClicked: panel.editProvider = modelData
            }
        }
    }

    Group {
        GroupBox {
            RowLayout {
                Layout.fillWidth: true
                visible: panel.editProvider === "openai_oauth"
                spacing: 8
                UiText {
                    Layout.fillWidth: true
                    text: panel.sidebar.oauth.connected ? panel.sidebar.oauth.email + (panel.sidebar.oauth.plan ? " (" + panel.sidebar.oauth.plan + ")" : "") : I18n.tr("Not signed in")
                    muted: !panel.sidebar.oauth.connected
                }
                Button {
                    text: panel.sidebar.oauthBusy ? I18n.tr("Waiting for the browser") : (panel.sidebar.oauth.connected ? I18n.tr("Switch account") : I18n.tr("Sign in"))
                    busy: panel.sidebar.oauthBusy
                    onClicked: panel.sidebar.oauthLogin()
                }
            }
            TextField {
                id: keyField
                Layout.fillWidth: true
                visible: panel.editProvider !== "openai_oauth"
                placeholder: "API key"
                password: true
                mono: true
            }
            TextField {
                id: urlField
                Layout.fillWidth: true
                visible: panel.editProvider === "custom"
                placeholder: I18n.tr("Address, e.g. http://127.0.0.1:11434/v1")
                mono: true
            }
            TextField {
                id: modelField
                Layout.fillWidth: true
                placeholder: I18n.tr("Model ID")
                mono: true
                onAccepted: panel.save()
            }
            Button { Layout.fillWidth: true; implicitHeight: 42; text: I18n.tr("Save"); primary: true; onClicked: panel.save() }
        }
    }

    Heading { title: I18n.tr("Voice input") }
    Group {
        ListItem {
            title: I18n.tr("Recognise speech online")
            subtitle: I18n.tr("Sends the recording to Google or OpenAI if whisper is not installed")
            onClicked: Settings.change({ voiceOnline: !Settings.values.voiceOnline })
            Toggle { checked: Settings.values.voiceOnline; onToggled: (v) => Settings.change({ voiceOnline: v }) }
        }
    }
}
