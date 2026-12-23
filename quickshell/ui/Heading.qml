import QtQuick
import QtQuick.Layouts
import qs

// Heading above a group.
RowLayout {
    id: header
    property string title: ""
    default property alias trailing: trailingRow.data
    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 4
    Layout.topMargin: 8
    spacing: 8

    UiText { Layout.fillWidth: true; text: header.title; title: true; size: 15 }
    RowLayout { id: trailingRow; spacing: 4 }
}
