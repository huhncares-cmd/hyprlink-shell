import QtQuick
import QtQuick.Layouts
import qs

// Quiet explanation below or above what it explains; as long as it needs to be.
UiText {
    property bool problem: false
    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 8
    visible: text !== ""
    muted: true
    color: problem ? Theme.error : Theme.textDim
    wrapMode: Text.WordWrap
    elide: Text.ElideNone
}
