pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Lock, log out, sleep, reboot and power off over the whole screen, by mouse, arrows or letter.
Overlay {
    id: win
    readonly property var keys: ({ lock: "L", logout: "E", sleep: "U", reboot: "R", poweroff: "S" })
    property int at: Math.max(0, Session.actions.findIndex(a => a.id === Theme.sessionChoice))

    anchors { right: true; bottom: true }

    Rectangle {
        id: back
        anchors.fill: parent
        color: Theme.alpha(Theme.surface, 0.72)
        focus: true
        Component.onCompleted: forceActiveFocus()

        Keys.onPressed: (e) => {
            const count = Session.actions.length;
            const typed = Session.actions.find(a => win.keys[a.id] === e.text.toUpperCase());
            if (e.key === Qt.Key_Escape) Theme.closePopup();
            else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) win.at = (win.at + count - 1) % count;
            else if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) win.at = (win.at + 1) % count;
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) Session.run(Session.actions[win.at].id);
            else if (typed) Session.run(typed.id);
            else return;
            e.accepted = true;
        }

        MouseArea { anchors.fill: parent; onClicked: Theme.closePopup() }

        RowLayout {
            anchors.centerIn: parent
            spacing: 20
            Repeater {
                model: Session.actions
                delegate: ColumnLayout {
                    id: action
                    required property var modelData
                    required property int index
                    readonly property bool chosen: index === win.at
                    spacing: 14

                    Rectangle {
                        implicitWidth: 144
                        implicitHeight: 144
                        radius: action.chosen ? 72 : 36
                        color: action.chosen ? Theme.primary : Theme.containerHigh
                        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Icon { anchors.centerIn: parent; icon: action.modelData.icon; size: 52; color: action.chosen ? Theme.textOnPrimary : Theme.text }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: win.at = action.index
                            onClicked: Session.run(action.modelData.id)
                        }
                    }
                    UiText { Layout.alignment: Qt.AlignHCenter; text: I18n.tr(action.modelData.name); size: 16; strong: action.chosen }
                    UiText { Layout.alignment: Qt.AlignHCenter; text: win.keys[action.modelData.id]; muted: true; size: 13 }
                }
            }
        }
    }
}
