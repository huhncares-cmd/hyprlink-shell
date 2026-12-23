import QtQuick
import QtQuick.Layouts
import qs

// Button inside a bar island: icon and/or label, filled while its popup is open.
Rectangle {
    id: pill
    property string icon: ""
    property string label: ""
    property string detail: ""        // quieter text in front of the label
    property color iconColor: Theme.textDim
    property bool active: false
    property int badgeCount: 0
    property int maxLabel: 170
    readonly property color ink: active ? Theme.textOnPrimary : Theme.text
    signal clicked(var mouse)
    signal scrolled(int delta)

    implicitHeight: 30
    implicitWidth: label === "" && badgeCount === 0 ? 36 : row.implicitWidth + 22
    radius: ma.pressed ? 10 : height / 2
    color: active ? Theme.primary : ma.containsMouse ? Theme.containerHighest : "transparent"
    Behavior on color { ColorAnimation { duration: 120 } }
    Behavior on radius { NumberAnimation { duration: 120 } }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Icon {
            visible: pill.icon !== ""
            icon: pill.icon
            size: 19
            color: pill.active ? pill.ink : pill.iconColor
        }
        UiText { visible: text !== ""; text: pill.detail; color: pill.active ? pill.ink : Theme.textDim }
        UiText {
            visible: text !== ""
            text: pill.label
            strong: true
            color: pill.ink
            Layout.maximumWidth: pill.maxLabel
        }
        Rectangle {
            visible: pill.badgeCount > 0
            implicitHeight: 18
            implicitWidth: Math.max(18, badge.implicitWidth + 10)
            radius: 9
            color: pill.active ? Theme.textOnPrimary : Theme.primary
            UiText {
                id: badge
                anchors.centerIn: parent
                text: pill.badgeCount > 99 ? "99+" : String(pill.badgeCount)
                small: true
                strong: true
                color: pill.active ? Theme.primary : Theme.textOnPrimary
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => pill.clicked(m)
        onWheel: (w) => pill.scrolled(w.angleDelta.y)
    }
}
