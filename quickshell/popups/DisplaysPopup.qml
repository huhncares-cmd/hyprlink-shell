import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import qs.settings

ColumnLayout {
    spacing: 10
    readonly property bool wantsKeyboard: false

    Title {
        title: I18n.tr("Displays")
        IconButton { icon: "settings"; onClicked: Theme.openSettings("screens", Theme.activeScreen) }
    }
    ScreenDesk { Layout.fillWidth: true; Layout.bottomMargin: 2 }
}
