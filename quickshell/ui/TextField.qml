import QtQuick
import qs

// Single-line input with placeholder.
Rectangle {
    id: field
    property alias text: input.text
    property alias input: input
    property string placeholder: ""
    property bool password: false
    property bool mono: false
    signal accepted()
    signal edited(string text)
    signal cancelled()          // Escape
    signal focusLost()

    implicitHeight: 32
    implicitWidth: 160
    radius: Theme.radiusSmall
    color: Theme.bgSurface
    border.width: 1
    border.color: input.activeFocus ? Theme.alpha(Theme.accent, 0.6) : "transparent"

    function focusInput() {
        input.forceActiveFocus();
    }

    TextInput {
        id: input
        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.textPrimary
        selectionColor: Theme.alpha(Theme.accent, 0.4)
        font.family: field.mono ? Theme.fontMono : Theme.fontSans
        font.pixelSize: field.mono ? 12 : Theme.fontSize
        echoMode: field.password ? TextInput.Password : TextInput.Normal
        selectByMouse: true
        clip: true
        onAccepted: field.accepted()
        onTextEdited: field.edited(text)
        onActiveFocusChanged: if (!activeFocus) field.focusLost()
        Keys.onEscapePressed: field.cancelled()

        UiText {
            anchors.fill: parent
            visible: !input.text && !input.activeFocus
            text: field.placeholder
            muted: true
            font.pixelSize: input.font.pixelSize
        }
    }
}
