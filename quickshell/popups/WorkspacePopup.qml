pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Save, restore, overwrite, and delete Hyprland workspace layouts.
ColumnLayout {
    id: root
    spacing: 12
    readonly property bool wantsKeyboard: true

    property var payload: Theme.cachedWorkspaces
    property string scope: "current"   // "current" | "all"
    property string statusMsg: ""
    readonly property var snapshots: payload.snapshots ?? []
    readonly property var activeWindows: payload.active_windows ?? []
    readonly property int activeWs: payload.active_workspace ?? 1

    function wsCmd(args) {
        return ["python3", Theme.script("workspace-snapshots.py")].concat(args);
    }

    function applyResult(data) {
        if (!data || typeof data !== "object") return;
        root.payload = data;
        Theme.cachedWorkspaces = data;
        if (data.error) root.statusMsg = data.error;
        else if (data.message) root.statusMsg = data.message;
    }

    function saveNow() {
        const label = nameField.text.trim();
        actionCmd.exec(wsCmd(["--save=" + label, "--scope=" + root.scope]));
        nameField.text = "";
    }

    JsonCommand {
        id: listCmd
        onResult: (data) => root.applyResult(data)
    }

    JsonCommand {
        id: actionCmd
        onResult: (data) => root.applyResult(data)
    }

    Component.onCompleted: {
        listCmd.exec(wsCmd(["--list"]));
        if (Theme.workspacesFocusSave) {
            Theme.workspacesFocusSave = false;
            Qt.callLater(() => nameField.focusInput());
        }
    }

    SectionHeader {
        Layout.fillWidth: true
        title: "Workspaces"
        icon: "󰕰"
        subtitle: "WS " + root.activeWs + " · " + root.activeWindows.length + (root.activeWindows.length === 1 ? " window" : " windows")
        IconButton {
            icon: "󰑐"
            onClicked: listCmd.exec(root.wsCmd(["--list"]))
        }
    }

    // ---- Save current layout ------------------------------------------------
    Card {
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            TextField {
                id: nameField
                Layout.fillWidth: true
                placeholder: root.scope === "current" ? "Name (e.g. Dev, Study)…" : "Name for all workspaces…"
                onAccepted: root.saveNow()
                onCancelled: Theme.closePopup()
            }

            Button {
                text: "Save"
                icon: "󰆓"
                primary: true
                onClicked: root.saveNow()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            OptionChip {
                icon: "󰖯"
                label: "WS " + root.activeWs
                on: root.scope === "current"
                onToggled: root.scope = "current"
            }
            OptionChip {
                icon: "󰕮"
                label: "All Workspaces"
                on: root.scope === "all"
                onToggled: root.scope = "all"
            }
            Item { Layout.fillWidth: true }
        }

        UiText {
            Layout.fillWidth: true
            visible: root.statusMsg !== ""
            text: root.statusMsg
            small: true
            color: root.payload.ok === false ? Theme.danger : Theme.accent
        }
    }

    // ---- Saved snapshots list -----------------------------------------------
    UiText {
        visible: root.snapshots.length === 0
        Layout.fillWidth: true
        text: "No saved workspaces yet. Enter a name above and press Enter."
        muted: true
        small: true
        wrapMode: Text.WordWrap
    }

    ScrollArea {
        Layout.fillWidth: true
        visible: root.snapshots.length > 0
        maxHeight: 360

        Repeater {
            model: root.snapshots
            delegate: Rectangle {
                id: snap
                required property var modelData
                readonly property bool hovered: cardMa.containsMouse
                Layout.fillWidth: true
                implicitHeight: snapRow.implicitHeight + 18
                radius: Theme.radiusMedium
                color: hovered ? Theme.bgHover : Theme.alpha(Theme.bgSurface, 0.85)
                border.width: 1
                border.color: hovered ? Theme.alpha(Theme.accent, 0.45) : Theme.alpha(Theme.borderSubtle, 0.6)
                Behavior on color { ColorAnimation { duration: 120 } }

                MouseArea {
                    id: cardMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Quickshell.execDetached(root.wsCmd(["--restore", snap.modelData.id]));
                        Theme.closePopup();
                    }
                }

                RowLayout {
                    id: snapRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                    spacing: 10

                    Rectangle {
                        width: 32
                        height: 32
                        radius: Theme.radiusSmall
                        color: Theme.alpha(snap.modelData.scope === "all" ? Theme.accentCyan : Theme.accent, 0.16)
                        Icon {
                            anchors.centerIn: parent
                            icon: snap.modelData.scope === "all" ? "󰕮" : "󰕰"
                            size: 16
                            color: snap.modelData.scope === "all" ? Theme.accentCyan : Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            UiText {
                                Layout.fillWidth: true
                                text: snap.modelData.name || "Workspace"
                                strong: true
                            }
                            UiText {
                                text: (snap.modelData.scope === "all" ? "All" : ("WS " + (snap.modelData.source_workspace ?? "")))
                                    + " · " + (snap.modelData.window_count ?? 0)
                                mono: true
                                small: true
                                muted: true
                            }
                        }

                        UiText {
                            Layout.fillWidth: true
                            text: snap.modelData.summary || ""
                            small: true
                            muted: true
                        }
                    }

                    IconButton {
                        size: 26
                        iconSize: 13
                        icon: "󰐊"
                        onClicked: {
                            Quickshell.execDetached(root.wsCmd(["--restore", snap.modelData.id]));
                            Theme.closePopup();
                        }
                    }

                    IconButton {
                        size: 26
                        iconSize: 13
                        icon: "󰑐"
                        onClicked: actionCmd.exec(root.wsCmd(["--save=" + snap.modelData.name, "--scope=" + (snap.modelData.scope || "current"), "--overwrite=" + snap.modelData.id]))
                    }

                    IconButton {
                        size: 26
                        iconSize: 13
                        icon: "󰆴"
                        danger: true
                        onClicked: actionCmd.exec(root.wsCmd(["--delete", snap.modelData.id]))
                    }
                }
            }
        }
    }
}
