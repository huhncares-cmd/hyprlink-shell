pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui

// Save, restore, overwrite, and delete Hyprland workspace layouts.
ColumnLayout {
    id: root
    spacing: 10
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

    Title {
        title: I18n.tr("Workspaces")
        subtitle: I18n.tr("Workspace {id}", { id: root.activeWs }) + ", " + I18n.count(root.activeWindows.length, "1 window", "{n} windows")
        IconButton {
            icon: "refresh"
            onClicked: listCmd.exec(root.wsCmd(["--list"]))
        }
    }

    // ---- save the current layout --------------------------------------------
    Group {
        GroupBox {
            Segmented {
                base: Theme.containerHighest
                options: [
                    { label: I18n.tr("Only workspace {id}", { id: root.activeWs }), value: "current" },
                    { label: I18n.tr("All workspaces"), value: "all" }
                ]
                current: root.scope
                onPicked: (v) => root.scope = v
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: nameField
                    Layout.fillWidth: true
                    placeholder: I18n.tr("Name of this layout")
                    onAccepted: root.saveNow()
                    onCancelled: Theme.closePopup()
                }
                Button {
                    text: I18n.tr("Save")
                    primary: true
                    implicitHeight: 42
                    onClicked: root.saveNow()
                }
            }
            UiText {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                visible: root.statusMsg !== ""
                text: root.statusMsg
                color: root.payload.ok === false ? Theme.error : Theme.textDim
                wrapMode: Text.WordWrap
            }
        }
    }

    // ---- saved layouts --------------------------------------------------------
    Heading { title: root.snapshots.length > 0 ? I18n.tr("Saved layouts") : I18n.tr("No saved layouts yet") }

    ScrollArea {
        Layout.fillWidth: true
        visible: root.snapshots.length > 0
        maxHeight: 360

        Repeater {
            model: root.snapshots
            delegate: ListItem {
                id: snap
                required property var modelData
                icon: modelData.scope === "all" ? "dashboard" : "web_asset"
                title: modelData.name || I18n.tr("Workspace")
                subtitle: (modelData.scope === "all" ? I18n.tr("All") : I18n.tr("Workspace {id}", { id: modelData.source_workspace ?? "" }))
                    + ", " + I18n.count(modelData.window_count ?? 0, "1 window", "{n} windows")
                    + (modelData.summary ? ": " + modelData.summary : "")
                onClicked: {
                    Quickshell.execDetached(root.wsCmd(["--restore", modelData.id]));
                    Theme.closePopup();
                }

                IconButton {
                    size: 32
                    icon: "save"
                    onClicked: actionCmd.exec(root.wsCmd(["--save=" + snap.modelData.name, "--scope=" + (snap.modelData.scope || "current"), "--overwrite=" + snap.modelData.id]))
                }
                IconButton {
                    size: 32
                    icon: "delete_outline"
                    danger: true
                    onClicked: actionCmd.exec(root.wsCmd(["--delete", snap.modelData.id]))
                }
                IconButton {
                    size: 32
                    icon: "play_arrow"
                    tonal: true
                    onClicked: snap.clicked()
                }
            }
        }
    }
}
