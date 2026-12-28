import QtQuick
import Quickshell
import qs

// Android's thick slider for 0..1: icon in the filled part, value in the empty one.
// With `iconButton` a click on the icon emits iconClicked() (mute).
Item {
    id: level
    property real value: 0
    property string icon: ""
    property string label: ""
    property int thickness: 42
    property bool dimmed: false
    property bool iconButton: false
    property real wheelStep: 0.05
    property color track: Theme.containerHigh
    readonly property color fill: dimmed ? Theme.outline : Theme.primary
    readonly property color ink: dimmed ? Theme.surface : Theme.textOnPrimary
    readonly property real shown: Math.max(0, Math.min(1, value))
    readonly property real filled: (width - 16) * shown
    signal moved(real value)
    signal iconClicked()

    implicitHeight: thickness + 8
    implicitWidth: 120
    opacity: enabled ? 1 : 0.5

    function emitAt(x: real) {
        level.moved(Math.max(0, Math.min(1, (x - 8) / (width - 16))));
    }

    Rectangle {
        id: on
        anchors.verticalCenter: parent.verticalCenter
        width: level.filled
        height: level.thickness
        topLeftRadius: Math.min(level.thickness * 0.36, width)
        bottomLeftRadius: topLeftRadius
        topRightRadius: 5
        bottomRightRadius: 5
        color: level.fill
    }
    Rectangle {
        x: level.filled + 6
        width: 4
        height: parent.height
        radius: 2
        color: level.fill
    }
    Rectangle {
        id: off
        anchors.verticalCenter: parent.verticalCenter
        x: level.filled + 16
        width: Math.max(0, level.width - x)
        height: level.thickness
        topLeftRadius: 5
        bottomLeftRadius: 5
        topRightRadius: Math.min(level.thickness * 0.36, width)
        bottomRightRadius: topRightRadius
        color: level.track
    }
    // Icon and value move to the other part when their own one gets too narrow.
    Icon {
        readonly property bool inside: on.width > 42
        visible: level.icon !== ""
        anchors.verticalCenter: parent.verticalCenter
        x: inside ? 14 : off.x + 10
        icon: level.icon
        size: 22
        color: inside ? level.ink : Theme.textDim
    }
    UiText {
        readonly property bool inside: off.width < 58
        visible: level.label !== ""
        anchors.verticalCenter: parent.verticalCenter
        x: (inside ? on.width : level.width) - width - 14
        text: level.label
        strong: true
        color: inside ? level.ink : Theme.textDim
    }

    MouseArea {
        property bool onIcon: false
        property real startX: 0
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onPressed: (m) => {
            startX = m.x;
            onIcon = level.iconButton && m.x < 42;
            if (!onIcon) level.emitAt(m.x);
        }
        onPositionChanged: (m) => {
            if (onIcon && Math.abs(m.x - startX) < 6) return;
            onIcon = false;
            level.emitAt(m.x);
        }
        onReleased: if (onIcon) level.iconClicked()
        onWheel: (w) => {
            if (level.QsWindow.window?.previews === true) w.accepted = false;     // scrolls the page around it
            else level.moved(Math.max(0, Math.min(1, level.value + (w.angleDelta.y > 0 ? level.wheelStep : -level.wheelStep))));
        }
    }
}
