import QtQuick
import QtQuick.Layouts

// Vertical Flickable that grows with its content up to `maxHeight` (children use Layout.fillWidth).
Flickable {
    id: area
    property real maxHeight: 320
    property alias spacing: inner.spacing
    default property alias content: inner.data

    implicitHeight: Math.min(inner.implicitHeight, maxHeight)
    contentWidth: width
    contentHeight: inner.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    ColumnLayout {
        id: inner
        width: area.width
        spacing: 2
    }
}
