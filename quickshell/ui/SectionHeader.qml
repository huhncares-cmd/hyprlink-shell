import QtQuick
import QtQuick.Layouts
import qs

// Popup/section title with an optional tinted icon badge and trailing controls (default property).
RowLayout {
    id: header
    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property color tint: Theme.accent
    default property alias trailing: trailingRow.data
    spacing: 10

    Rectangle {
        visible: header.icon !== ""
        implicitWidth: 28
        implicitHeight: 28
        radius: Theme.radiusSmall
        color: Theme.alpha(header.tint, 0.16)
        Icon {
            anchors.centerIn: parent
            icon: header.icon
            size: 14
            color: header.tint
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        UiText {
            Layout.fillWidth: true
            text: header.title
            strong: true
            font.pixelSize: 14
        }
        UiText {
            Layout.fillWidth: true
            visible: header.subtitle !== ""
            text: header.subtitle
            muted: true
            small: true
        }
    }

    RowLayout {
        id: trailingRow
        spacing: 2
    }
}
