import QtQuick
import QtQuick.Layouts
import qs

// Raised surface that groups related controls inside a popup.
Rectangle {
    id: card
    default property alias content: column.data
    property alias spacing: column.spacing
    property int padding: 12

    Layout.fillWidth: true
    implicitHeight: column.implicitHeight + padding * 2
    radius: Theme.radiusMedium
    color: Theme.alpha(Theme.bgSurface, 0.85)
    border.width: 1
    border.color: Theme.alpha(Theme.borderSubtle, 0.6)

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.padding }
        spacing: 10
    }
}
