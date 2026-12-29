pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import "../settings.js" as Parts

// An action with its shortcuts. Click a shortcut to change it, + for another one.
ListItem {
    id: row
    property var keys: []
    property bool digits: false     // held together with a number
    property int recording: -1      // the shortcut that is being recorded; one more than there are for a new one
    signal record(int index)
    signal remove(int index)

    interactive: false

    component KeyChip: Rectangle {
        id: chip
        property string text: ""
        property bool on: false
        property bool removable: false
        signal clicked()
        signal removed()
        implicitWidth: label.implicitWidth + 24 + (cross.visible ? 18 : 0)
        implicitHeight: 32
        radius: height / 2
        color: on ? Theme.primary : Theme.containerHighest

        Rectangle { anchors.fill: parent; radius: parent.radius; color: Theme.text; opacity: hover.hovered && !chip.on ? 0.08 : 0 }
        HoverHandler { id: hover }
        UiText {
            id: label
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            text: chip.text
            size: 13
            strong: true
            color: chip.on ? Theme.textOnPrimary : Theme.text
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
        IconButton {
            id: cross
            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
            visible: chip.removable && !chip.on
            icon: "close"
            size: 24
            onClicked: chip.removed()
        }
    }

    Repeater {
        model: row.keys
        delegate: KeyChip {
            required property string modelData
            required property int index
            on: row.recording === index
            text: on ? I18n.tr("Press the keys") : Parts.keyLabel(modelData, row.digits, I18n.tr)
            removable: true
            onClicked: row.record(index)
            onRemoved: row.remove(index)
        }
    }
    KeyChip {
        visible: row.recording === row.keys.length
        on: true
        text: row.digits ? I18n.tr("Hold the keys and press a number") : I18n.tr("Press the keys")
        onClicked: row.record(-1)
    }
    IconButton {
        visible: row.recording < 0
        icon: "add"
        size: 32
        onClicked: row.record(row.keys.length)
    }
}
