import QtQuick
import QtQuick.Layouts
import qs

// Choice in a loose row: filled when on.
Rectangle {
    id: chip
    property string icon: ""
    property string label: ""
    property color dot: "transparent"
    property bool on: false
    property bool faded: false
    readonly property color ink: on ? Theme.textOnPrimary : Theme.text
    signal toggled()
    signal rightClicked()

    implicitHeight: 34
    implicitWidth: Math.min(row.implicitWidth + 24, 220)
    radius: height / 2
    color: on ? Theme.primary : Theme.containerHigh
    opacity: faded ? 0.5 : 1
    Behavior on color { ColorAnimation { duration: 120 } }

    Rectangle { anchors.fill: parent; radius: parent.radius; color: chip.ink; opacity: ma.containsMouse ? 0.08 : 0 }
    RowLayout {
        id: row
        anchors.centerIn: parent
        width: Math.min(implicitWidth, chip.width - 20)
        spacing: 6
        Rectangle { visible: chip.dot.a > 0; implicitWidth: 9; implicitHeight: 9; radius: 5; color: chip.dot }
        Icon { visible: chip.icon !== ""; icon: chip.icon; size: 16; color: chip.ink }
        UiText { Layout.fillWidth: true; text: chip.label; size: 13; strong: chip.on; color: chip.ink }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => m.button === Qt.RightButton ? chip.rightClicked() : chip.toggled()
    }
}
