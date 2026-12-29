pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.ui

// Model list for the active provider.
ColumnLayout {
    id: picker
    required property var sidebar
    property real maxHeight: 300
    spacing: 6

    Heading {
        title: I18n.tr("Models from {provider}", { provider: picker.sidebar.providerLabel(picker.sidebar.provider) })
        IconButton {
            icon: picker.sidebar.modelsBusy ? "hourglass_empty" : "refresh"
            onClicked: picker.sidebar.refreshModels()
        }
    }

    ScrollArea {
        Layout.fillWidth: true
        maxHeight: picker.maxHeight
        Repeater {
            model: picker.sidebar.models[picker.sidebar.provider] || []
            delegate: ListItem {
                required property var modelData
                title: modelData.label || modelData.id
                subtitle: modelData.label && modelData.label !== modelData.id ? modelData.id : ""
                selected: modelData.id === picker.sidebar.model
                onClicked: picker.sidebar.selectModel(modelData.id)
            }
        }
    }
}
