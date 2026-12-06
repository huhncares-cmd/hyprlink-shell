import QtQuick
import QtQuick.Layouts
import qs

// Text button. `primary` = filled accent, `danger` = filled danger, otherwise a quiet surface button.
Rectangle {
    id: btn
    property string text: ""
    property string icon: ""
    property bool primary: false
    property bool danger: false
    property bool busy: false
    signal clicked()

    implicitHeight: 32
    implicitWidth: row.implicitWidth + 24
    radius: Theme.radiusSmall
    color: danger ? (ma.containsMouse ? Qt.lighter(Theme.danger, 1.08) : Theme.danger)
                  : primary ? (ma.containsMouse ? Qt.lighter(Theme.accent, 1.08) : Theme.accent)
                            : (ma.containsMouse ? Theme.bgHover : Theme.bgElevated)
    opacity: enabled ? 1 : 0.45
    Behavior on color { ColorAnimation { duration: 120 } }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Icon {
            visible: btn.icon !== "" || btn.busy
            icon: btn.busy ? "󰔟" : btn.icon
            size: 13
            color: (btn.primary || btn.danger) ? Theme.bgBase : Theme.textSecondary
        }
        UiText {
            text: btn.text
            visible: text !== ""
            strong: true
            color: (btn.primary || btn.danger) ? Theme.bgBase : Theme.textPrimary
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        enabled: !btn.busy
        onClicked: btn.clicked()
    }
}
