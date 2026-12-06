import QtQuick
import QtQuick.Layouts
import qs

// Compact bar button: glyph + optional label, highlighted while its popup is open.
Rectangle {
    id: pill
    property string icon: ""
    property string label: ""
    property color iconColor: Theme.textSecondary
    property bool active: false
    // Quick tool (clipboard, wallpaper): always tinted so it stands out from passive tray icons.
    property bool tool: false
    property int badgeCount: 0
    signal clicked(var mouse)
    signal scrolled(int delta)

    implicitHeight: 28
    implicitWidth: row.implicitWidth + 18
    radius: 14
    color: active ? Theme.alpha(Theme.accent, 0.24)
         : tool ? Theme.alpha(Theme.accent, ma.containsMouse ? 0.2 : 0.11)
         : (ma.containsMouse ? Theme.bgHover : "transparent")
    border.width: tool ? 1 : 0
    border.color: Theme.alpha(Theme.accent, active ? 0.5 : 0.28)
    Behavior on color { ColorAnimation { duration: 120 } }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon {
            icon: pill.icon
            color: pill.active || pill.tool ? Theme.accent : pill.iconColor
        }
        UiText {
            visible: pill.label !== ""
            text: pill.label
            strong: true
            Layout.maximumWidth: 160
        }
        Rectangle {
            visible: pill.badgeCount > 0
            implicitHeight: 16
            implicitWidth: Math.max(16, badgeTxt.implicitWidth + 8)
            radius: 8
            color: Theme.accent
            UiText {
                id: badgeTxt
                anchors.centerIn: parent
                text: pill.badgeCount > 99 ? "99+" : String(pill.badgeCount)
                small: true
                strong: true
                color: Theme.bgBase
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
