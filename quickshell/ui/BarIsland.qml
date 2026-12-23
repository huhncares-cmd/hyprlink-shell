import QtQuick
import QtQuick.Layouts
import qs

// Rounded island of the bar; each one holds things that belong together.
Rectangle {
    id: island
    default property alias content: row.data
    property alias spacing: row.spacing
    property int padding: 4

    implicitHeight: 38
    implicitWidth: row.implicitWidth + padding * 2
    radius: height / 2
    color: Theme.alpha(Theme.surface, 0.94)

    RowLayout {
        id: row
        anchors { left: parent.left; leftMargin: island.padding; verticalCenter: parent.verticalCenter }
        spacing: 2
    }
}
