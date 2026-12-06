import QtQuick
import qs

// Nerd-font glyph, optically centred: Nerd Font icons sit off-centre in their advance box
// (and often overflow it), so the ink box is measured and balanced with padding. Anchoring
// or laying out an Icon therefore centres the visible glyph, not the font cell.
Text {
    id: glyph
    property string icon: ""
    property int size: 15

    readonly property rect ink: metrics.tightBoundingRect
    readonly property real inkDx: icon === "" ? 0 : (ink.x + ink.width / 2) - metrics.advanceWidth / 2
    readonly property real inkDy: icon === "" ? 0 : (fontInfo.ascent + ink.y + ink.height / 2) - (fontInfo.ascent + fontInfo.descent) / 2
    readonly property real overflow: Math.max(0, ink.width - metrics.advanceWidth) / 2

    text: icon
    color: Theme.textSecondary
    font.family: Theme.fontMono
    font.pixelSize: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter

    leftPadding: overflow + Math.max(0, -2 * inkDx)
    rightPadding: overflow + Math.max(0, 2 * inkDx)
    topPadding: Math.max(0, -2 * inkDy)
    bottomPadding: Math.max(0, 2 * inkDy)

    TextMetrics { id: metrics; font: glyph.font; text: glyph.icon }
    FontMetrics { id: fontInfo; font: glyph.font }
}
