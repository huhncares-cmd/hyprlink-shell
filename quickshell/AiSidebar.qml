pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.ui
import qs.ai

// Docked assistant sidebar (backend: ai-agent.py).
PanelWindow {
    id: sidebar
    required property var targetScreen
    screen: targetScreen

    readonly property bool isShowing: Theme.aiSidebarOpen && (Theme.aiSidebarScreen === targetScreen
        || (Theme.aiSidebarScreen === null && Quickshell.screens[0] === targetScreen))

    visible: isShowing
    anchors { top: true; bottom: true; left: true }
    margins { top: 4; bottom: 10; left: 12 }
    implicitWidth: 440
    exclusiveZone: isShowing ? implicitWidth + 6 : 0
    color: "transparent"
    focusable: true
    WlrLayershell.namespace: "quickshell-sidebar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: isShowing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // ---- state from ai-agent.py ---------------------------------------------
    property var config: ({})
    property var models: ({})
    property var oauth: ({})
    property var sessions: []
    property var memories: []
    property string sessionId: ""
    property string sessionTitle: "New Chat"
    property string liveStatus: ""
    property var pendingConfirm: null
    property string panel: ""            // "", "sessions", "settings", "models"
    property bool renaming: false
    readonly property string provider: config.provider || "openai_oauth"
    readonly property string model: config.model || ""
    readonly property bool sending: sendProc.running
    readonly property bool modelsBusy: modelsCmd.running
    readonly property bool oauthBusy: oauthCmd.running
    readonly property string liveFile: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-ai/ai-live.json"

    function providerLabel(p: string): string {
        return ({ openai_oauth: "ChatGPT", openai_api: "OpenAI", gemini_api: "Gemini", custom: "Custom API" })[p] || p;
    }

    function applyState(d: var) {
        if (!d) return;
        if (d.config) config = d.config;
        if (d.models) models = d.models;
        if (d.oauth) oauth = d.oauth;
        const sessionList = Theme.list(d.sessions);
        if (sessionList) sessions = sessionList;
        const memoryList = Theme.list(d.memories);
        if (memoryList) memories = memoryList;
        if (d.session && d.session.id) {
            sessionId = d.session.id;
            sessionTitle = d.session.title || "New Chat";
        }
        if (d.live_status !== undefined) liveStatus = d.live_status || "";
        if (d.pending_confirmation !== undefined) pendingConfirm = d.pending_confirmation || null;
        const foreign = !!d.session_id && d.session_id !== sessionId;
        const history = Theme.list(d.history);
        if (history && !foreign) syncHistory(history);
    }

    // Updates only changed rows so streaming does not re-render the whole chat.
    function syncHistory(history: var) {
        const atEnd = chat.atYEnd || chat.contentHeight <= chat.height;
        for (let i = 0; i < history.length; i++) {
            const json = JSON.stringify(history[i]);
            if (i < messages.count) {
                if (messages.get(i).json !== json) messages.set(i, { json: json });
            } else {
                messages.append({ json: json });
            }
        }
        if (messages.count > history.length) messages.remove(history.length, messages.count - history.length);
        if (atEnd) Qt.callLater(() => chat.positionViewAtEnd());
    }

    function sessionAction(args: var, keepPanel: bool) {
        if (!keepPanel) panel = "";
        actionCmd.exec(Theme.agent(args));
    }
    function saveConfig(patch: var) {
        actionCmd.exec(Theme.agent(["--save-config", "-"]), { HYPRLINK_PAYLOAD: JSON.stringify(patch) });
    }
    function selectModel(id: string) {
        panel = "";
        saveConfig({ model: id });
    }
    function toggleOption(key: string) {
        const patch = {};
        patch[key] = !config[key];
        if (key === "attach_screenshot" && patch[key]) patch.screen_context = true;
        config = Object.assign({}, config, patch);
        saveConfig(patch);
    }
    function confirmCommand(approved: bool) {
        if (!pendingConfirm) return;
        const p = pendingConfirm;
        pendingConfirm = null;
        confirmCmd.exec(Theme.agent(["--confirm", p.id, p.sha256, approved ? "approve" : "reject"]));
    }
    function refreshModels() {
        modelsCmd.exec(Theme.agent(["--fetch-models"]));
    }
    function oauthLogin() {
        oauthCmd.exec(Theme.agent(["--oauth-login"]));
    }
    function submit() {
        const text = input.text.trim();
        if (!text || sending) return;
        input.text = "";
        panel = "";
        messages.append({ json: JSON.stringify({ role: "user", text: text, timestamp: Qt.formatTime(new Date(), "hh:mm") }) });
        liveStatus = config.screen_context ? "Capturing screen…" : "Sending…";
        Qt.callLater(() => chat.positionViewAtEnd());
        sendProc.environment = { "HYPRLINK_PAYLOAD": text };
        sendProc.command = Theme.agent(["--send-stdin", "--session=" + sessionId]);
        sendProc.running = true;
    }

    onIsShowingChanged: {
        if (!isShowing) {
            if (voiceRecording) {
                voiceRecording = false;
                voiceTranscribing = false;
                voiceCmd.exec(["python3", Theme.script("voice-input.py"), "--stop"]);
            }
            return;
        }
        statusCmd.exec(Theme.agent(["--status"]));
        focusTimer.restart();
    }

    JsonCommand { id: statusCmd; onResult: (d) => sidebar.applyState(d) }
    JsonCommand { id: actionCmd; onResult: (d) => sidebar.applyState(d) }
    JsonCommand { id: modelsCmd; onResult: (d) => sidebar.applyState(d) }
    JsonCommand { id: oauthCmd; onResult: (d) => sidebar.applyState(d) }
    JsonCommand { id: confirmCmd }
    property bool voiceRecording: false
    property bool voiceTranscribing: false
    JsonCommand {
        id: voiceCmd
        onResult: (d) => {
            if (d.recording) {
                sidebar.voiceRecording = true;
                sidebar.liveStatus = "Listening… (click again to stop)";
            } else {
                sidebar.voiceRecording = false;
                sidebar.voiceTranscribing = false;
                if (d.ok && d.text) {
                    sidebar.liveStatus = "";
                    input.text = input.text.trim() ? (input.text.trim() + " " + d.text) : d.text;
                    input.forceActiveFocus();
                } else {
                    sidebar.liveStatus = d.error || "No speech detected";
                }
            }
        }
    }
    function toggleVoice() {
        if (sidebar.sending || sidebar.voiceTranscribing) return;
        if (!sidebar.voiceRecording) {
            voiceCmd.exec(["python3", Theme.script("voice-input.py"), "--start"]);
        } else {
            sidebar.voiceRecording = false;
            sidebar.voiceTranscribing = true;
            sidebar.liveStatus = "Transcribing speech…";
            voiceCmd.exec(["python3", Theme.script("voice-input.py"), "--stop"]);
        }
    }
    Process {
        id: sendProc
        stdout: StdioCollector {
            onStreamFinished: {
                sidebar.liveStatus = "";
                sidebar.pendingConfirm = null;
                try { sidebar.applyState(JSON.parse(text)); } catch (e) {}
            }
        }
    }
    // Turns started elsewhere (HyprLink phone app, desktop GUI) also write ai-live.json, including
    // pending command confirmations, so watch it whenever the sidebar is open, not only while this
    // sidebar is sending. The file is removed when a turn ends; then the final history is fetched once.
    property bool remoteTurnActive: false
    FileView {
        id: liveView
        path: sidebar.liveFile
        printErrors: false
        watchChanges: sidebar.isShowing
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                if (!sidebar.sending) sidebar.remoteTurnActive = true;
                sidebar.applyState(d);
            } catch (e) {}
        }
        onLoadFailed: {
            if (sidebar.remoteTurnActive && !sidebar.sending) {
                sidebar.remoteTurnActive = false;
                sidebar.liveStatus = "";
                sidebar.pendingConfirm = null;
                statusCmd.exec(Theme.agent(["--status"]));
            }
        }
    }
    Timer {
        // Fast while streaming our own turn; a slower safety poll otherwise (inotify does the rest).
        interval: sidebar.sending ? 250 : 1500
        repeat: true
        running: sidebar.sending || sidebar.isShowing
        onTriggered: liveView.reload()
    }
    Timer {
        id: focusTimer
        interval: 80
        onTriggered: if (sidebar.isShowing && sidebar.panel === "") input.forceActiveFocus()
    }
    ListModel { id: messages }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusLarge
        color: Theme.alpha(Theme.bgBase, 0.97)
        border.width: 1
        border.color: Theme.alpha(Theme.borderFocus, 0.5)
        clip: true
        transform: Translate {
            x: sidebar.isShowing ? 0 : -480
            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        }

        ColumnLayout {
            anchors { fill: parent; margins: 14 }
            spacing: 10

            // ---- header -----------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                spacing: 2

                Rectangle {
                    Layout.rightMargin: 8
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: Theme.radiusSmall + 2
                    color: Theme.alpha(Theme.accent, 0.16)
                    Icon {
                        anchors.centerIn: parent
                        icon: sidebar.panel === "settings" ? "󰒓" : "󰚩"
                        size: 17
                        color: Theme.accent
                    }
                }

                ColumnLayout {
                    visible: !titleEdit.visible
                    Layout.fillWidth: true
                    spacing: 1

                    UiText {
                        id: headerTitle
                        Layout.fillWidth: true
                        text: sidebar.panel === "settings" ? "Settings" : sidebar.sessionTitle
                        strong: true
                        font.pixelSize: 14

                        MouseArea {
                            anchors.fill: parent
                            enabled: sidebar.panel === "" && !!sidebar.sessionId
                            cursorShape: enabled ? Qt.IBeamCursor : Qt.ArrowCursor
                            onDoubleClicked: sidebar.renaming = true
                        }
                    }
                    // Provider · model; click opens the model picker.
                    UiText {
                        Layout.fillWidth: true
                        text: sidebar.providerLabel(sidebar.provider) + " · " + (sidebar.model || "Select model") + "  ▾"
                        small: true
                        color: modelMa.containsMouse || sidebar.panel === "models" ? Theme.accent : Theme.textMuted
                        MouseArea {
                            id: modelMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sidebar.panel = sidebar.panel === "models" ? "" : "models"
                        }
                    }
                }
                // Double-click the title to rename the current chat.
                TextField {
                    id: titleEdit
                    visible: sidebar.renaming
                    Layout.fillWidth: true
                    onVisibleChanged: if (visible) { text = sidebar.sessionTitle; input.selectAll(); focusInput(); }
                    onAccepted: {
                        sidebar.renaming = false;
                        if (text.trim() && text.trim() !== sidebar.sessionTitle) {
                            sidebar.sessionTitle = text.trim();
                            sidebar.sessionAction(["--session-rename-json=" + JSON.stringify({ id: sidebar.sessionId, title: text.trim() })], true);
                        }
                    }
                    onCancelled: sidebar.renaming = false
                    onFocusLost: sidebar.renaming = false
                }
                IconButton {
                    icon: "󰋚"
                    active: sidebar.panel === "sessions"
                    onClicked: {
                        sidebar.panel = sidebar.panel === "sessions" ? "" : "sessions";
                        if (sidebar.panel) statusCmd.exec(Theme.agent(["--status"]));
                    }
                }
                IconButton { icon: "󰐕"; onClicked: sidebar.sessionAction(["--session-new"]) }
                IconButton { icon: "󰒓"; active: sidebar.panel === "settings"; onClicked: sidebar.panel = sidebar.panel === "settings" ? "" : "settings" }
                IconButton { icon: "󰅖"; onClicked: Theme.closeAiSidebar() }
            }

            // ---- body -------------------------------------------------------
            SessionsPanel {
                visible: sidebar.panel === "sessions"
                Layout.fillWidth: true
                Layout.fillHeight: true
                sidebar: sidebar
            }

            Flickable {
                visible: sidebar.panel === "settings"
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: settings.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                SettingsPanel {
                    id: settings
                    width: parent.width
                    sidebar: sidebar
                }
            }

            Item {
                visible: sidebar.panel === "" || sidebar.panel === "models"
                Layout.fillWidth: true
                Layout.fillHeight: true

                ListView {
                    id: chat
                    anchors.fill: parent
                    clip: true
                    spacing: 18
                    model: messages
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: MessageView {
                        required property string json
                        required property int index
                        width: chat.width
                        message: JSON.parse(json)
                        liveStatus: index === messages.count - 1 ? sidebar.liveStatus : ""
                        onCopyRequested: (t) => Quickshell.clipboardText = t
                    }
                    footer: Item {
                        width: chat.width
                        height: sidebar.sending && sidebar.liveStatus && !(messages.count && JSON.parse(messages.get(messages.count - 1).json).streaming) ? 30 : 8
                        UiText {
                            visible: parent.height > 8
                            anchors.bottom: parent.bottom
                            text: sidebar.liveStatus
                            muted: true
                            small: true
                        }
                    }
                }

                ColumnLayout {
                    visible: messages.count === 0
                    anchors.centerIn: parent
                    width: parent.width - 32
                    spacing: 6
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: 8
                        implicitWidth: 56
                        implicitHeight: 56
                        radius: 18
                        color: Theme.alpha(Theme.accent, 0.16)
                        Icon { anchors.centerIn: parent; icon: "󰚩"; size: 26; color: Theme.accent }
                    }
                    UiText {
                        Layout.alignment: Qt.AlignHCenter
                        text: "How can I help?"
                        font.pixelSize: 17
                        strong: true
                    }
                    UiText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: 10
                        text: "I can inspect your screen and execute commands."
                        muted: true
                    }
                    Repeater {
                        model: [
                            { icon: "󰍹", text: "What is currently on my screen?" },
                            { icon: "󰋊", text: "Show disk usage and top processes" },
                            { icon: "󰖯", text: "List all open windows" }
                        ]
                        delegate: Rectangle {
                            id: sugg
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: Theme.radiusMedium
                            color: suggMa.containsMouse ? Theme.bgHover : Theme.alpha(Theme.bgSurface, 0.9)
                            border.width: 1
                            border.color: Theme.alpha(Theme.borderSubtle, 0.6)
                            RowLayout {
                                anchors { fill: parent; leftMargin: 14; rightMargin: 12 }
                                spacing: 12
                                Icon { Layout.preferredWidth: 20; icon: sugg.modelData.icon; size: 15; color: Theme.accent }
                                UiText { Layout.fillWidth: true; text: sugg.modelData.text }
                                Icon { icon: "󰁜"; size: 13; color: Theme.textMuted }
                            }
                            MouseArea {
                                id: suggMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    input.text = sugg.modelData.text;
                                    sidebar.submit();
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: sidebar.panel === "models"
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    implicitHeight: picker.implicitHeight + 20
                    radius: Theme.radiusMedium
                    color: Theme.bgSurface
                    border.width: 1
                    border.color: Theme.borderSubtle
                    ModelPicker {
                        id: picker
                        anchors { fill: parent; margins: 10 }
                        sidebar: sidebar
                    }
                }
            }

            // ---- mandatory shell command confirmation -----------------------
            Rectangle {
                visible: sidebar.pendingConfirm !== null && sidebar.panel !== "settings" && sidebar.panel !== "sessions"
                Layout.fillWidth: true
                implicitHeight: confirmCol.implicitHeight + 20
                radius: Theme.radiusMedium
                color: Theme.alpha(Theme.warning, 0.12)
                border.width: 1
                border.color: Theme.alpha(Theme.warning, 0.55)

                ColumnLayout {
                    id: confirmCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Icon { icon: "󰆍"; size: 14; color: Theme.warning }
                        UiText {
                            Layout.fillWidth: true
                            text: "Confirm · " + ((sidebar.pendingConfirm && sidebar.pendingConfirm.description) ? sidebar.pendingConfirm.description : "Shell Command")
                            strong: true
                            small: true
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: confirmCmdTxt.implicitHeight + 12
                        radius: Theme.radiusSmall
                        color: Theme.bgBase
                        border.width: 1
                        border.color: Theme.borderSubtle
                        UiText {
                            id: confirmCmdTxt
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 6 }
                            text: "$ " + ((sidebar.pendingConfirm && sidebar.pendingConfirm.command) ? sidebar.pendingConfirm.command : "")
                            mono: true
                            small: true
                            wrapMode: Text.WrapAnywhere
                            elide: Text.ElideNone
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Button { Layout.fillWidth: true; text: "Reject"; icon: "󰅖"; onClicked: sidebar.confirmCommand(false) }
                        Button { Layout.fillWidth: true; text: "Run"; icon: "󰄬"; primary: true; onClicked: sidebar.confirmCommand(true) }
                    }
                }
            }

            // ---- composer ---------------------------------------------------
            Rectangle {
                visible: sidebar.panel !== "settings" && sidebar.panel !== "sessions"
                Layout.fillWidth: true
                implicitHeight: Math.min(150, input.contentHeight + 16) + 48
                radius: Theme.radiusLarge
                color: Theme.bgSurface
                border.width: 1
                border.color: input.activeFocus ? Theme.alpha(Theme.accent, 0.6) : Theme.alpha(Theme.borderSubtle, 0.8)

                Flickable {
                    id: inputFlick
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: options.top; leftMargin: 12; rightMargin: 12; topMargin: 8 }
                    contentHeight: input.contentHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    TextEdit {
                        id: input
                        width: inputFlick.width
                        wrapMode: TextEdit.Wrap
                        color: Theme.textPrimary
                        selectionColor: Theme.alpha(Theme.accent, 0.4)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                        selectByMouse: true
                        onCursorRectangleChanged: {
                            if (cursorRectangle.y + cursorRectangle.height > inputFlick.contentY + inputFlick.height)
                                inputFlick.contentY = cursorRectangle.y + cursorRectangle.height - inputFlick.height;
                            else if (cursorRectangle.y < inputFlick.contentY)
                                inputFlick.contentY = cursorRectangle.y;
                        }
                        Keys.onPressed: (event) => {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                sidebar.submit();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (sidebar.panel) sidebar.panel = "";
                                else Theme.closeAiSidebar();
                                event.accepted = true;
                            }
                        }

                        UiText {
                            visible: !input.text && !input.activeFocus
                            text: "Message"
                            muted: true
                        }
                    }
                }

                RowLayout {
                    id: options
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 8; rightMargin: 8; bottomMargin: 8 }
                    spacing: 6

                    Repeater {
                        model: [
                            { key: "screen_context", icon: "󰹑", label: "Ctx" },
                            { key: "attach_screenshot", icon: "󰄀", label: "Scr" },
                            { key: "system_actions", icon: "󰆍", label: "Shell" },
                            { key: "memory_writes", icon: "󰠮", label: "Mem" }
                        ]
                        delegate: OptionChip {
                            required property var modelData
                            Layout.fillWidth: true
                            icon: modelData.icon
                            label: modelData.label
                            on: !!sidebar.config[modelData.key] && (modelData.key !== "attach_screenshot" || !!sidebar.config.screen_context)
                            onToggled: sidebar.toggleOption(modelData.key)
                        }
                    }

                    // Push-to-talk voice input button
                    Rectangle {
                        Layout.leftMargin: 2
                        implicitWidth: 32
                        implicitHeight: 32
                        radius: 16
                        color: sidebar.voiceRecording
                            ? Theme.alpha(Theme.danger, 0.24)
                            : (sidebar.voiceTranscribing ? Theme.alpha(Theme.accent, 0.2) : Theme.bgElevated)
                        border.width: sidebar.voiceRecording ? 1 : 0
                        border.color: Theme.danger
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Icon {
                            anchors.centerIn: parent
                            icon: sidebar.voiceRecording ? "󰓛" : (sidebar.voiceTranscribing ? "󰔟" : "󰍬")
                            size: 15
                            color: sidebar.voiceRecording ? Theme.danger : (sidebar.voiceTranscribing ? Theme.accent : Theme.textSecondary)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: sidebar.toggleVoice()
                        }
                    }

                    // Send / stop: filled accent circle.
                    Rectangle {
                        Layout.leftMargin: 2
                        implicitWidth: 32
                        implicitHeight: 32
                        radius: 16
                        readonly property bool ready: input.text.trim() !== ""
                        color: sidebar.sending ? Theme.alpha(Theme.danger, 0.2) : (ready ? Theme.accent : Theme.bgElevated)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Icon {
                            anchors.centerIn: parent
                            icon: sidebar.sending ? "󰓛" : "󰁝"
                            size: 15
                            color: sidebar.sending ? Theme.danger : (parent.ready ? Theme.bgBase : Theme.textMuted)
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (sidebar.sending) {
                                    sendProc.running = false;
                                    sidebar.liveStatus = "";
                                    statusCmd.exec(Theme.agent(["--status"]));
                                } else {
                                    sidebar.submit();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
