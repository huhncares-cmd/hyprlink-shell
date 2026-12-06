pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Notifications
import qs
import qs.ui

// Notification history & Do Not Disturb toggle popup.
ColumnLayout {
    id: root
    spacing: 10
    property int maxListHeight: 380
    readonly property bool wantsKeyboard: false

    Component.onCompleted: NotificationStore.markRead()

    SectionHeader {
        Layout.fillWidth: true
        title: "Notifications"
        icon: NotificationStore.dnd ? "󰂛" : "󰂚"
        tint: NotificationStore.dnd ? Theme.warning : Theme.accent
        subtitle: NotificationStore.dnd ? "Muted (Do Not Disturb)" : (NotificationStore.history.length + " saved")

        IconButton {
            visible: NotificationStore.history.length > 0
            icon: "󰎟"
            size: 26
            iconSize: 13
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

            delegate: Rectangle {
                id: hCard
                required property var modelData
                readonly property bool isCritical: modelData.urgency === NotificationUrgency.Critical
                Layout.fillWidth: true
                implicitHeight: hCol.implicitHeight + 18
                radius: Theme.radiusMedium
                color: Theme.bgSurface
                border.width: 1
                border.color: isCritical ? Theme.alpha(Theme.danger, 0.45) : Theme.alpha(Theme.borderSubtle, 0.6)

                ColumnLayout {
                    id: hCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        UiText {
                            text: hCard.modelData.appName || "System"
                            small: true
                            strong: true
                            color: hCard.isCritical ? Theme.danger : Theme.accent
                        }
                        UiText {
                            text: "· " + (hCard.modelData.time || "")
                            small: true
                            muted: true
                        }
                        Item { Layout.fillWidth: true }
                        IconButton {
                            icon: "󰅖"
                            size: 22
                            iconSize: 11
                            onClicked: NotificationStore.removeHistoryItem(hCard.modelData.seq)
                        }
                    }

                    UiText {
                        Layout.fillWidth: true
                        visible: (hCard.modelData.summary || "") !== ""
                        text: hCard.modelData.summary || ""
                        textFormat: Text.PlainText
                        strong: true
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    UiText {
                        Layout.fillWidth: true
                        visible: (hCard.modelData.body || "") !== ""
                        text: hCard.modelData.body || ""
                        textFormat: Text.PlainText
                        small: true
                        muted: true
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    UiText {
        Layout.fillWidth: true
        visible: NotificationStore.history.length === 0
        text: "No notifications"
        muted: true
    }
}
