pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.ui
import "../settings.js" as Parts

// The parts of the bar as chips, in one lane for each side. Dragging a chip changes the bar at once.
Item {
    id: editor
    property string selected: ""
    property string held: ""
    property point pointer: Qt.point(0, 0)      // top left corner of the held chip
    property var preview: null                  // { bar, off } as they would be after letting go
    property var widths: ({})
    readonly property var shown: preview ?? { bar: Settings.values.bar, off: Settings.values.off }
    readonly property var plan: Parts.plan(shown.bar, shown.off, widths, width)

    implicitHeight: plan.height
    Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    Repeater {
        model: [
            { name: I18n.tr("Left"), hint: "" },
            { name: I18n.tr("Center"), hint: "" },
            { name: I18n.tr("Right"), hint: "" },
            { name: I18n.tr("More"), hint: Parts.inBar(editor.shown.bar).includes("more") ? "" : I18n.tr("Add More to the bar to open these") },
            { name: I18n.tr("Off"), hint: editor.shown.off.includes("settings") ? I18n.tr("Their shortcuts are off as well, only Settings keeps its own") : I18n.tr("Their shortcuts are off as well") }
        ]
        delegate: Rectangle {
            id: lane
            required property var modelData
            required property int index
            readonly property var place: editor.plan.lanes[index]
            y: place.y
            width: editor.width
            height: place.height
            radius: Theme.radiusGroup
            color: index === 4 ? Theme.containerLow : Theme.containerHigh
            Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            UiText { x: 16; y: 9; text: lane.modelData.name; size: 13; strong: true }
            UiText {
                anchors { right: parent.right; rightMargin: 16 }
                y: 10
                text: lane.modelData.hint
                small: true
                muted: true
            }
        }
    }

    Repeater {
        id: chips
        model: Parts.modules
        delegate: Rectangle {
            id: chip
            required property var modelData
            readonly property string part: modelData.id
            readonly property var place: editor.plan.chips[part] ?? null
            readonly property bool isHeld: editor.held === part
            readonly property bool isSelected: editor.selected === part
            readonly property bool isOff: !isHeld && !isSelected && place !== null && place.y > editor.plan.lanes[4].y
            readonly property color ink: isHeld ? Theme.textOnPrimary : isSelected ? Theme.textOnSecondaryContainer : isOff ? Theme.textDim : Theme.text

            objectName: "chip-" + part
            visible: place !== null
            x: isHeld ? editor.pointer.x : place ? place.x : 0
            y: isHeld ? editor.pointer.y : place ? place.y : 0
            z: isHeld ? 1 : 0
            width: implicitWidth
            height: Parts.lane.chip
            implicitWidth: row.implicitWidth + 26
            radius: height / 2
            color: isHeld ? Theme.primary : isSelected ? Theme.secondaryContainer : isOff ? Theme.containerHigh : Theme.containerHighest
            Behavior on x { enabled: !chip.isHeld; NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
            Behavior on y { enabled: !chip.isHeld; NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
            Behavior on color { ColorAnimation { duration: 120 } }
            onImplicitWidthChanged: measure()
            Component.onCompleted: measure()

            function measure() {
                if (editor.widths[part] === implicitWidth) return;
                const next = Object.assign({}, editor.widths);
                next[part] = implicitWidth;
                editor.widths = next;
            }

            Rectangle { anchors.fill: parent; radius: parent.radius; color: chip.ink; opacity: area.over === chip.part && !chip.isHeld ? 0.08 : 0 }
            Row {
                id: row
                anchors.centerIn: parent
                spacing: 6
                Icon { icon: chip.modelData.icon; size: 18; color: chip.isHeld || chip.isSelected ? chip.ink : Theme.textDim; anchors.verticalCenter: parent.verticalCenter }
                UiText { text: I18n.tr(chip.modelData.name); size: 13; strong: true; color: chip.ink; anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }

    // One area for all chips: a chip changes its place while it is dragged.
    MouseArea {
        id: area
        property string over: ""
        property point start
        property point grip
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: editor.held !== "" ? Qt.ClosedHandCursor : over !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor

        function chipAt(x: real, y: real): string {
            for (const id in editor.plan.chips) {
                const c = editor.plan.chips[id];
                if (x >= c.x && x < c.x + c.w && y >= c.y && y < c.y + Parts.lane.chip) return id;
            }
            return "";
        }

        onExited: over = ""
        onPressed: (m) => {
            over = chipAt(m.x, m.y);
            start = Qt.point(m.x, m.y);
            if (over !== "") grip = Qt.point(m.x - editor.plan.chips[over].x, m.y - editor.plan.chips[over].y);
        }
        onPositionChanged: (m) => {
            if (!pressed) {
                over = chipAt(m.x, m.y);
                return;
            }
            if (over === "" || (editor.held === "" && Math.hypot(m.x - start.x, m.y - start.y) < 6)) return;
            const w = editor.widths[over];
            editor.pointer = Qt.point(Math.max(0, Math.min(editor.width - w, m.x - grip.x)),
                                      Math.max(0, Math.min(editor.height - Parts.lane.chip, m.y - grip.y)));
            editor.held = over;
            const now = Settings.values;
            const to = Parts.target(now.bar, now.off, editor.widths, editor.width, over, editor.pointer.x, editor.pointer.y + Parts.lane.chip / 2, m.x);
            const next = Parts.moved(now.bar, now.off, over, to.zone, to.before);
            if (JSON.stringify(next) !== JSON.stringify(editor.shown)) editor.preview = next;
        }
        onReleased: {
            if (editor.held === "") {
                if (over !== "") editor.selected = editor.selected === over ? "" : over;
                return;
            }
            if (editor.preview) Settings.change(editor.preview);
            letGo();
        }
        onCanceled: letGo()

        function letGo() {
            editor.held = "";
            editor.preview = null;
        }
    }
}
