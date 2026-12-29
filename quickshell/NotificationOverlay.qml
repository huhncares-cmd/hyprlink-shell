pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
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
    implicitWidth: 392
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

                readonly property color ink: isCritical ? Theme.textOnErrorContainer : Theme.text
                readonly property color dim: isCritical ? Theme.textOnErrorContainer : Theme.textDim

                Layout.fillWidth: true
                implicitHeight: innerCol.implicitHeight + 26
                radius: Theme.radiusOuter
                color: isCritical ? Theme.errorContainer : Theme.surface
                border.width: isCritical ? 0 : 1
                border.color: Theme.containerHigh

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
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 18; rightMargin: 12; topMargin: 10 }
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Icon {
                            icon: card.isCritical ? "error" : card.isHyprLink ? "smartphone" : "notifications"
                            size: 18
                            color: card.isCritical ? card.ink : Theme.primary
                        }
                        UiText {
                            Layout.fillWidth: true
                            text: (card.modelData.appName || I18n.tr("Notification")) + (card.modelData.time ? ", " + card.modelData.time : "")
                            size: 13
                            color: card.dim
                        }

                        // The ring runs out until the notification hides; it pauses under the pointer.
                        Item {
                            implicitWidth: 34
                            implicitHeight: 34
                            Shape {
                                anchors.fill: parent
                                visible: card.totalMs > 0
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: card.isCritical ? card.ink : cardHover.hovered || card.isReplying ? Theme.outline : Theme.primary
                                    strokeWidth: 2.5
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        centerX: 17; centerY: 17; radiusX: 14; radiusY: 14
                                        startAngle: -90
                                        sweepAngle: 360 * (card.totalMs > 0 ? card.remainingMs / card.totalMs : 0)
                                        Behavior on sweepAngle { NumberAnimation { duration: 100 } }
                                    }
                                }
                            }
                            IconButton {
                                anchors.centerIn: parent
                                icon: "close"
                                size: 26
                                iconSize: 16
                                ink: card.dim
                                onClicked: {
                                    if (card.isReplying) win.replyingSeq = -1;
                                    NotificationStore.dismissToast(card.modelData.seq);
                                }
                            }
                        }
                    }

                    UiText {
                        Layout.fillWidth: true
                        Layout.rightMargin: 6
                        visible: text !== ""
                        text: card.modelData.summary || ""
                        title: true
                        size: 16
                        color: card.ink
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                    }

                    UiText {
                        Layout.fillWidth: true
                        Layout.rightMargin: 6
                        visible: text !== ""
                        text: card.modelData.body || ""
                        color: card.dim
                        wrapMode: Text.WordWrap
                        maximumLineCount: 4
                    }

                    // Inline reply directly inside the notification
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        visible: card.isReplying
                        spacing: 6

                        TextField {
                            id: replyField
                            Layout.fillWidth: true
                            placeholder: card.modelData.inlinePlaceholder || I18n.tr("Write a reply")
                            onAccepted: card.sendReply()
                            onCancelled: {
                                text = "";
                                win.replyingSeq = -1;
                            }
                        }
                        IconButton { icon: "send"; size: 42; iconSize: 20; active: true; onClicked: card.sendReply() }
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        visible: card.hasActions && !card.isReplying
                        spacing: 6

                        Repeater {
                            model: card.modelData.actions ?? []
                            delegate: Button {
                                required property var modelData
                                text: modelData.text
                                width: Math.min(implicitWidth, 200)
                                implicitHeight: 36
                                primary: ["default", "reply", "copy"].includes(modelData.identifier)
                                onClicked: {
                                    if (modelData.identifier === "reply" && card.supportsInline) {
                                        win.replyingSeq = card.modelData.seq;
                                        Qt.callLater(() => replyField.focusInput());
                                    } else {
                                        NotificationStore.invokeAction(card.modelData.seq, modelData.index);
                                    }
                                }
                            }
                        }
                    }
                }

                function sendReply() {
                    const msg = replyField.text.trim();
                    if (msg.length === 0) return;
                    replyField.text = "";
                    win.replyingSeq = -1;
                    NotificationStore.sendInlineReply(card.modelData.seq, msg);
                }
            }
        }
    }
}
