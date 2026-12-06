import QtQuick
import QtQuick.Layouts
import qs

// Row with optional leading glyph, title/subtitle and trailing content (default property).
Rectangle {
    id: item
    property string icon: ""
    property color iconColor: selected ? Theme.accent : Theme.textSecondary
    property string title: ""
    property string subtitle: ""
    property bool selected: false
    property bool interactive: true
    default property alias trailing: trailingRow.data
    readonly property bool hovered: ma.containsMouse
    signal clicked()
    signal rightClicked()

    implicitHeight: subtitle !== "" ? 44 : 34
    radius: Theme.radiusSmall
    color: selected ? Theme.alpha(Theme.accent, 0.13) : (ma.containsMouse && interactive ? Theme.bgSurface : "transparent")
    Behavior on color { ColorAnimation { duration: 120 } }

    // Accent marker for the selected row.
    Rectangle {
        visible: item.selected
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: 3
        height: parent.height - 16
        radius: 2
        color: Theme.accent
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: item.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (m) => m.button === Qt.RightButton ? item.rightClicked() : item.clicked()
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
        spacing: 10

        Icon {
            visible: item.icon !== ""
            icon: item.icon
            color: item.iconColor
            Layout.preferredWidth: 18
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            UiText {
                Layout.fillWidth: true
                text: item.title
                strong: item.selected
                color: item.selected ? Theme.textPrimary : Theme.textSecondary
            }
            UiText {
                Layout.fillWidth: true
                visible: item.subtitle !== ""
                text: item.subtitle
                muted: true
                small: true
            }
        }

        RowLayout {
            id: trailingRow
            spacing: 4
        }
    }
}
