import QtQuick
import QtQuick.Layouts
import qs

// On/off option whose state is obvious: accent fill, border and accent icon/label when on.
Rectangle {
    id: chip
    property string icon: ""
    property string label: ""
    property bool on: false
    signal toggled()

    implicitHeight: 30
    implicitWidth: row.implicitWidth + 20
    radius: height / 2
    color: on ? Theme.alpha(Theme.accent, ma.containsMouse ? 0.26 : 0.18) : (ma.containsMouse ? Theme.bgHover : "transparent")
    border.width: 1
    border.color: on ? Theme.alpha(Theme.accent, 0.7) : Theme.borderFocus
    Behavior on color { ColorAnimation { duration: 120 } }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon { icon: chip.icon; size: 13; color: chip.on ? Theme.accent : Theme.textMuted }
        UiText { text: chip.label; small: true; strong: chip.on; color: chip.on ? Theme.accent : Theme.textMuted }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.toggled()
    }
}
