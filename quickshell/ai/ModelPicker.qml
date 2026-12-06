pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Model list for the active provider.
ColumnLayout {
    id: picker
    required property var sidebar
    spacing: 6

    SectionHeader {
        Layout.fillWidth: true
        title: "Model"
        icon: "󰚩"
        UiText { text: picker.sidebar.providerLabel(picker.sidebar.provider); muted: true; small: true }
        IconButton {
            icon: picker.sidebar.modelsBusy ? "󰔟" : "󰑐"
            onClicked: picker.sidebar.refreshModels()
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: 300
        Repeater {
            model: picker.sidebar.models[picker.sidebar.provider] || []
            delegate: ListItem {
                required property var modelData
                Layout.fillWidth: true
                title: modelData.label || modelData.id
                subtitle: modelData.label && modelData.label !== modelData.id ? modelData.id : ""
                selected: modelData.id === picker.sidebar.model
                onClicked: picker.sidebar.selectModel(modelData.id)
            }
        }
    }
}
