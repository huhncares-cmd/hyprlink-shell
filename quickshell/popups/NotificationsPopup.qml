pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import qs
import qs.ui

// Notification history & Do Not Disturb toggle popup.
ColumnLayout {
    id: root
    spacing: 10
    property int maxListHeight: 380
    readonly property bool wantsKeyboard: false

    Component.onCompleted: if (QsWindow.window?.previews !== true) NotificationStore.markRead()

    Heading {
        title: NotificationStore.dnd ? I18n.tr("Notifications are muted") : NotificationStore.history.length > 0 ? I18n.tr("Notifications") : I18n.tr("No notifications")
        IconButton {
            visible: NotificationStore.history.length > 0
            icon: "delete_sweep"
            danger: true
            onClicked: NotificationStore.clearHistory()
        }
        Toggle {
            checked: !NotificationStore.dnd
            onToggled: (v) => NotificationStore.dnd = !v
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: root.maxListHeight
        visible: NotificationStore.history.length > 0

        Repeater {
            model: NotificationStore.history

            delegate: GroupBox {
                id: entry
                required property var modelData
                readonly property bool isCritical: modelData.urgency === NotificationUrgency.Critical
                readonly property color ink: isCritical ? Theme.textOnErrorContainer : Theme.text
                readonly property color dim: isCritical ? Theme.textOnErrorContainer : Theme.textDim
                base: isCritical ? Theme.errorContainer : Theme.containerHigh
                padding: 10
                spacing: 1

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    spacing: 8
                    UiText { Layout.fillWidth: true; text: entry.modelData.appName || I18n.tr("System"); small: true; color: entry.dim }
                    UiText { text: entry.modelData.time || ""; small: true; color: entry.dim }
                    IconButton { icon: "close"; size: 26; onClicked: NotificationStore.removeHistoryItem(entry.modelData.seq) }
                }
                UiText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    visible: text !== ""
                    text: entry.modelData.summary || ""
                    strong: true
                    color: entry.ink
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                }
                UiText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.bottomMargin: 4
                    visible: text !== ""
                    text: entry.modelData.body || ""
                    color: entry.dim
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                }
            }
        }
    }
}
