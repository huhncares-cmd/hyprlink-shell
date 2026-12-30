pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import qs
import qs.ui

// The app icons as a list, for those who do not want them in the bar. A click opens the app, its menu
// unfolds below: a menu window of its own would close the popup.
Group {
    id: root
    readonly property int count: SystemTray.items.values.length
    property var open: null             // app whose menu is unfolded
    property var path: []               // submenus on the way to the shown one

    function unfold(app: var) {
        root.path = [];
        root.open = root.open === app ? null : app;
    }

    Repeater {
        model: SystemTray.items
        delegate: ColumnLayout {
            id: app
            required property var modelData
            required property int index
            readonly property bool isLast: index === root.count - 1
            readonly property bool isOpen: root.open === modelData
            Layout.fillWidth: true
            spacing: 3

            ListItem {
                first: app.index === 0
                last: app.isLast && !app.isOpen
                thumbnail: app.modelData.icon
                framed: false
                title: app.modelData.tooltipTitle || app.modelData.title || app.modelData.id
                onClicked: {
                    if (app.modelData.onlyMenu) {
                        root.unfold(app.modelData);
                    } else {
                        app.modelData.activate();
                        Theme.closePopup();
                    }
                }
                onRightClicked: if (app.modelData.hasMenu) root.unfold(app.modelData)
                IconButton {
                    visible: app.modelData.hasMenu
                    icon: app.isOpen ? "expand_less" : "expand_more"
                    size: 32
                    onClicked: root.unfold(app.modelData)
                }
            }

            // A submenu only has entries while the menus above it are held open as well.
            QsMenuOpener { id: menu; menu: app.isOpen ? app.modelData.menu : null }
            Instantiator {
                id: submenus
                model: app.isOpen ? root.path.length : 0
                delegate: QsMenuOpener {
                    required property int index
                    menu: root.path[index] ?? null
                }
            }
            ListItem {
                visible: app.isOpen && root.path.length > 0
                first: false
                last: false
                base: Theme.container
                icon: "arrow_back"
                title: I18n.tr("Back")
                onClicked: root.path = root.path.slice(0, -1)
            }
            Repeater {
                readonly property int depth: Math.min(submenus.count, root.path.length)
                model: !app.isOpen ? null : (depth > 0 ? submenus.objectAt(depth - 1) : menu)?.children ?? null
                delegate: ListItem {
                    id: entry
                    required property var modelData
                    visible: !modelData.isSeparator && modelData.text !== ""
                    first: false
                    last: app.isLast && y + height > app.height - 1
                    base: Theme.container
                    enabled: modelData.enabled
                    opacity: enabled ? 1 : 0.5
                    title: modelData.text
                    onClicked: {
                        if (modelData.hasChildren) {
                            root.path = root.path.concat([modelData]);
                        } else {
                            modelData.triggered();
                            Theme.closePopup();
                        }
                    }
                    Icon {
                        Layout.rightMargin: 6
                        visible: icon !== ""
                        icon: entry.modelData.hasChildren ? "chevron_right" : entry.modelData.checkState === Qt.Checked ? "check" : ""
                        size: 18
                        color: Theme.textDim
                    }
                }
            }
        }
    }
}
