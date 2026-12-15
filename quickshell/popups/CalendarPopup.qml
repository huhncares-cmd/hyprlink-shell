pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Month view with events from all calendar accounts (calendar-agent.py).
ColumnLayout {
    id: root
    spacing: 10

    property string panel: ""   // "", "event", "accounts"
    readonly property bool wantsKeyboard: panel !== ""
    property int year: new Date().getFullYear()
    property int month: new Date().getMonth()
    property string today: iso(new Date())
    property string selected: ""
    property string filter: ""
    property var info: ({ accounts: [], events: [], day_dots: {}, errors: [] })
    readonly property string day: selected || today
    readonly property var dayEvents: (info.events || []).filter(e => e.date === day && (!filter || e.account_id === filter))

    function iso(d: var): string {
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
    }
    function run(args: var, extraEnv: var) {
        cal.exec(["python3", Theme.script("calendar-agent.py")].concat(args), extraEnv);
    }
    function shiftMonth(delta: int) {
        const d = new Date(year, month + delta, 1);
        year = d.getFullYear();
        month = d.getMonth();
    }

    JsonCommand {
        id: cal
        onResult: (d) => {
            root.info = d;
            if (d.today) root.today = d.today;
        }
    }
    Component.onCompleted: run(["--status"])

    // ---- header ---------------------------------------------------------------
    SectionHeader {
        Layout.fillWidth: true
        title: Qt.locale("en_US").standaloneMonthName(root.month) + " " + root.year
        IconButton { icon: "󰅁"; onClicked: root.shiftMonth(-1) }
        Button {
            text: "Today"
            implicitHeight: 26
            onClicked: {
                const now = new Date();
                root.year = now.getFullYear();
                root.month = now.getMonth();
                root.selected = "";
            }
        }
        IconButton { icon: "󰅂"; onClicked: root.shiftMonth(1) }
        IconButton { icon: "󰐕"; active: root.panel === "event"; onClicked: root.panel = root.panel === "event" ? "" : "event" }
        IconButton { icon: "󰒓"; active: root.panel === "accounts"; onClicked: root.panel = root.panel === "accounts" ? "" : "accounts" }
        IconButton { icon: cal.running ? "󰔟" : "󰑐"; onClicked: root.run(["--sync"]) }
    }

    // ---- account filter -------------------------------------------------------
    Flow {
        Layout.fillWidth: true
        spacing: 4
        visible: (root.info.accounts || []).length > 1
        Repeater {
            model: [{ id: "", label: "All", color: Theme.textMuted, enabled: true }].concat(root.info.accounts || [])
            delegate: Rectangle {
                id: chip
                required property var modelData
                readonly property bool active: root.filter === modelData.id
                implicitHeight: 24
                implicitWidth: chipRow.implicitWidth + 16
                radius: 12
                color: active ? Theme.bgElevated : (chipMa.containsMouse ? Theme.bgSurface : "transparent")
                opacity: modelData.enabled ? 1 : 0.45
                RowLayout {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle { visible: chip.modelData.id !== ""; width: 7; height: 7; radius: 4; color: chip.modelData.color }
                    UiText { text: chip.modelData.label; small: true; color: chip.active ? Theme.textPrimary : Theme.textSecondary }
                }
                MouseArea {
                    id: chipMa
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (m) => {
                        if (m.button === Qt.RightButton && chip.modelData.id) root.run(["--cycle-color", chip.modelData.id]);
                        else root.filter = chip.active ? "" : chip.modelData.id;
                    }
                }
            }
        }
    }

    // ---- new event ------------------------------------------------------------
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.panel === "event"
        spacing: 6
        UiText { text: "New event on " + root.day; muted: true }
        TextField { id: evTitle; Layout.fillWidth: true; placeholder: "Title" }
        RowLayout {
            Layout.fillWidth: true
            TextField { id: evStart; Layout.preferredWidth: 80; placeholder: "14:00"; mono: true }
            TextField { id: evEnd; Layout.preferredWidth: 80; placeholder: "15:00"; mono: true }
            Item { Layout.fillWidth: true }
            Button {
                text: "Save"
                primary: true
                enabled: evTitle.text.trim().length > 0
                onClicked: {
                    root.run(["--add-event", JSON.stringify({ title: evTitle.text.trim(), date: root.day, start: evStart.text.trim(), end: evEnd.text.trim() })]);
                    evTitle.text = evStart.text = evEnd.text = "";
                    root.panel = "";
                }
            }
        }
    }

    // ---- accounts -------------------------------------------------------------
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.panel === "accounts"
        spacing: 6

        Repeater {
            model: root.info.accounts || []
            delegate: ListItem {
                id: acc
                required property var modelData
                Layout.fillWidth: true
                interactive: false
                title: modelData.label
                subtitle: modelData.source_hint || modelData.type
                Rectangle {
                    width: 12; height: 12; radius: 6
                    color: acc.modelData.color
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.run(["--cycle-color", acc.modelData.id]) }
                }
                Toggle { checked: acc.modelData.enabled; onToggled: root.run(["--toggle-account", acc.modelData.id]) }
                IconButton {
                    visible: acc.modelData.type !== "local"
                    icon: "󰆴"; size: 26; iconSize: 12; danger: true
                    onClicked: root.run(["--remove-account", acc.modelData.id])
                }
            }
        }

        UiText {
            Layout.fillWidth: true
            text: "Google Calendar secret iCal address (Settings → Integrate calendar):"
            muted: true
            small: true
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
        RowLayout {
            Layout.fillWidth: true
            TextField { id: icalLabel; Layout.preferredWidth: 100; placeholder: "Name" }
            TextField { id: icalUrl; Layout.fillWidth: true; placeholder: "https://calendar.google.com/…/basic.ics"; mono: true }
        }
        RowLayout {
            Layout.fillWidth: true
            Button {
                text: "Add iCal"
                primary: true
                enabled: icalUrl.text.trim().length > 0
                onClicked: {
                    root.run(["--add-ical", "-"], { HYPRLINK_PAYLOAD: JSON.stringify({ label: icalLabel.text.trim(), url: icalUrl.text.trim() }) });
                    icalLabel.text = icalUrl.text = "";
                }
            }
            Button { text: "Google Settings"; onClicked: Quickshell.execDetached(["xdg-open", "https://calendar.google.com/calendar/r/settings"]) }
            Item { Layout.fillWidth: true }
            Button {
                text: "OAuth"
                onClicked: root.info.has_oauth_client ? root.run(["--oauth-login"]) : (oauthBox.visible = !oauthBox.visible)
            }
        }
        RowLayout {
            id: oauthBox
            Layout.fillWidth: true
            visible: false
            TextField { id: oauthId; Layout.fillWidth: true; placeholder: "OAuth Client ID"; mono: true; text: root.info.oauth_client_id || "" }
            TextField { id: oauthSecret; Layout.preferredWidth: 110; placeholder: "Secret"; password: true }
            Button {
                text: "Sign in"
                primary: true
                onClicked: {
                    root.run(
                        ["--save-oauth-client", "-", "--oauth-login"],
                        { HYPRLINK_PAYLOAD: JSON.stringify({ client_id: oauthId.text.trim(), client_secret: oauthSecret.text.trim() }) }
                    );
                    oauthSecret.text = "";
                    oauthBox.visible = false;
                }
            }
        }
        Divider {}
    }

    // ---- month grid -----------------------------------------------------------
    GridLayout {
        Layout.fillWidth: true
        columns: 7
        columnSpacing: 2
        rowSpacing: 2

        Repeater {
            model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
            delegate: UiText {
                required property string modelData
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                muted: true
                small: true
            }
        }

        Repeater {
            model: {
                const first = new Date(root.year, root.month, 1);
                const offset = (first.getDay() + 6) % 7;
                const cells = [];
                for (let i = 0; i < 42; i++) {
                    const d = new Date(root.year, root.month, 1 - offset + i);
                    cells.push({ day: d.getDate(), date: root.iso(d), inMonth: d.getMonth() === root.month });
                }
                return cells;
            }
            delegate: Rectangle {
                id: cell
                required property var modelData
                readonly property bool isToday: modelData.date === root.today
                readonly property bool isSelected: modelData.date === root.day
                readonly property var dots: (root.info.day_dots || {})[modelData.date] || []
                Layout.fillWidth: true
                implicitHeight: 34
                radius: Theme.radiusSmall
                color: isSelected ? Theme.accent : (cellMa.containsMouse ? Theme.bgSurface : "transparent")

                UiText {
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 5 }
                    text: cell.modelData.day
                    mono: true
                    strong: cell.isToday || cell.isSelected
                    color: cell.isSelected ? Theme.bgBase : cell.isToday ? Theme.accent : cell.modelData.inMonth ? Theme.textPrimary : Theme.textMuted
                }
                Row {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 4 }
                    spacing: 3
                    Repeater {
                        model: cell.dots.slice(0, 4)
                        delegate: Rectangle {
                            required property string modelData
                            width: 4; height: 4; radius: 2
                            color: cell.isSelected ? Theme.bgBase : modelData
                        }
                    }
                }
                MouseArea {
                    id: cellMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selected = cell.isSelected && root.selected ? "" : cell.modelData.date
                }
            }
        }
    }

    UiText {
        Layout.fillWidth: true
        visible: (root.info.errors || []).length > 0
        text: (root.info.errors || []).join("\n")
        color: Theme.danger
        small: true
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
    }

    // ---- agenda ---------------------------------------------------------------
    RowLayout {
        Layout.fillWidth: true
        UiText {
            Layout.fillWidth: true
            text: root.day === root.today ? "Today" : Qt.locale("en_US").toString(new Date(root.day + "T12:00:00"), "dddd, MMM d")
            strong: true
        }
        UiText { visible: !!root.info.synced_at; text: "Synced " + root.info.synced_at; muted: true; small: true }
    }

    UiText {
        visible: root.dayEvents.length === 0
        text: "No events"
        muted: true
    }

    Repeater {
        model: root.dayEvents
        delegate: RowLayout {
            id: ev
            required property var modelData
            Layout.fillWidth: true
            spacing: 10

            Rectangle { Layout.fillHeight: true; implicitWidth: 3; radius: 2; color: ev.modelData.color || Theme.accent }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                UiText { Layout.fillWidth: true; text: ev.modelData.title; strong: true }
                UiText {
                    Layout.fillWidth: true
                    text: ev.modelData.time_label + " · " + ev.modelData.account_label + (ev.modelData.location ? " · " + ev.modelData.location : "")
                    muted: true
                    small: true
                }
            }
            IconButton {
                visible: /^https?:\/\//i.test(String(ev.modelData.url || ""))
                icon: "󰖟"
                onClicked: {
                    const u = String(ev.modelData.url || "");
                    if (/^https?:\/\//i.test(u)) Quickshell.execDetached(["xdg-open", u]);
                }
            }
            IconButton {
                visible: ev.modelData.account_type === "local" && (ev.modelData.uid || "").startsWith("qs-local-")
                icon: "󰆴"
                danger: true
                onClicked: root.run(["--delete-event", ev.modelData.uid])
            }
        }
    }

    Divider { Layout.topMargin: 4 }

    // ---- notifications --------------------------------------------------------
    NotificationsPopup {
        Layout.fillWidth: true
        maxListHeight: 240
    }
}
