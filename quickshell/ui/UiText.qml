import QtQuick
import qs

// Body text with the shell's typography. `muted`/`small`/`strong` cover most variations.
// The line box is balanced so capitals and digits sit in the optical centre (Adwaita Sans has
// more room below the baseline than above cap height, which made labels look low).
Text {
    id: label
    property bool muted: false
    property bool small: false
    property bool strong: false
    property bool mono: false

    // > 0: capitals sit below the box centre by this much.
    readonly property real capShift: (fontInfo.ascent - fontInfo.descent - capMetrics.tightBoundingRect.height) / 2

    color: muted ? Theme.textMuted : Theme.textPrimary
    textFormat: Text.PlainText
    font.family: mono ? Theme.fontMono : Theme.fontSans
    font.pixelSize: small ? Theme.fontSmall : Theme.fontSize
    font.weight: strong ? Font.DemiBold : Font.Normal
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
    topPadding: Math.max(0, -2 * capShift)
    bottomPadding: Math.max(0, 2 * capShift)

    FontMetrics { id: fontInfo; font: label.font }
    TextMetrics { id: capMetrics; font: label.font; text: "H" }
}
