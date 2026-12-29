pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Settings of the shell: pages on the left, the chosen one on the right. A window like any other, so it
// can be moved, resized and closed. Everything counts at once, so the bar shows every change.
FloatingWindow {
    id: win
    readonly property bool previews: true     // menus in here are edited, they do nothing
    readonly property var pages: [
        { id: "bar", name: I18n.tr("Bar"), icon: "web_asset", source: barPage },
        { id: "menus", name: I18n.tr("Menus"), icon: "tune", source: menusPage },
        { id: "shortcuts", name: I18n.tr("Shortcuts"), icon: "keyboard", source: shortcutsPage },
        { id: "screens", name: I18n.tr("Screens"), icon: "monitor", source: screensPage },
        { id: "features", name: I18n.tr("Features"), icon: "apps", source: featuresPage }
    ]
    readonly property var page: pages.find(p => p.id === Theme.settingsPage) ?? pages[0]

    title: "Shell Settings"
    implicitWidth: 820
    implicitHeight: Math.min(760, (Theme.settingsScreen?.height ?? 880) - 120)
    minimumSize: Qt.size(800, 400)
    color: Theme.surface
    onClosed: Theme.settingsOpen = false

    Item {
        id: content
        readonly property bool active: Window.active
        onActiveChanged: Theme.settingsFocused = active
        Component.onDestruction: Theme.settingsFocused = false
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: Theme.settingsOpen = false

        // The free places at the top move the window
        Item {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 60
            DragHandler { target: null; onActiveChanged: if (active) win.startSystemMove() }
        }

        ColumnLayout {
            id: nav
            anchors { left: parent.left; top: parent.top; margins: 14 }
            width: 180
            spacing: 4

            UiText { Layout.leftMargin: 14; Layout.topMargin: 8; Layout.bottomMargin: 14; text: I18n.tr("Settings"); title: true; size: 24 }
            Repeater {
                model: win.pages
                delegate: Rectangle {
                    id: entry
                    required property var modelData
                    readonly property bool on: win.page.id === modelData.id
                    readonly property color ink: on ? Theme.textOnSecondaryContainer : Theme.textDim
                    objectName: "page-" + modelData.id
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: height / 2
                    color: on ? Theme.secondaryContainer : over.containsMouse ? Theme.containerHigh : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }
                    RowLayout {
                        anchors { fill: parent; leftMargin: 16; rightMargin: 12 }
                        spacing: 12
                        Icon { icon: entry.modelData.icon; size: 22; color: entry.ink }
                        UiText { Layout.fillWidth: true; text: entry.modelData.name; strong: true; color: entry.ink }
                    }
                    MouseArea {
                        id: over
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Theme.settingsPage = entry.modelData.id
                    }
                }
            }
        }

        RowLayout {
            id: head
            anchors { left: nav.right; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14; topMargin: 14 }
            height: 46
            UiText { Layout.fillWidth: true; Layout.leftMargin: 8; text: win.page.name; title: true; size: 20 }
            IconButton { icon: "close"; onClicked: Theme.settingsOpen = false }
        }

        Flickable {
            id: scroll
            anchors { left: nav.right; right: parent.right; top: head.bottom; bottom: parent.bottom; leftMargin: 14; rightMargin: 14; topMargin: 6; bottomMargin: 1 }
            contentWidth: width
            contentHeight: body.height + 18
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Loader {
                id: body
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(scroll.width, 760)
                focus: true
                sourceComponent: win.page.source
                onSourceComponentChanged: scroll.contentY = 0
            }
        }
    }

    Component { id: barPage; BarPage {} }
    Component { id: menusPage; MenusPage {} }
    Component { id: shortcutsPage; ShortcutsPage {} }
    Component { id: screensPage; ScreensPage {} }
    Component { id: featuresPage; FeaturesPage {} }
}
