pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Month view with events from all calendar accounts (calendar-agent.py).
GridLayout {
    id: root
    columns: 1
    rowSpacing: 10

    property string panel: ""   // "", "event", "accounts"
    readonly property bool wantsKeyboard: panel !== ""
    property int year: new Date().getFullYear()
    property int month: new Date().getMonth()
    property string today: iso(new Date())
    property string selected: ""
    property string filter: ""
    property var info: ({ accounts: [], events: [], day_dots: {}, errors: [] })
    readonly property string day: selected || today
    readonly property string dayName: I18n.date(new Date(day + "T12:00:00"), "dddd, MMM d")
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

    // ---- month -------------------------------------------------------------------
    MenuSection {
        menu: "calendar"
        name: "month"

        Title {
            title: I18n.locale.standaloneMonthName(root.month) + " " + root.year
            IconButton { icon: "chevron_left"; onClicked: root.shiftMonth(-1) }
            IconButton {
                icon: "today"
                onClicked: {
                    const now = new Date();
                    root.year = now.getFullYear();
                    root.month = now.getMonth();
                    root.selected = "";
                }
            }
            IconButton { icon: "chevron_right"; onClicked: root.shiftMonth(1) }
        }

        // ---- month grid -----------------------------------------------------------
        GridLayout {
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 2
            rowSpacing: 2

            Repeater {
                model: [1, 2, 3, 4, 5, 6, 0]
                delegate: UiText {
                    required property int modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.locale.standaloneDayName(modelData, Locale.ShortFormat)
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
                // Filled = selected day, tonal = today.
                delegate: Item {
                    id: cell
                    required property var modelData
                    readonly property bool isToday: modelData.date === root.today
                    readonly property bool isSelected: modelData.date === root.day
                    readonly property var dots: (root.info.day_dots || {})[modelData.date] || []
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 40

                    Rectangle {
                        anchors.centerIn: parent
                        width: 48
                        height: 40
                        radius: 20
                        color: cell.isSelected ? Theme.primary : cell.isToday ? Theme.secondaryContainer
                             : cellMa.containsMouse ? Theme.containerHigh : "transparent"
                    }
                    UiText {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: cell.dots.length > 0 ? 7 : 11 }
                        text: cell.modelData.day
                        strong: cell.isToday || cell.isSelected
                        color: cell.isSelected ? Theme.textOnPrimary : cell.modelData.inMonth ? Theme.text : Theme.outline
                    }
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 7 }
                        spacing: 3
                        Repeater {
                            model: cell.dots.slice(0, 4)
                            delegate: Rectangle {
                                required property string modelData
                                width: 5; height: 5; radius: 2.5
                                color: cell.isSelected ? Theme.textOnPrimary : modelData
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

        // ---- account filter -------------------------------------------------------
        Flow {
            Layout.fillWidth: true
            spacing: 6
            visible: (root.info.accounts || []).length > 1
            Repeater {
                model: [{ id: "", label: I18n.tr("All"), enabled: true }].concat(root.info.accounts || [])
                delegate: OptionChip {
                    required property var modelData
                    label: modelData.label
                    dot: modelData.color || "transparent"
                    on: root.filter === modelData.id
                    faded: !modelData.enabled
                    onToggled: root.filter = on ? "" : modelData.id
                    onRightClicked: if (modelData.id) root.run(["--cycle-color", modelData.id])
                }
            }
        }

        UiText {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            visible: (root.info.errors || []).length > 0
            text: (root.info.errors || []).join("\n")
            color: Theme.error
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
    }

    // ---- events of the chosen day ----------------------------------------------
    MenuSection {
        menu: "calendar"
        name: "events"

        Heading {
            title: root.day === root.today ? (root.dayEvents.length === 0 ? I18n.tr("Nothing planned today") : I18n.tr("Today"))
                : root.dayEvents.length === 0 ? I18n.tr("Nothing planned on {day}", { day: root.dayName }) : root.dayName
            IconButton { icon: "add"; size: 32; active: root.panel === "event"; onClicked: root.panel = root.panel === "event" ? "" : "event" }
            IconButton { icon: cal.running ? "hourglass_empty" : "sync"; size: 32; onClicked: root.run(["--sync"]) }
            IconButton { icon: "settings"; size: 32; active: root.panel === "accounts"; onClicked: root.panel = root.panel === "accounts" ? "" : "accounts" }
        }

        // ---- new event ------------------------------------------------------------
        Group {
            visible: root.panel === "event"
            GroupBox {
                spacing: 8
                UiText { text: I18n.tr("New event on {day}", { day: root.dayName }); strong: true }
                TextField { id: evTitle; Layout.fillWidth: true; placeholder: I18n.tr("Title") }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    TextField { id: evStart; Layout.preferredWidth: 96; placeholder: "14:00" }
                    TextField { id: evEnd; Layout.preferredWidth: 96; placeholder: "15:00" }
                    Item { Layout.fillWidth: true }
                    Button {
                        text: I18n.tr("Save")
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
        }

        // ---- accounts -------------------------------------------------------------
        Group {
            visible: root.panel === "accounts"

            Repeater {
                model: root.info.accounts || []
                delegate: ListItem {
                    id: acc
                    required property var modelData
                    interactive: false
                    title: modelData.label
                    subtitle: modelData.source_hint || modelData.type
                    Rectangle {
                        implicitWidth: 22; implicitHeight: 22; radius: 11
                        color: acc.modelData.color
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.run(["--cycle-color", acc.modelData.id]) }
                    }
                    Toggle { checked: acc.modelData.enabled; onToggled: root.run(["--toggle-account", acc.modelData.id]) }
                    IconButton {
                        visible: acc.modelData.type !== "local"
                        icon: "delete_outline"; size: 32; danger: true
                        onClicked: root.run(["--remove-account", acc.modelData.id])
                    }
                }
            }

            GroupBox {
                spacing: 8
                UiText { text: I18n.tr("Add a calendar by its iCal address"); strong: true }
                UiText {
                    Layout.fillWidth: true
                    text: I18n.tr("Google: Settings, Integrate calendar, Secret address in iCal format.")
                    muted: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    TextField { id: icalLabel; Layout.preferredWidth: 110; placeholder: I18n.tr("Name") }
                    TextField { id: icalUrl; Layout.fillWidth: true; placeholder: "https://…/basic.ics"; mono: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Button {
                        text: I18n.tr("Add")
                        primary: true
                        enabled: icalUrl.text.trim().length > 0
                        onClicked: {
                            root.run(["--add-ical", "-"], { HYPRLINK_PAYLOAD: JSON.stringify({ label: icalLabel.text.trim(), url: icalUrl.text.trim() }) });
                            icalLabel.text = icalUrl.text = "";
                        }
                    }
                    Button { text: I18n.tr("Google settings"); onClicked: Quickshell.execDetached(["xdg-open", "https://calendar.google.com/calendar/r/settings"]) }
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
                    spacing: 6
                    TextField { id: oauthId; Layout.fillWidth: true; placeholder: I18n.tr("OAuth client ID"); mono: true; text: root.info.oauth_client_id || "" }
                    TextField { id: oauthSecret; Layout.preferredWidth: 110; placeholder: I18n.tr("Secret"); password: true }
                    Button {
                        text: I18n.tr("Sign in")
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
                UiText { visible: !!root.info.synced_at; text: I18n.tr("Last synced {time}", { time: root.info.synced_at }); muted: true; small: true }
            }
        }

        Group {
            visible: root.dayEvents.length > 0
            Repeater {
                model: root.dayEvents
                delegate: ListItem {
                    id: ev
                    required property var modelData
                    interactive: false
                    dot: modelData.color || Theme.primary
                    title: modelData.title === "(No title)" ? I18n.tr("(No title)") : modelData.title
                    subtitle: [modelData.time_label === "All Day" ? I18n.tr("All day") : modelData.time_label, modelData.account_label, modelData.location].filter(t => t).join(", ")
                    IconButton {
                        visible: /^https?:\/\//i.test(String(ev.modelData.url || ""))
                        icon: "open_in_new"
                        size: 32
                        onClicked: {
                            const u = String(ev.modelData.url || "");
                            if (/^https?:\/\//i.test(u)) Quickshell.execDetached(["xdg-open", u]);
                        }
                    }
                    IconButton {
                        visible: ev.modelData.account_type === "local" && (ev.modelData.uid || "").startsWith("qs-local-")
                        icon: "delete_outline"
                        size: 32
                        danger: true
                        onClicked: root.run(["--delete-event", ev.modelData.uid])
                    }
                }
            }
        }
    }

    // ---- notifications --------------------------------------------------------
    MenuSection {
        menu: "calendar"
        name: "notifications"
        available: Settings.on("notifications")
        NotificationsPopup {
            Layout.fillWidth: true
            maxListHeight: Settings.shows("calendar", "month") ? 240 : 480
        }
    }
}
