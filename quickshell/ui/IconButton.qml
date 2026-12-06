import QtQuick
import qs

// Flat square button with a glyph; highlighted while `active`.
Rectangle {
    id: btn
    property string icon: ""
    property int size: 30
    property int iconSize: 15
    property bool active: false
    property bool danger: false
    property color iconColor: active ? Theme.accent : (ma.containsMouse ? (danger ? Theme.danger : Theme.textPrimary) : Theme.textSecondary)
    readonly property bool hovered: ma.containsMouse
    signal clicked()

    implicitWidth: size
    implicitHeight: size
    radius: Theme.radiusSmall
    color: active ? Theme.alpha(Theme.accent, 0.14) : (ma.containsMouse ? Theme.bgHover : "transparent")
    opacity: enabled ? 1 : 0.4
    Behavior on color { ColorAnimation { duration: 120 } }

    Icon {
        anchors.centerIn: parent
        icon: btn.icon
        size: btn.iconSize
        color: btn.iconColor
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
