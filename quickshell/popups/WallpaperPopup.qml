pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.ui

ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false
    Component.onCompleted: Wallpapers.refresh()

    Title {
        title: I18n.tr("Wallpaper")
        IconButton {
            icon: "shuffle"
            onClicked: Wallpapers.shuffle()
        }
        IconButton {
            icon: "folder_open"
            onClicked: {
                Theme.closePopup();
                Quickshell.execDetached(["nautilus", Wallpapers.dir]);
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 6
        rowSpacing: 6

        Repeater {
            model: Wallpapers.files
            delegate: Rectangle {
                id: tile
                required property string modelData
                readonly property bool chosen: Wallpapers.current === modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 94
                radius: 22
                color: chosen ? Theme.primary : "transparent"

                ClippingRectangle {
                    anchors { fill: parent; margins: tile.chosen ? 4 : 0 }
                    radius: tile.chosen ? 18 : tileMa.containsMouse ? 28 : 22
                    color: Theme.containerHigh
                    Behavior on radius { NumberAnimation { duration: 140 } }
                    Image {
                        anchors.fill: parent
                        source: "file://" + Wallpapers.dir + "/" + tile.modelData
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize { width: 320; height: 190 }
                    }
                }
                Rectangle {
                    visible: tile.chosen
                    anchors { right: parent.right; bottom: parent.bottom; margins: 8 }
                    width: 28
                    height: 28
                    radius: 14
                    color: Theme.primary
                    Icon { anchors.centerIn: parent; icon: "check"; size: 18; color: Theme.textOnPrimary }
                }
                MouseArea {
                    id: tileMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Wallpapers.apply(tile.modelData)
                }
            }
        }
    }

    Group {
        ListItem {
            title: I18n.tr("Colours from the wallpaper")
            subtitle: I18n.tr("For the bar, windows, lock screen and phone")
            icon: "palette"
            interactive: false
            Toggle {
                checked: Theme.colorMode === "dynamic"
                onToggled: (v) => Theme.setColorMode(v ? "dynamic" : "default")
            }
        }
    }
}
