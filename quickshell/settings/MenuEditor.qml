pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import qs.popups
import "../settings.js" as Parts

// A menu as it opens from the bar. Nothing in it reacts here: a click on a round button hides it, a
// drag moves the section, and the controls of each section are next to it.
Item {
    id: editor
    property string menu: ""
    readonly property var info: Parts.menus.find(m => m.id === menu)
    readonly property var order: Settings.values.menus[menu]
    // The MenuSections of the loaded menu, by name
    readonly property var sections: {
        const out = {};
        if (view.item) for (const child of view.item.children) if (child.menu === editor.menu && child.available) out[child.name] = child;
        return out;
    }
    property string held: ""

    implicitHeight: card.height

    Rectangle {
        id: card
        width: ({ calendar: 440 })[editor.menu] ?? 388
        height: view.height + 28
        radius: Theme.radiusOuter
        color: Theme.surface
        border.width: 1
        border.color: Theme.containerHighest

        Loader {
            id: view
            x: 14
            y: 14
            width: parent.width - 28
            sourceComponent: ({ power: systemMenu, calendar: calendarMenu, audio: soundMenu })[editor.menu] ?? null
        }
    }

    Repeater {
        model: editor.info.sections
        delegate: Item {
            id: entry
            required property var modelData
            readonly property string name: modelData.id
            readonly property var section: editor.sections[name] ?? null
            readonly property int at: editor.order.indexOf(name)
            readonly property bool empty: section !== null && section.implicitHeight < 10

            visible: section !== null
            y: section ? view.y + section.y : 0
            width: editor.width
            height: section ? section.height : 0

            Rectangle {
                x: 6
                y: -6
                width: card.width - 12
                height: parent.height + 12
                radius: Theme.radiusGroup
                color: Theme.primary
                opacity: editor.held === entry.name ? 0.16 : editor.held === "" && area.over === entry.name ? 0.07 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
            UiText {
                visible: entry.empty
                anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter }
                text: I18n.tr(entry.modelData.name)
                muted: true
                opacity: entry.section && entry.section.chosen ? 1 : 0.4
            }
            RowLayout {
                x: card.width + 10
                height: Math.min(parent.height, 40)
                spacing: 2
                IconButton { icon: "arrow_upward"; size: 32; enabled: entry.at > 0; onClicked: Settings.moveSection(editor.menu, entry.name, -1) }
                IconButton { icon: "arrow_downward"; size: 32; enabled: entry.at < editor.order.length - 1; onClicked: Settings.moveSection(editor.menu, entry.name, 1) }
                Toggle {
                    objectName: "show-" + entry.name
                    checked: entry.section !== null && entry.section.chosen
                    onToggled: (v) => Settings.setShows(editor.menu, entry.name, v)
                }
            }
        }
    }

    MouseArea {
        id: area
        property string over: ""
        property point start
        property bool onButton: false
        width: card.width
        height: card.height
        hoverEnabled: true
        preventStealing: true
        cursorShape: editor.held !== "" ? Qt.ClosedHandCursor : onButton ? Qt.PointingHandCursor : over !== "" ? Qt.OpenHandCursor : Qt.ArrowCursor

        function sectionAt(y: real): string {
            for (const name in editor.sections) {
                const s = editor.sections[name];
                if (y >= view.y + s.y - 5 && y < view.y + s.y + s.height + 5) return name;
            }
            return "";
        }
        function buttonAt(x: real, y: real): var {
            const find = item => {
                for (const child of item.children) {
                    if (!child.visible) continue;
                    const p = child.mapFromItem(area, x, y);
                    if (p.x < 0 || p.y < 0 || p.x >= child.width || p.y >= child.height) continue;
                    if (child.part && child.editing) return child;
                    const inside = find(child);
                    if (inside) return inside;
                }
                return null;
            };
            const section = editor.sections[sectionAt(y)];
            return section ? find(section) : null;
        }

        onExited: if (!pressed) over = ""
        onPressed: (m) => start = Qt.point(m.x, m.y)
        onPositionChanged: (m) => {
            if (!pressed) {
                over = sectionAt(m.y);
                onButton = buttonAt(m.x, m.y) !== null;
                return;
            }
            if (editor.held === "") {
                if (Math.abs(m.y - start.y) < 6) return;
                editor.held = sectionAt(start.y);
            }
            const own = editor.sections[editor.held];
            if (!own) return;
            // It changes places once the pointer has left it by as much as the other one is tall, so
            // the two never swap back and forth under a resting pointer.
            const y = m.y - view.y, there = editor.order.filter(n => editor.sections[n]);
            const next = editor.sections[there[there.indexOf(editor.held) + 1]], before = editor.sections[there[there.indexOf(editor.held) - 1]];
            if (next && y > own.y + Math.max(own.height, next.height)) move(next.name);
            else if (before && y < own.y + own.height - Math.max(own.height, before.height)) move(before.name);
        }
        onReleased: (m) => {
            const button = editor.held === "" ? buttonAt(m.x, m.y) : null;
            if (button && Math.hypot(m.x - start.x, m.y - start.y) < 6) Settings.setShows(editor.menu, button.part, !button.chosen);
            editor.held = "";
        }
        onCanceled: editor.held = ""

        function move(other: string) {
            Settings.moveSection(editor.menu, editor.held, editor.order.indexOf(other) - editor.order.indexOf(editor.held));
        }
    }

    Component { id: systemMenu; SystemPopup {} }
    Component { id: calendarMenu; CalendarPopup {} }
    Component { id: soundMenu; AudioPopup {} }
}
