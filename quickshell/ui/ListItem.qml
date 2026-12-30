import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs

// Row of a Group: optional leading icon or picture, title/subtitle, trailing content (default property).
GroupRow {
    id: item
    property string icon: ""
    property color iconColor: selected ? Theme.textOnPrimary : Theme.primary
    property color dot: "transparent"
    property string thumbnail: ""
    // App icons have their own shape: a frame around them only looks like an empty border.
    property bool framed: true
    property string title: ""
    property string subtitle: ""
    property int titleSize: Theme.fontSize
    property bool selected: false
    property bool interactive: true
    default property alias trailing: trailingRow.data
    readonly property bool hovered: hover.hovered
    readonly property color ink: selected ? Theme.textOnPrimary : Theme.text
    signal clicked()
    signal rightClicked()

    implicitHeight: Math.max(subtitle !== "" || thumbnail !== "" ? 54 : 46, trailingRow.implicitHeight + 10)
    color: selected ? Theme.primary : base
    Behavior on color { ColorAnimation { duration: 120 } }

    HoverHandler { id: hover }

    Rectangle {
        anchors.fill: parent
        topLeftRadius: item.topLeftRadius
        topRightRadius: item.topRightRadius
        bottomLeftRadius: item.bottomLeftRadius
        bottomRightRadius: item.bottomRightRadius
        color: item.ink
        opacity: item.interactive && item.hovered ? 0.08 : 0
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: item.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (m) => m.button === Qt.RightButton ? item.rightClicked() : item.clicked()
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 16; rightMargin: 10 }
        spacing: 12

        ClippingRectangle {
            visible: item.thumbnail !== "" && thumbImg.status === Image.Ready
            Layout.preferredWidth: 38
            Layout.preferredHeight: 38
            Layout.leftMargin: -6
            radius: item.framed ? 12 : 0
            color: item.framed ? Theme.containerHighest : "transparent"

            Image {
                id: thumbImg
                anchors.fill: parent
                source: item.thumbnail
                fillMode: item.framed ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                asynchronous: true
                sourceSize: Qt.size(76, 76)
            }
        }

        Rectangle { visible: item.dot.a > 0; implicitWidth: 12; implicitHeight: 12; radius: 6; color: item.dot }

        Icon {
            visible: item.icon !== "" && !(item.thumbnail !== "" && thumbImg.status === Image.Ready)
            icon: item.icon
            size: 22
            color: item.iconColor
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            UiText {
                Layout.fillWidth: true
                text: item.title
                size: item.titleSize
                strong: item.selected
                color: item.ink
            }
            UiText {
                Layout.fillWidth: true
                visible: item.subtitle !== ""
                text: item.subtitle
                small: true
                color: item.selected ? Theme.textOnPrimary : Theme.textDim
            }
        }

        RowLayout {
            id: trailingRow
            spacing: 4
        }
    }
}
