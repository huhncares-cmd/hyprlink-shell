import QtQuick
import QtQuick.Layouts
import qs

// Name of the open popup: tells at a glance where you are. Controls go to the right.
RowLayout {
    id: header
    property string title: ""
    property string subtitle: ""
    default property alias trailing: trailingRow.data
    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 2
    Layout.topMargin: 4
    spacing: 10

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        UiText { Layout.fillWidth: true; text: header.title; title: true; size: 24 }
        UiText { Layout.fillWidth: true; visible: text !== ""; text: header.subtitle; muted: true }
    }
    RowLayout { id: trailingRow; spacing: 4 }
}
