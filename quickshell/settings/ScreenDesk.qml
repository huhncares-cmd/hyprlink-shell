pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import "displays.js" as Places

// Drag the screens to where they stand on the desk, or click one for its options. Used by the Displays
// popup and by the settings; hyprland/displays.lua applies and remembers it.
ColumnLayout {
    id: root
    spacing: 10
    property bool showDesktops: false       // how many each screen has
    property var screens: []                // { name, label, x, y, w, h, pixels }
    property var names: []                  // changes only with the set of screens, so the tiles can glide
    property string picked: ""
    readonly property bool mirrored: Desk.screens.some(m => m.mirrorOf !== "none")
    readonly property var selected: screens.find(s => s.name === picked) ?? screens.find(s => s.name === Desk.primary) ?? screens[0] ?? null
    readonly property var all: Desk.screens
    onAllChanged: read()
    Component.onCompleted: read()

    function read() {
        const own = root.all.filter(m => m.mirrorOf === "none");
        root.screens = own.map(m => {
            const turned = m.transform % 2 === 1;
            return {
                name: m.name,
                label: Places.label(m),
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
        Desk.run("hyprlink_shell.displays.arrange({ " + places.join(", ") + " })");
    }

    // Numbers of a screen's desktops as "1 – 5"
    function range(name: string): string {
        const own = Desk.shared ? [] : Desk.desktopsOf(name);
        return own.length === 0 ? "" : own.length === 1 ? String(own[0]) : own[0] + " – " + own[own.length - 1];
    }

    Segmented {
        visible: root.all.length > 1
        options: [
            { label: I18n.tr("Extend"), value: false },
            { label: I18n.tr("Mirror"), value: true }
        ]
        current: root.mirrored
        onPicked: (v) => { if (v !== root.mirrored) Desk.run("hyprlink_shell.displays.toggle_mirror()"); }
    }

    Rectangle {
        id: desk
        // While a screen is dragged, the others already make room for it.
        property var preview: null
        property string dragged: ""
        readonly property var shown: preview ?? root.screens
        readonly property var slot: shown.find(s => s.name === dragged) ?? null
        readonly property var box: Places.bounds(shown)
        readonly property real zoom: 0.72 * Math.min(width / box.w, height / box.h)
        readonly property real startX: (width - box.w * zoom) / 2 - box.x * zoom
        readonly property real startY: (height - box.h * zoom) / 2 - box.y * zoom

        visible: root.all.length > 1 && !root.mirrored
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
                readonly property bool isSelected: root.selected !== null && root.selected.name === modelData
                readonly property color ink: held ? Theme.textOnPrimary : Theme.textOnSecondaryContainer

                objectName: "screen-" + modelData
                x: held ? held.x : desk.startX + info.x * desk.zoom + 2
                y: held ? held.y : desk.startY + info.y * desk.zoom + 2
                z: held ? 1 : 0
                width: info.w * zoom - 4
                height: info.h * zoom - 4
                radius: 16
                color: held ? Theme.primary : Theme.secondaryContainer
                border.width: isSelected && !held ? 2 : 0
                border.color: Theme.primary
                Behavior on x { enabled: tile.held === null; NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
                Behavior on y { enabled: tile.held === null; NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
                Behavior on color { ColorAnimation { duration: 120 } }

                Rectangle { anchors.fill: parent; radius: parent.radius; color: tile.ink; opacity: ma.containsMouse && !tile.held ? 0.08 : 0 }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: parent.width - 12
                    spacing: 0
                    UiText { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: tile.info.label; strong: true; color: tile.ink }
                    UiText {
                        Layout.fillWidth: true
                        visible: text !== "" && tile.width > 80 && tile.height > 44
                        horizontalAlignment: Text.AlignHCenter
                        text: tile.modelData === Desk.primary ? I18n.tr("Primary") : ""
                        small: true
                        color: tile.ink
                    }
                }

                MouseArea {
                    id: ma
                    property point grip
                    property var from: null     // scale of the desk when the drag began
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: tile.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor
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
                        desk.preview = Places.normalised(Places.settle(root.screens, tile.modelData,
                            (tile.held.x - 2 - from.x) / from.zoom, (tile.held.y - 2 - from.y) / from.zoom));
                    }
                    onReleased: {
                        root.picked = tile.modelData;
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

    Hint {
        readonly property string key: Desk.keyText("mirror")
        problem: Desk.problem !== ""
        text: problem ? Desk.problem
            : root.all.length < 2 ? I18n.tr("Connect a second screen to arrange them here.")
            : root.mirrored ? I18n.tr("All screens show the same picture.") + (key ? "\n" + I18n.tr("{keys} switches back.", { keys: key }) : "")
            : I18n.tr("Drag the screens to where they stand on your desk.") + (key ? "\n" + I18n.tr("{keys} switches between Extend and Mirror.", { keys: key }) : "")
    }

    Group {
        id: options
        readonly property string name: root.selected ? root.selected.name : ""
        readonly property var numbers: Desk.shared ? [] : Desk.desktopsOf(name)
        visible: root.selected !== null && !root.mirrored && (root.all.length > 1 || root.showDesktops)

        ListItem {
            interactive: false
            icon: "monitor"
            title: root.selected ? root.selected.label : ""
            subtitle: root.selected ? root.selected.pixels : ""
            UiText { visible: options.name === Desk.primary; Layout.rightMargin: 8; text: I18n.tr("Primary screen"); muted: true }
            Button {
                visible: options.name !== Desk.primary
                text: I18n.tr("Set as primary")
                implicitHeight: 34
                onClicked: Desk.run("hyprlink_shell.displays.set(" + JSON.stringify(options.name) + ", 'primary', true)")
            }
        }
        ListItem {
            visible: root.showDesktops && !Desk.shared
            interactive: false
            icon: "filter_none"
            title: I18n.tr("Desktops")
            subtitle: root.range(options.name)
            Stepper {
                value: options.numbers.length
                onMoved: (v) => Desk.run("hyprlink_shell.displays.set(" + JSON.stringify(options.name) + ", 'desktops', " + v + ")")
            }
        }
    }
}
