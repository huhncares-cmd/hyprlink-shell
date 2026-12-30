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
    margins { top: Settings.atBottom ? 12 : 4; bottom: Settings.atBottom ? 4 : 12; left: 12 }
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
    property string sessionTitle: ""
    property string liveStatus: ""
    property var pendingConfirm: null
    property string panel: ""            // "", "sessions", "memory", "settings", "models"
    property bool renaming: false
    readonly property string provider: config.provider || "openai_oauth"
    readonly property string model: config.model || ""
    readonly property bool sending: sendProc.running
    readonly property bool modelsBusy: modelsCmd.running
    readonly property bool oauthBusy: oauthCmd.running
    readonly property string liveFile: Quickshell.env("XDG_RUNTIME_DIR") + "/quickshell-ai/ai-live.json"

    function providerLabel(p: string): string {
        return ({ openai_oauth: "ChatGPT", openai_api: "OpenAI", gemini_api: "Gemini", custom: I18n.tr("Custom API") })[p] || p;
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
            sessionTitle = d.session.title || "";
        }
        if (d.live_status !== undefined) liveStatus = d.live_status || "";
        if (d.pending_confirmation !== undefined) pendingConfirm = d.pending_confirmation || null;
        const foreign = !!d.session_id && d.session_id !== sessionId;
        const history = Theme.list(d.history);
        if (history && !foreign) syncHistory(history);
    }

    // Updates only changed rows so streaming does not re-render the whole chat.
    function syncHistory(history: var) {
        for (let i = 0; i < history.length; i++) {
            const json = JSON.stringify(history[i]);
            if (i < messages.count) {
                if (messages.get(i).json !== json) messages.set(i, { json: json });
            } else {
                messages.append({ json: json });
            }
        }
        if (messages.count > history.length) messages.remove(history.length, messages.count - history.length);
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
        liveStatus = config.screen_context ? I18n.tr("Capturing screen…") : I18n.tr("Sending…");
        chat.toEnd();
        sendProc.environment = { "HYPRLINK_PAYLOAD": text };
        sendProc.command = Theme.agent(["--send-stdin", "--session=" + sessionId]);
        sendProc.running = true;
    }

    onIsShowingChanged: {
        if (!isShowing) {
            if (voiceRecording) {
                voiceRecording = false;
                voiceTranscribing = false;
                voiceCmd.exec(["python3", Theme.script("voice-input.py"), "--cancel"]);
            }
            return;
        }
        chat.toEnd();
        statusCmd.exec(Theme.agent(["--status"]));
        focusTimer.restart();
    }
    onSessionIdChanged: chat.toEnd()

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
                sidebar.liveStatus = d.service ? I18n.tr("Listening, click again to stop. Your voice goes to {service}.", { service: d.service }) : I18n.tr("Listening, click again to stop");
            } else if (d.cancelled) {
                sidebar.liveStatus = "";
            } else {
                sidebar.voiceRecording = false;
                sidebar.voiceTranscribing = false;
                if (d.ok && d.text) {
                    sidebar.liveStatus = "";
                    input.text = input.text.trim() ? (input.text.trim() + " " + d.text) : d.text;
                    input.forceActiveFocus();
                } else {
                    sidebar.liveStatus = d.error || I18n.tr("No speech detected");
                }
            }
        }
    }
    function voiceInput(step: string) {
        voiceCmd.exec(["python3", Theme.script("voice-input.py"), step].concat(Settings.values.voiceOnline ? ["--online"] : []));
    }
    Timer { interval: 180000; running: sidebar.voiceRecording; onTriggered: sidebar.toggleVoice() }
    function toggleVoice() {
        if (sidebar.sending || sidebar.voiceTranscribing) return;
        if (!sidebar.voiceRecording) {
            voiceInput("--start");
        } else {
            sidebar.voiceRecording = false;
            sidebar.voiceTranscribing = true;
            sidebar.liveStatus = I18n.tr("Transcribing speech…");
            voiceInput("--stop");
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
        radius: Theme.radiusOuter
        color: Theme.surface
        // Barely visible on a wallpaper, but separates the window from a black one behind it
        border.width: 1
        border.color: Theme.containerHigh
        transform: Translate {
            x: sidebar.isShowing ? 0 : -480
            Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        }

        ColumnLayout {
            anchors { fill: parent; margins: 14 }
            spacing: 10

            // ---- header -----------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.topMargin: 2
                spacing: 2

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    UiText {
                        Layout.fillWidth: true
                        text: ({ settings: I18n.tr("Settings"), sessions: I18n.tr("Chats"), memory: I18n.tr("Memory") })[sidebar.panel] || I18n.tr("Assistant")
                        title: true
                        size: 24
                    }
                    // Provider and model; click opens the model list.
                    RowLayout {
                        id: modelRow
                        readonly property color ink: modelMa.containsMouse || sidebar.panel === "models" ? Theme.primary : Theme.textDim
                        Layout.fillWidth: true
                        spacing: 3
                        UiText {
                            Layout.maximumWidth: 230
                            text: sidebar.providerLabel(sidebar.provider) + ", " + (sidebar.model || I18n.tr("choose a model"))
                            size: 13
                            color: modelRow.ink
                            MouseArea {
                                id: modelMa
                                anchors { fill: parent; rightMargin: -24 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: sidebar.panel = sidebar.panel === "models" ? "" : "models"
                            }
                        }
                        Icon { icon: sidebar.panel === "models" ? "expand_less" : "expand_more"; size: 18; color: modelRow.ink }
                    }
                }
                IconButton { icon: "settings"; size: 40; active: sidebar.panel === "settings"; onClicked: sidebar.panel = sidebar.panel === "settings" ? "" : "settings" }
                IconButton { icon: "close"; size: 40; onClicked: Theme.closeAiSidebar() }
            }

            // Current chat (right click: rename), memory, new chat.
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    id: chatPill
                    readonly property bool open: sidebar.panel === "sessions"
                    readonly property color ink: open ? Theme.textOnPrimary : Theme.text
                    visible: !titleEdit.visible
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: 22
                    color: open ? Theme.primary : Theme.containerHigh
                    Rectangle { anchors.fill: parent; radius: parent.radius; color: chatPill.ink; opacity: chatPillMa.containsMouse ? 0.08 : 0 }
                    RowLayout {
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 28)
                        spacing: 6
                        Icon { icon: chatPill.open ? "expand_less" : "expand_more"; size: 20; color: chatPill.ink }
                        UiText { Layout.fillWidth: true; text: sidebar.sessionTitle; strong: true; color: chatPill.ink }
                    }
                    MouseArea {
                        id: chatPillMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (m) => {
                            if (m.button === Qt.RightButton) {
                                if (sidebar.sessionId) sidebar.renaming = true;
                                return;
                            }
                            sidebar.panel = sidebar.panel === "sessions" ? "" : "sessions";
                            if (sidebar.panel) statusCmd.exec(Theme.agent(["--status"]));
                        }
                    }
                }
                TextField {
                    id: titleEdit
                    visible: sidebar.renaming
                    Layout.fillWidth: true
                    implicitHeight: 44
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
                    icon: "psychology"
                    size: 44
                    tonal: true
                    active: sidebar.panel === "memory"
                    onClicked: {
                        sidebar.panel = sidebar.panel === "memory" ? "" : "memory";
                        if (sidebar.panel) statusCmd.exec(Theme.agent(["--status"]));
                    }
                }
                IconButton { icon: "add"; size: 44; tonal: true; onClicked: sidebar.sessionAction(["--session-new"]) }
            }

            // ---- body -------------------------------------------------------
            SessionsPanel {
                visible: sidebar.panel === "sessions"
                Layout.fillWidth: true
                Layout.fillHeight: true
                sidebar: sidebar
            }

            Flickable {
                visible: sidebar.panel === "settings" || sidebar.panel === "memory"
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: sidebar.panel === "memory" ? memory.implicitHeight : settings.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                SettingsPanel {
                    id: settings
                    visible: sidebar.panel === "settings"
                    width: parent.width
                    sidebar: sidebar
                }
                MemoryPanel {
                    id: memory
                    visible: sidebar.panel === "memory"
                    width: parent.width
                    sidebar: sidebar
                }
            }

            Item {
                visible: sidebar.panel === "" || sidebar.panel === "models"
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Not a ListView: it drops and rebuilds rows that grow after creation, without end
                Flickable {
                    id: chat
                    property bool atEnd: true
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: rows.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    function toEnd() {
                        atEnd = true;
                        contentY = Math.max(0, contentHeight - height);
                    }
                    onMovementEnded: atEnd = contentY >= contentHeight - height - 40
                    onContentHeightChanged: if (atEnd) toEnd()
                    onHeightChanged: if (atEnd) toEnd()

                    Column {
                        id: rows
                        width: chat.width
                        spacing: 10
                        Repeater {
                            model: messages
                            delegate: MessageView {
                                required property string json
                                required property int index
                                width: rows.width
                                message: JSON.parse(json)
                                liveStatus: index === messages.count - 1 ? sidebar.liveStatus : ""
                                onCopyRequested: (t) => Quickshell.clipboardText = t
                            }
                        }
                        Item {
                            width: rows.width
                            height: sidebar.sending && sidebar.liveStatus && !(messages.count && JSON.parse(messages.get(messages.count - 1).json).streaming) ? 30 : 8
                            UiText {
                                visible: parent.height > 8
                                anchors.bottom: parent.bottom
                                x: 8
                                text: sidebar.liveStatus
                                muted: true
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: messages.count === 0 && sidebar.panel === ""
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                    spacing: 10
                    UiText { Layout.leftMargin: 8; text: I18n.tr("How can I help?"); title: true; size: 20 }
                    Group {
                        Repeater {
                            model: [
                                { icon: "monitor", text: I18n.tr("What is on my screen right now?") },
                                { icon: "storage", text: I18n.tr("Show disk usage and top processes") },
                                { icon: "web_asset", text: I18n.tr("List all open windows") }
                            ]
                            delegate: ListItem {
                                required property var modelData
                                icon: modelData.icon
                                title: modelData.text
                                onClicked: {
                                    input.text = modelData.text;
                                    sidebar.submit();
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: sidebar.panel === "models"
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom }
                    color: Theme.surface
                    ModelPicker {
                        id: picker
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        maxHeight: parent.height - 50
                        sidebar: sidebar
                    }
                }
            }

            // ---- mandatory shell command confirmation -----------------------
            Group {
                visible: sidebar.pendingConfirm !== null && ["", "models"].includes(sidebar.panel)
                GroupBox {
                    spacing: 6
                    UiText {
                        Layout.fillWidth: true
                        text: (sidebar.pendingConfirm && sidebar.pendingConfirm.description) || I18n.tr("Run this command?")
                        strong: true
                        wrapMode: Text.WordWrap
                        elide: Text.ElideNone
                    }
                    UiText {
                        Layout.fillWidth: true
                        text: (sidebar.pendingConfirm && sidebar.pendingConfirm.command) || ""
                        mono: true
                        size: 13
                        wrapMode: Text.WrapAnywhere
                        elide: Text.ElideNone
                    }
                }
                GroupBox {
                    padding: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Button { Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 42; text: I18n.tr("Reject"); base: Theme.containerHighest; ink: Theme.text; onClicked: sidebar.confirmCommand(false) }
                        Button { Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: 42; text: I18n.tr("Run"); primary: true; onClicked: sidebar.confirmCommand(true) }
                    }
                }
            }

            // ---- what the assistant may see and do ---------------------------
            Segmented {
                visible: composer.visible
                checks: true
                segmentHeight: 36
                options: [
                    { value: "screen_context", label: I18n.tr("Windows") },
                    { value: "attach_screenshot", label: I18n.tr("Screen") },
                    { value: "system_actions", label: "Shell" },
                    { value: "memory_writes", label: I18n.tr("Memory") }
                ]
                chosen: (key) => !!sidebar.config[key] && (key !== "attach_screenshot" || !!sidebar.config.screen_context)
                onPicked: (key) => sidebar.toggleOption(key)
            }

            // ---- message field ----------------------------------------------
            Rectangle {
                id: composer
                visible: ["", "models"].includes(sidebar.panel)
                Layout.fillWidth: true
                implicitHeight: Math.max(52, Math.min(170, input.contentHeight + 32))
                radius: 26
                color: Theme.containerHigh
                border.width: input.activeFocus ? 2 : 0
                border.color: Theme.primary

                Flickable {
                    id: inputFlick
                    anchors { left: parent.left; right: buttons.left; top: parent.top; bottom: parent.bottom; leftMargin: 20; rightMargin: 6; topMargin: 16; bottomMargin: 14 }
                    contentHeight: input.contentHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    TextEdit {
                        id: input
                        width: inputFlick.width
                        wrapMode: TextEdit.Wrap
                        color: Theme.text
                        selectionColor: Theme.alpha(Theme.primary, 0.4)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.fontSize
                        font.variableAxes: Theme.axes(Theme.fontSize, 450, 0)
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
                            visible: !input.text
                            text: I18n.tr("Message")
                            muted: true
                        }
                    }
                }

                RowLayout {
                    id: buttons
                    anchors { right: parent.right; bottom: parent.bottom; margins: 5 }
                    spacing: 2

                    // Click to talk, click again to stop
                    IconButton {
                        size: 42
                        iconSize: 22
                        icon: sidebar.voiceRecording ? "stop" : sidebar.voiceTranscribing ? "hourglass_empty" : "mic"
                        active: sidebar.voiceRecording
                        onClicked: sidebar.toggleVoice()
                    }
                    IconButton {
                        size: 42
                        iconSize: 22
                        icon: sidebar.sending ? "stop" : "arrow_upward"
                        active: true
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
