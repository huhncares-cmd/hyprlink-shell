pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.ui
import "search.js" as Search

// Emoji next to the text cursor (shell.qml says where); the chosen one is typed there.
// The list comes from scripts/build-emoji.py.
Overlay {
    id: win
    readonly property int columns: 9
    readonly property int cell: 40
    readonly property string wanted: Search.fold(search.text.trim())
    readonly property var known: JSON.parse(file.text())
    // Words to look for: those of the own language first, the English ones always work
    readonly property var words: known.emoji.map(e => {
        const all = Search.fold(I18n.language === "de" ? e[3] + "\n" + e[2] : e[2]);
        const fields = [];
        all.split("\n").forEach((list, l) => list.split("|").forEach((word, i) => fields.push([word, (i === 0 ? 1 : 0.95) - l * 0.1])));
        return { all: all, fields: fields };
    })
    readonly property var recent: Habits.most("emoji").slice(0, 45)
    property int group: recent.length > 0 ? -1 : 0
    readonly property var shown: wanted !== "" ? find() : group < 0 ? known.emoji.filter(e => recent.includes(e[0])).sort((a, b) => recent.indexOf(a[0]) - recent.indexOf(b[0]))
        : known.emoji.filter(e => e[1] === group)
    property int at: 0
    onShownChanged: at = 0

    implicitWidth: card.width
    implicitHeight: card.height
    // Above the line if there is no room below it, so that the text stays visible
    readonly property real wantedTop: {
        const spot = Theme.emojiSpot;
        if (!spot) return (screenHeight - implicitHeight) / 2;
        return spot.above !== undefined && spot.y + implicitHeight + 8 > screenHeight ? spot.above - implicitHeight : spot.y;
    }
    margins {
        left: Math.floor(Math.max(8, Math.min(screenWidth - implicitWidth - 8, (Theme.emojiSpot?.x ?? (screenWidth - implicitWidth) / 2))))
        top: Math.floor(Math.max(8, Math.min(screenHeight - implicitHeight - 8, wantedTop)))
    }

    function find(): var {
        const out = [], parts = win.wanted.split(/\s+/);
        for (let i = 0; i < win.words.length; i++) {
            const text = win.words[i];
            if (!parts.every(p => text.all.includes(p))) continue;
            const fits = Search.best(win.wanted, text.fields, false);
            if (fits > 0) out.push([fits + Math.min(10, 4 * Habits.weight("emoji", win.known.emoji[i][0])), i]);
        }
        return out.sort((a, b) => b[0] - a[0] || a[1] - b[1]).slice(0, 180).map(f => win.known.emoji[f[1]]);
    }
    function toned(entry: var): string {
        return entry[4] && Habits.tone > 0 ? entry[4].replace(/\ue000/g, String.fromCodePoint(0x1f3fa + Habits.tone)) : entry[0];
    }
    function name(entry: var): string {
        return entry ? ((I18n.language === "de" && entry[3]) || entry[2]).split("|")[0] : "";
    }

    // The window below has the keyboard again a moment after this one is gone; caret.py waits for that.
    // Windows that do not take text this way get keys instead, but Chrome only shows a box for those.
    function pick(entry: var, copy: bool) {
        if (!entry) return;
        const text = toned(entry);
        Habits.use("emoji", entry[0]);
        Theme.closePopup();
        if (copy) Quickshell.clipboardText = text;
        else Quickshell.execDetached(["sh", "-c", "python3 \"$2\" --type \"$1\" || wtype \"$1\" 2>/dev/null || qs ipc call shell setClipboard \"$1\"", "_", text, Quickshell.shellPath("caret.py")]);
    }

    FileView {
        id: file
        path: Quickshell.shellPath("emoji/emoji.json")
        blockLoading: true
    }

    Rectangle {
        id: card
        width: win.columns * win.cell + 28
        height: content.implicitHeight + 24
        radius: Theme.radiusOuter
        color: Theme.surface
        border.width: 1
        border.color: Theme.containerHigh

        ColumnLayout {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 8

            TextField {
                id: search
                Layout.fillWidth: true
                Component.onCompleted: focusInput()
                onAccepted: win.pick(win.shown[win.at], false)
                onCancelled: Theme.closePopup()
                onKeyPressed: (e) => {
                    const step = ({ [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -win.columns, [Qt.Key_Down]: win.columns })[e.key];
                    const turn = e.key === Qt.Key_Tab ? 1 : e.key === Qt.Key_Backtab ? -1 : 0;
                    const groups = win.known.groups.length + 1;
                    if (step !== undefined) win.at = Math.max(0, Math.min(win.shown.length - 1, win.at + step));
                    else if (turn !== 0) win.group = (win.group + 1 + turn + groups) % groups - 1;
                    else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) win.pick(win.shown[win.at], true);
                    else return;
                    e.accepted = true;
                }
            }

            RowLayout {
                id: tabs
                Layout.fillWidth: true
                spacing: 0
                visible: win.wanted === ""
                Repeater {
                    model: [""].concat(win.known.groups)
                    delegate: Rectangle {
                        id: tab
                        required property string modelData
                        required property int index
                        readonly property bool on: win.group === index - 1
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 34
                        radius: 17
                        color: on ? Theme.secondaryContainer : tabMa.containsMouse ? Theme.containerHigh : "transparent"
                        Icon { visible: tab.index === 0; anchors.centerIn: parent; icon: "history"; size: 20; color: Theme.textDim }
                        EmojiText { anchors.centerIn: parent; text: tab.modelData; size: 17; opacity: tab.on ? 1 : 0.7 }
                        MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.group = tab.index - 1 }
                    }
                }
            }

            GridView {
                id: grid
                Layout.fillWidth: true
                Layout.preferredHeight: win.cell * 6 + (tabs.visible ? 0 : tabs.implicitHeight + content.spacing) // the window stays where it is
                cellWidth: win.cell
                cellHeight: win.cell
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.shown.length
                currentIndex: win.at
                highlightFollowsCurrentItem: false
                delegate: Rectangle {
                    id: tile
                    required property int index
                    readonly property var entry: win.shown[index]
                    width: win.cell
                    height: win.cell
                    radius: 14
                    color: index === win.at ? Theme.primaryContainer : "transparent"
                    EmojiText { anchors.centerIn: parent; text: tile.entry ? win.toned(tile.entry) : "" }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: win.at = tile.index
                        onClicked: (m) => win.pick(tile.entry, m.button === Qt.RightButton)
                    }
                }

                UiText {
                    anchors.centerIn: parent
                    visible: win.shown.length === 0
                    text: win.wanted !== "" ? I18n.tr("No matches") : I18n.tr("Emoji you use appear here")
                    muted: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                spacing: 4
                UiText { Layout.fillWidth: true; text: win.name(win.shown[win.at]); muted: true; size: 13 }
                Repeater {
                    model: ["#ffc83d", "#f7dece", "#f3d2a2", "#d5ab88", "#af7e57", "#7c533e"]
                    delegate: Rectangle {
                        id: tone
                        required property string modelData
                        required property int index
                        implicitWidth: 20
                        implicitHeight: 20
                        radius: 10
                        color: modelData
                        border.width: Habits.tone === index ? 3 : 0
                        border.color: Theme.primary
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Habits.change({ tone: tone.index }) }
                    }
                }
            }
        }
    }

    component EmojiText: Text {
        property int size: 24
        font.family: "emoji"
        font.pixelSize: size
        renderType: Text.NativeRendering
    }
}
