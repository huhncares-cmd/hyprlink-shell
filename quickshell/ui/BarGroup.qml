import QtQuick
import QtQuick.Layouts
import qs

// Soft capsule that groups related bar items (workspaces, status, clock).
Rectangle {
    id: group
    default property alias content: row.data
    property alias spacing: row.spacing
    property int padding: 3

    implicitHeight: 32
    implicitWidth: row.implicitWidth + padding * 2
    radius: 16
    color: Theme.alpha(Theme.bgSurface, 0.75)
    border.width: 1
    border.color: Theme.alpha(Theme.borderSubtle, 0.55)

    RowLayout {
        id: row
        anchors { left: parent.left; leftMargin: group.padding; verticalCenter: parent.verticalCenter }
        spacing: 0
    }
}
