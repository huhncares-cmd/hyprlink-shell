pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.ui
import "displays.js" as Desk

// Drag the screens to where they stand on the desk. hypr/displays.lua applies and remembers it.
ColumnLayout {
    id: root
    spacing: 10
    readonly property bool wantsKeyboard: false
    property var screens: []        // { name, label, x, y, w, h, pixels }
    property var names: []          // changes only with the set of screens, so the tiles can glide
    property bool mirrored: false
    property int connected: 0
    property string problem: ""

    Component.onCompleted: query.exec(Theme.displaysCommand)

    function read(data: var) {
        const all = Theme.list(data).filter(m => !m.disabled && m.name !== "FALLBACK");
        const own = all.filter(m => m.mirrorOf === "none");
        root.connected = all.length;
        root.mirrored = own.length < all.length;
        root.screens = own.map(m => {
            const turned = m.transform % 2 === 1;
            return {
                name: m.name,
                label: Desk.label(m),
                pixels: m.width + " × " + m.height,
                x: m.x,
                y: m.y,
                w: Math.round((turned ? m.height : m.width) / m.scale),
                h: Math.round((turned ? m.width : m.height) / m.scale)
            };
        });
        const names = own.map(m => m.name).sort();
        if (names.join() !== root.names.join()) root.names = names;
    }

    function arrange(next: var) {
        if (!next.some((s, i) => s.x !== root.screens[i].x || s.y !== root.screens[i].y)) return;
        root.screens = next;
        const places = next.map(s => "[" + JSON.stringify(s.name) + "] = { x = " + s.x + ", y = " + s.y + " }");
        root.evaluate("displays.arrange({ " + places.join(", ") + " })");
    }

    function evaluate(lua: string) {
        apply.command = ["hyprctl", "eval", lua];
        apply.running = true;
    }

    JsonCommand { id: query; onResult: (data) => root.read(data) }
    Process {
        id: apply
        stdout: StdioCollector {
            onStreamFinished: {
                root.problem = text.trim() === "ok" ? "" : "Hyprland could not change this: " + text.trim();
                refresh.restart();
            }
        }
    }
    Timer { id: refresh; interval: 500; onTriggered: query.exec(Theme.displaysCommand) }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name.startsWith("monitor") || event.name === "configreloaded") refresh.restart();
        }
    }

    Title { title: "Displays" }

    Segmented {
        visible: root.connected > 1
        options: [
            { label: "Extend", value: false },
            { label: "Mirror", value: true }
        ]
        current: root.mirrored
        onPicked: (v) => { if (v !== root.mirrored) root.evaluate("displays.toggle_mirror()"); }
    }

    Rectangle {
        id: desk
        // While a screen is dragged, the others already make room for it.
        property var preview: null
        property string dragged: ""
        readonly property var shown: preview ?? root.screens
        readonly property var slot: shown.find(s => s.name === dragged) ?? null
        readonly property var box: Desk.bounds(shown)
        readonly property real zoom: 0.72 * Math.min(width / box.w, height / box.h)
        readonly property real startX: (width - box.w * zoom) / 2 - box.x * zoom
        readonly property real startY: (height - box.h * zoom) / 2 - box.y * zoom

        visible: root.connected > 1 && !root.mirrored
        Layout.fillWidth: true
        implicitHeight: 210
        radius: Theme.radiusGroup
        color: Theme.containerHigh

        Rectangle {
            visible: desk.slot !== null
            x: desk.slot ? desk.startX + desk.slot.x * desk.zoom + 2 : 0
            y: desk.slot ? desk.startY + desk.slot.y * desk.zoom + 2 : 0
            width: desk.slot ? desk.slot.w * desk.zoom - 4 : 0
            height: desk.slot ? desk.slot.h * desk.zoom - 4 : 0
            radius: 16
            color: Theme.alpha(Theme.primary, 0.16)
            border.width: 2
            border.color: Theme.primary
        }

        Repeater {
            model: root.names
            delegate: Rectangle {
                id: tile
                required property string modelData
                readonly property var info: desk.shown.find(s => s.name === modelData) ?? { label: "", pixels: "", x: 0, y: 0, w: 1, h: 1 }
                property var held: null     // place on the desk while it is dragged
                readonly property real zoom: held ? ma.from.zoom : desk.zoom
                readonly property color ink: held ? Theme.textOnPrimary : Theme.textOnSecondaryContainer

                objectName: "screen-" + modelData
                x: held ? held.x : desk.startX + info.x * desk.zoom + 2
                y: held ? held.y : desk.startY + info.y * desk.zoom + 2
                z: held ? 1 : 0
                width: info.w * zoom - 4
                height: info.h * zoom - 4
                radius: 16
                color: held ? Theme.primary : Theme.secondaryContainer
                Behavior on x { enabled: tile.held === null; NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
                Behavior on y { enabled: tile.held === null; NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle { anchors.fill: parent; radius: parent.radius; color: tile.ink; opacity: ma.containsMouse && !tile.held ? 0.08 : 0 }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 12
                    spacing: 0
                    UiText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: tile.info.label; strong: true; color: tile.ink }
                    UiText { Layout.fillWidth: true; visible: tile.width > 90 && tile.height > 44; horizontalAlignment: Text.AlignHCenter; text: tile.info.pixels; small: true; color: tile.ink }
                }

                MouseArea {
                    id: ma
                    property point grip
                    property var from: null     // scale of the desk when the drag began
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: (m) => {
                        grip = Qt.point(m.x, m.y);
                        from = { zoom: desk.zoom, x: desk.startX, y: desk.startY };
                    }
                    onPositionChanged: (m) => {
                        if (!pressed || (!tile.held && Math.hypot(m.x - grip.x, m.y - grip.y) < 6)) return;
                        const p = mapToItem(desk, m.x, m.y);
                        tile.held = Qt.point(Math.max(0, Math.min(desk.width - tile.width, p.x - grip.x)),
                                             Math.max(0, Math.min(desk.height - tile.height, p.y - grip.y)));
                        desk.dragged = tile.modelData;
                        desk.preview = Desk.normalised(Desk.settle(root.screens, tile.modelData,
                            (tile.held.x - 2 - from.x) / from.zoom, (tile.held.y - 2 - from.y) / from.zoom));
                    }
                    onReleased: {
                        if (desk.preview) root.arrange(desk.preview);
                        letGo();
                    }
                    onCanceled: letGo()

                    function letGo() {
                        tile.held = null;
                        desk.preview = null;
                        desk.dragged = "";
                    }
                }
            }
        }
    }

    UiText {
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        Layout.bottomMargin: 4
        muted: true
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        text: root.problem !== "" ? root.problem
            : root.connected < 2 ? "Connect a second screen to arrange them here."
            : root.mirrored ? "All screens show the same picture.\nSuper + Shift + P switches back."
            : "Drag the screens to where they stand on your desk.\nSuper + Shift + P switches between Extend and Mirror."
        color: root.problem !== "" ? Theme.error : Theme.textDim
    }
}
