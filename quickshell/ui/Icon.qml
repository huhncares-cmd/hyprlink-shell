import QtQuick
import qs
import "Icons.js" as Icons

// Rounded Material icon by name, e.g. "lock" (all names: Icons.js). The size is always even, like
// the surfaces behind it: Qt centres on whole pixels, an odd icon sits half a pixel off.
Text {
    property string icon: ""
    property int size: 20

    text: Icons.glyph(icon)
    color: Theme.textDim
    font.family: Theme.fontIcons
    font.pixelSize: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
