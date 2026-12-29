import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Instead of pages that need the Hyprland side of the shell (hyprland/init.lua) while it is not loaded.
GroupBox {
    id: root
    readonly property string line: "require(\"~/.config/quickshell/hyprland\").setup()"
    property bool copied: false
    padding: 18

    UiText { text: I18n.tr("One line is missing"); title: true }
    Hint {
        Layout.leftMargin: 0
        text: I18n.tr("Add it at the end of ~/.config/hypr/hyprland.lua. Then you can set shortcuts, screens and desktops here.")
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: code.implicitHeight + 24
        radius: 14
        color: Theme.containerLowest
        UiText {
            id: code
            anchors { fill: parent; margins: 12 }
            text: root.line
            mono: true
            size: 13
            wrapMode: Text.WrapAnywhere
            elide: Text.ElideNone
        }
    }
    Button {
        text: root.copied ? I18n.tr("Copied") : I18n.tr("Copy")
        icon: root.copied ? "check" : "content_copy"
        onClicked: {
            Quickshell.clipboardText = root.line;
            root.copied = true;
        }
    }
}
