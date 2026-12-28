import QtQuick
import QtQuick.Layouts
import Quickshell
import qs

// Round action with its name underneath, like in Android's share sheet.
ColumnLayout {
    id: tile
    property string icon: ""
    property string label: ""
    property bool danger: false
    // Name in the settings ("power", "lock") if it can be left out of its menu
    property string menu: ""
    property string part: ""
    property bool available: true
    readonly property bool chosen: part === "" || Settings.shows(menu, part)
    readonly property bool editing: part !== "" && QsWindow.window?.previews === true
    signal clicked()

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    spacing: 5
    visible: editing || (available && chosen)
    opacity: enabled && chosen ? 1 : 0.35

    Rectangle {
        Layout.alignment: Qt.AlignHCenter
        implicitWidth: 64
        implicitHeight: 50
        radius: ma.pressed ? 14 : 25
        color: tile.danger && ma.containsMouse ? Theme.errorContainer : Theme.secondaryContainer
        Behavior on radius { NumberAnimation { duration: 120 } }
        Behavior on color { ColorAnimation { duration: 120 } }
        Rectangle { anchors.fill: parent; radius: parent.radius; color: Theme.textOnSecondaryContainer; opacity: ma.containsMouse && !tile.danger ? 0.1 : 0 }
        Icon {
            anchors.centerIn: parent
            icon: tile.icon
            size: 24
            color: tile.danger && ma.containsMouse ? Theme.textOnErrorContainer : Theme.textOnSecondaryContainer
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tile.clicked()
        }
    }
    UiText {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: tile.label
        size: 13
        muted: true
    }
}
