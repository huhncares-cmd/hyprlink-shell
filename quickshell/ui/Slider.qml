import QtQuick
import qs

// Horizontal slider for 0..1 values; emits `moved` while dragging/scrolling.
Item {
    id: slider
    property real value: 0
    property color fill: Theme.accent
    property real wheelStep: 0.05
    signal moved(real value)

    implicitHeight: 20
    implicitWidth: 120

    function emitAt(x: real) {
        slider.moved(Math.max(0, Math.min(1, x / width)));
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: 4
        radius: 2
        color: Theme.bgActive

        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, slider.value))
            height: parent.height
            radius: 2
            color: slider.fill
        }
    }

    Rectangle {
        x: slider.width * Math.max(0, Math.min(1, slider.value)) - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: 12
        height: 12
        radius: 6
        color: Theme.textPrimary
        visible: ma.containsMouse || ma.pressed
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: (m) => slider.emitAt(m.x)
        onPositionChanged: (m) => { if (pressed) slider.emitAt(m.x); }
        onWheel: (w) => slider.moved(Math.max(0, Math.min(1, slider.value + (w.angleDelta.y > 0 ? slider.wheelStep : -slider.wheelStep))))
    }
}
