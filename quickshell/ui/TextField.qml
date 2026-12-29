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
    signal keyPressed(var event)    // before the field itself uses it

    implicitHeight: 42
    implicitWidth: 160
    radius: height / 2
    color: Theme.containerHighest
    border.width: input.activeFocus ? 2 : 0
    border.color: Theme.primary

    function focusInput() {
        input.forceActiveFocus();
    }

    TextInput {
        id: input
        anchors { fill: parent; leftMargin: 18; rightMargin: 18 }
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.text
        selectionColor: Theme.alpha(Theme.primary, 0.4)
        font.family: field.mono ? Theme.fontMono : Theme.fontSans
        font.pixelSize: field.mono ? 13 : Theme.fontSize
        font.variableAxes: field.mono ? ({}) : Theme.axes(Theme.fontSize, 450, 0)
        echoMode: field.password ? TextInput.Password : TextInput.Normal
        selectByMouse: true
        clip: true
        onAccepted: field.accepted()
        onTextEdited: field.edited(text)
        onActiveFocusChanged: if (!activeFocus) field.focusLost()
        Keys.onEscapePressed: field.cancelled()
        Keys.onPressed: (e) => field.keyPressed(e)

        UiText {
            anchors.fill: parent
            visible: !input.text && !input.activeFocus
            text: field.placeholder
            muted: true
            size: input.font.pixelSize
        }
    }
}
