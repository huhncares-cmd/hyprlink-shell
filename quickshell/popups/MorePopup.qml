import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import "../settings.js" as Parts

// Everything that is not in the bar itself.
ColumnLayout {
    id: root
    spacing: 14
    readonly property bool wantsKeyboard: false
    readonly property var parts: Parts.modules.filter(m => Parts.zoneOf(Settings.values.bar, Settings.values.off, m.id) === "more")

    Title { title: I18n.tr("More") }

    GridLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 4
        columns: 3
        rowSpacing: 14
        columnSpacing: 4

        Repeater {
            model: root.parts.filter(m => m.id !== "tray")
            delegate: ActionTile {
                required property var modelData
                visible: Theme.available(modelData.id)
                icon: (modelData.more ?? modelData).icon
                label: I18n.tr((modelData.more ?? modelData).name)
                onClicked: {
                    if (modelData.popup) Theme.openPopup(modelData.popup, Theme.activeScreen);
                    else if (modelData.id === "settings") Theme.openSettings("", Theme.activeScreen);
                    else Theme.toggleAiSidebar(Theme.activeScreen);
                }
            }
        }
    }

    AppIcons { visible: count > 0 && root.parts.some(m => m.id === "tray") }
}
