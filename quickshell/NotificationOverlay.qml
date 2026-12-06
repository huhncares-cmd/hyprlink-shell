pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs
import qs.ui

// Floating top-right notification stack with clickable action buttons, inline reply input, and hover pause.
PanelWindow {
    id: win
    required property var targetScreen
    screen: targetScreen

    property int replyingSeq: -1

    readonly property bool isTargetMonitor: {
        const mon = Hyprland.focusedMonitor;
        if (mon && targetScreen) return mon.name === targetScreen.name;
        return Quickshell.screens.length > 0 && Quickshell.screens[0] === targetScreen;
    }

    readonly property bool hasActiveReply: replyingSeq >= 0 && NotificationStore.toasts.some(t => t.seq === replyingSeq)

    visible: isTargetMonitor && NotificationStore.toasts.length > 0
    anchors { top: true; right: true }
    margins { top: 8; right: 12 }
    implicitWidth: 376
    implicitHeight: Math.min(stack.implicitHeight + 4, targetScreen ? targetScreen.height - 80 : 800)
    exclusiveZone: 0
    color: "transparent"
    focusable: hasActiveReply

    WlrLayershell.namespace: "quickshell-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: hasActiveReply ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    ColumnLayout {
        id: stack
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 8

        Repeater {
            model: NotificationStore.toasts

            delegate: Rectangle {
                id: card
                required property var modelData
                readonly property bool isCritical: modelData.urgency === NotificationUrgency.Critical
                readonly property bool isHyprLink: (modelData.appName || "").toLowerCase().indexOf("hyprlink") >= 0
                readonly property bool hasActions: (modelData.actions ?? []).length > 0
                readonly property bool supportsInline: (modelData.replyKey || "") !== "" || !!modelData.hasNativeInline
                readonly property bool isReplying: win.replyingSeq === modelData.seq
                readonly property int totalMs: modelData.timeoutMs ?? 0
                property int remainingMs: totalMs

                Layout.fillWidth: true
                implicitHeight: innerCol.implicitHeight + 24 + (card.totalMs > 0 ? 3 : 0)
                radius: Theme.radiusLarge
                color: Theme.alpha(Theme.bgBase, 0.96)
                border.width: 1
                border.color: isCritical ? Theme.alpha(Theme.danger, 0.75)
                            : (isReplying || cardHover.hovered) ? Theme.alpha(Theme.accent, 0.65)
                            : Theme.alpha(Theme.borderFocus, 0.65)
                clip: true

                Behavior on border.color { ColorAnimation { duration: 140 } }

                HoverHandler { id: cardHover }

                Timer {
                    interval: 100
                    repeat: true
                    running: card.totalMs > 0 && !cardHover.hovered && !card.isReplying
                    onTriggered: {
                        card.remainingMs -= 100;
                        if (card.remainingMs <= 0) {
                            NotificationStore.expireToast(card.modelData.seq);
                        }
                    }
                }

                Rectangle {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 10; bottomMargin: 10 }
                    width: 3
                    radius: 2
                    color: card.isCritical ? Theme.danger : (card.hasActions || card.isHyprLink ? Theme.accent : Theme.borderFocus)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (card.isReplying) return;
                        if (m.button === Qt.RightButton) {
                            NotificationStore.dismissToast(card.modelData.seq);
                        } else {
                            NotificationStore.invokeDefault(card.modelData.seq);
                        }
                    }
                }

                ColumnLayout {
                    id: innerCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 12; topMargin: 12 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            implicitWidth: 22
                            implicitHeight: 22
                            radius: 6
                            color: card.isCritical ? Theme.alpha(Theme.danger, 0.18) : Theme.alpha(Theme.accent, 0.14)
                            Icon {
                                anchors.centerIn: parent
                                icon: card.isCritical ? "󰀪" : card.isHyprLink ? "󰄜" : "󰂚"
                                size: 12
                                color: card.isCritical ? Theme.danger : Theme.accent
                            }
                        }

                        UiText {
                            text: card.modelData.appName || "Notification"
                            small: true
                            strong: true
                            color: card.isCritical ? Theme.danger : Theme.accent
                        }

                        UiText {
                            text: "· " + (card.modelData.time || "")
                            small: true
                            muted: true
                        }

                        Item { Layout.fillWidth: true }

                        IconButton {
                            icon: "󰅖"
                            size: 24
                            iconSize: 12
                            onClicked: {
                                if (card.isReplying) win.replyingSeq = -1;
                                NotificationStore.dismissToast(card.modelData.seq);
                            }
                        }
                    }

                    UiText {
                        Layout.fillWidth: true
                        visible: (card.modelData.summary || "") !== ""
                        text: card.modelData.summary || ""
                        textFormat: Text.PlainText
                        strong: true
                        color: Theme.textPrimary
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    UiText {
                        Layout.fillWidth: true
                        visible: (card.modelData.body || "") !== ""
                        text: card.modelData.body || ""
                        textFormat: Text.PlainText
                        color: Theme.textSecondary
                        wrapMode: Text.WordWrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                    }

                    // Inline reply field directly inside the notification card (no external search prompt)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        visible: card.isReplying
                        spacing: 6

                        TextField {
                            id: replyField
                            Layout.fillWidth: true
                            placeholder: card.modelData.inlinePlaceholder || "Write a reply…"
                            onAccepted: {
                                if (text.trim().length > 0) {
                                    const msg = text.trim();
                                    text = "";
                                    win.replyingSeq = -1;
                                    NotificationStore.sendInlineReply(card.modelData.seq, msg);
                                }
                            }
                            Keys.onEscapePressed: {
                                text = "";
                                win.replyingSeq = -1;
                            }
                        }

                        Button {
                            text: "Send"
                            primary: true
                            onClicked: {
                                if (replyField.text.trim().length > 0) {
                                    const msg = replyField.text.trim();
                                    replyField.text = "";
                                    win.replyingSeq = -1;
                                    NotificationStore.sendInlineReply(card.modelData.seq, msg);
                                }
                            }
                        }
                    }

                    // Clickable action buttons
                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        visible: card.hasActions && !card.isReplying
                        spacing: 6

                        Repeater {
                            model: card.modelData.actions ?? []

                            delegate: Rectangle {
                                id: actBtn
                                required property var modelData
                                readonly property bool isPrimary: modelData.identifier === "default" || modelData.identifier === "reply" || modelData.identifier === "copy"
                                readonly property bool isDismiss: modelData.identifier === "dismiss"

                                implicitHeight: 28
                                implicitWidth: Math.min(actLabel.implicitWidth + 20, 175)
                                radius: Theme.radiusSmall
                                color: isPrimary
                                    ? (actMa.containsMouse ? Theme.alpha(Theme.accent, 0.30) : Theme.alpha(Theme.accent, 0.18))
                                    : isDismiss
                                        ? (actMa.containsMouse ? Theme.alpha(Theme.danger, 0.22) : Theme.bgElevated)
                                        : (actMa.containsMouse ? Theme.bgHover : Theme.bgElevated)
                                border.width: 1
                                border.color: isPrimary
                                    ? Theme.alpha(Theme.accent, 0.5)
                                    : isDismiss && actMa.containsMouse
                                        ? Theme.alpha(Theme.danger, 0.55)
                                        : Theme.alpha(Theme.borderSubtle, 0.8)
                                Behavior on color { ColorAnimation { duration: 110 } }

                                UiText {
                                    id: actLabel
                                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 10; rightMargin: 10 }
                                    horizontalAlignment: Text.AlignHCenter
                                    text: actBtn.modelData.text
                                    textFormat: Text.PlainText
                                    small: true
                                    strong: actBtn.isPrimary
                                    color: actBtn.isPrimary
                                        ? Theme.accent
                                        : (actBtn.isDismiss && actMa.containsMouse ? Theme.danger : Theme.textPrimary)
                                }

                                MouseArea {
                                    id: actMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (actBtn.modelData.identifier === "reply" && card.supportsInline) {
                                            win.replyingSeq = card.modelData.seq;
                                            Qt.callLater(() => replyField.focusInput());
                                        } else {
                                            NotificationStore.invokeAction(card.modelData.seq, actBtn.modelData.index);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: card.totalMs > 0
                    anchors { left: parent.left; bottom: parent.bottom }
                    height: 2
                    width: card.totalMs > 0 ? Math.max(0, Math.round(parent.width * (card.remainingMs / card.totalMs))) : 0
                    color: (cardHover.hovered || card.isReplying) ? Theme.textMuted : Theme.alpha(Theme.accent, 0.6)
                    Behavior on width { NumberAnimation { duration: 100 } }
                }
            }
        }
    }
}
