pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui
import "../settings.js" as Parts

// What is in the bar and where.
ColumnLayout {
    id: root
    spacing: 10
    readonly property var part: Parts.find(editor.selected)
    readonly property string zone: part === null ? "" : Parts.zoneOf(Settings.values.bar, Settings.values.off, part.id)

    Hint { text: I18n.tr("Drag the parts to where you want them. Click one for its options.") }

    BarEditor { id: editor; Layout.fillWidth: true }

    Group {
        visible: root.part !== null
        ListItem {
            interactive: false
            icon: root.part?.icon ?? ""
            title: I18n.tr(root.part?.name ?? "")
            Segmented {
                Layout.fillWidth: false
                Layout.preferredWidth: options.length * 74
                segmentHeight: 34
                base: Theme.containerHighest
                options: [{ label: I18n.tr("Bar"), value: "bar" }]
                    .concat(root.part !== null && Parts.fitsMore(root.part.id) ? [{ label: I18n.tr("More"), value: "more" }] : [], [{ label: I18n.tr("Off"), value: "off" }])
                current: Parts.zones.includes(root.zone) ? "bar" : root.zone
                onPicked: (v) => {
                    if (v !== current) Settings.change(Parts.moved(Settings.values.bar, Settings.values.off, root.part.id, v === "bar" ? "right" : v, ""));
                }
            }
        }
        ListItem {
            visible: !!root.part?.text
            title: I18n.tr(root.part?.text ?? "")
            onClicked: Settings.setShowsText(root.part.id, !Settings.showsText(root.part.id))
            Toggle {
                checked: root.part !== null && Settings.showsText(root.part.id)
                onToggled: (v) => Settings.setShowsText(root.part.id, v)
            }
        }
    }

    Heading { title: I18n.tr("Place on the screen") }
    Segmented {
        options: [
            { label: I18n.tr("Top"), value: "top" },
            { label: I18n.tr("Bottom"), value: "bottom" }
        ]
        current: Settings.values.position
        onPicked: (v) => Settings.change({ position: v })
    }

    Button {
        Layout.topMargin: 8
        text: I18n.tr("Reset the bar")
        icon: "restart_alt"
        onClicked: {
            editor.selected = "";
            Settings.change({ bar: undefined, off: Settings.values.off.filter(id => Parts.services.includes(id)), hideText: undefined, position: undefined });
        }
    }
}
