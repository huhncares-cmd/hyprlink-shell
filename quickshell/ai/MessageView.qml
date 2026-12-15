pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.ui
import "Markdown.js" as Markdown

// One chat message. Assistant replies are plain text; reasoning, steps and executed
// commands sit behind a single collapsible "Details" line.
ColumnLayout {
    id: view
    required property var message
    property string liveStatus: ""
    signal copyRequested(string text)

    readonly property bool isUser: message.role === "user"
    readonly property bool streaming: !!message.streaming
    readonly property var steps: message.steps || []
    readonly property var actions: message.actions || []
    readonly property string thinking: (message.thinking || "").trim()
    readonly property bool hasDetails: !isUser && (steps.length > 0 || actions.length > 0 || thinking.length > 0)
    property bool expanded: false
    readonly property var blocks: Markdown.parse(message.text || "", Theme)

    spacing: 6

    // ---- user message ----------------------------------------------------------
    Rectangle {
        visible: view.isUser
        Layout.alignment: Qt.AlignRight
        Layout.maximumWidth: view.width * 0.85
        implicitWidth: userText.implicitWidth + 24
        implicitHeight: userText.implicitHeight + 16
        radius: Theme.radiusMedium
        color: Theme.alpha(Theme.accent, 0.18)
        border.width: 1
        border.color: Theme.alpha(Theme.accent, 0.3)

        TextEdit {
            id: userText
            x: 12
            y: 8
            width: Math.min(implicitWidth, view.width * 0.85 - 24)
            text: view.message.text || ""
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.Wrap
            color: Theme.textPrimary
            selectionColor: Theme.alpha(Theme.accent, 0.4)
            font.family: Theme.fontSans
            font.pixelSize: Theme.fontSize
        }
    }

    // ---- details line ------------------------------------------------------------
    Item {
        visible: view.hasDetails || (view.streaming && view.liveStatus !== "")
        Layout.fillWidth: true
        implicitHeight: detailsRow.implicitHeight

        RowLayout {
            id: detailsRow
            anchors.fill: parent
            spacing: 6

            Icon {
                icon: view.streaming ? "󰔟" : (view.expanded ? "󰅀" : "󰅂")
                size: 12
                color: view.thinking.length > 0 ? Theme.accent : Theme.textMuted
                RotationAnimation on rotation {
                    running: view.streaming
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 1400
                }
            }
            UiText {
                Layout.fillWidth: true
                small: true
                muted: true
                text: {
                    if (view.streaming && view.liveStatus) return view.liveStatus;
                    const parts = [];
                    if (view.thinking) parts.push("Reasoning");
                    if (view.steps.length) parts.push(view.steps.length + (view.steps.length === 1 ? " step" : " steps"));
                    if (view.actions.length) parts.push(view.actions.length + (view.actions.length === 1 ? " command" : " commands"));
                    return parts.join(" · ");
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: view.expanded = !view.expanded
        }
    }

    ColumnLayout {
        visible: (view.expanded || (view.streaming && view.thinking.length > 0)) && view.hasDetails
        Layout.fillWidth: true
        Layout.leftMargin: 18
        spacing: 6

        TextEdit {
            visible: view.thinking.length > 0
            Layout.fillWidth: true
            text: view.thinking
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.Wrap
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: 12
            font.italic: true
        }

        Repeater {
            model: view.actions
            delegate: ColumnLayout {
                id: act
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Icon {
                        icon: act.modelData.status === "ok" || act.modelData.status === "saved" ? "󰄬" : act.modelData.status === "running" ? "󰔟" : "󰀦"
                        size: 11
                        color: act.modelData.status === "ok" || act.modelData.status === "saved" ? Theme.success : act.modelData.status === "running" ? Theme.textMuted : Theme.warning
                    }
                    UiText { Layout.fillWidth: true; text: act.modelData.description || ""; small: true }
                }
                TextEdit {
                    Layout.fillWidth: true
                    Layout.leftMargin: 17
                    text: "$ " + (act.modelData.command || "") + (act.modelData.output ? "\n" + act.modelData.output : "")
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    color: Theme.textSecondary
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }
        }

        Repeater {
            model: view.actions.length === 0 ? view.steps : []
            delegate: UiText {
                required property var modelData
                Layout.fillWidth: true
                text: (modelData.time ? modelData.time + "  " : "") + (modelData.title || "")
                small: true
                muted: true
            }
        }
    }

    // ---- markdown body -------------------------------------------------------------
    Repeater {
        model: view.isUser ? [] : view.blocks
        delegate: Loader {
            id: block
            required property var modelData
            Layout.fillWidth: true
            sourceComponent: ({ rich: richBlock, quote: quoteBlock, code: codeBlock, table: tableBlock, divider: dividerBlock })[modelData.type]
            property var blockData: modelData
        }
    }

    Component {
        id: richBlock
        Text {
            property var blockData: parent ? parent.blockData : ({})
            width: parent ? parent.width : 0
            text: blockData.html || ""
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            color: Theme.textPrimary
            linkColor: Theme.accent
            font.family: Theme.fontSans
            font.pixelSize: Theme.fontSize
            onLinkActivated: (link) => {
                if (/^(https?:\/\/|mailto:)/i.test(String(link || ""))) {
                    Quickshell.execDetached(["xdg-open", String(link)]);
                }
            }
        }
    }

    Component {
        id: quoteBlock
        Item {
            property var blockData: parent ? parent.blockData : ({})
            width: parent ? parent.width : 0
            implicitHeight: quoteText.implicitHeight
            Rectangle { width: 2; height: parent.height; radius: 1; color: Theme.borderFocus }
            Text {
                id: quoteText
                x: 12
                width: parent.width - 12
                text: parent.blockData.html || ""
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                color: Theme.textSecondary
                font.family: Theme.fontSans
                font.pixelSize: Theme.fontSize
            }
        }
    }

    Component {
        id: dividerBlock
        Rectangle { width: parent ? parent.width : 0; implicitHeight: 1; color: Theme.borderSubtle }
    }

    Component {
        id: codeBlock
        Rectangle {
            id: code
            property var blockData: parent ? parent.blockData : ({})
            width: parent ? parent.width : 0
            implicitHeight: codeFlick.height + 30
            radius: Theme.radiusSmall
            color: Theme.bgSurface

            UiText {
                x: 12
                y: 6
                text: code.blockData.lang || "code"
                small: true
                muted: true
                mono: true
            }
            IconButton {
                anchors { right: parent.right; top: parent.top; margins: 2 }
                size: 24
                iconSize: 12
                icon: "󰆏"
                onClicked: view.copyRequested(code.blockData.code || "")
            }
            Flickable {
                id: codeFlick
                x: 12
                y: 26
                width: parent.width - 24
                height: codeText.implicitHeight + 4
                contentWidth: Math.max(width, codeText.implicitWidth)
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                TextEdit {
                    id: codeText
                    text: code.blockData.html || ""
                    textFormat: TextEdit.RichText
                    readOnly: true
                    selectByMouse: true
                    color: Theme.textPrimary
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                }
            }
        }
    }

    Component {
        id: tableBlock
        Rectangle {
            id: table
            property var blockData: parent ? parent.blockData : ({})
            readonly property int columns: (blockData.header || []).length
            readonly property real cellWidth: Math.max(110, (width - 2) / Math.max(1, columns))
            width: parent ? parent.width : 0
            implicitHeight: tableFlick.height + 2
            radius: Theme.radiusSmall
            color: "transparent"
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            Flickable {
                id: tableFlick
                x: 1
                y: 1
                width: parent.width - 2
                height: grid.implicitHeight
                contentWidth: Math.max(width, grid.implicitWidth)
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: grid
                    Repeater {
                        model: [table.blockData.header || []].concat(table.blockData.rows || [])
                        delegate: Row {
                            id: tableRow
                            required property var modelData
                            required property int index
                            Repeater {
                                model: tableRow.modelData
                                delegate: Rectangle {
                                    required property string modelData
                                    width: table.cellWidth
                                    height: cellText.implicitHeight + 12
                                    color: tableRow.index === 0 ? Theme.bgSurface : "transparent"
                                    Text {
                                        id: cellText
                                        x: 8
                                        y: 6
                                        width: parent.width - 16
                                        text: parent.modelData
                                        textFormat: Text.RichText
                                        wrapMode: Text.Wrap
                                        color: Theme.textPrimary
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: tableRow.index === 0 ? Font.DemiBold : Font.Normal
                                    }
                                }
                            }
                        }
                    }
                }
            }

            IconButton {
                anchors { right: parent.right; top: parent.top; margins: 2 }
                size: 22
                iconSize: 11
                icon: "󰆏"
                visible: tableHover.hovered
                onClicked: view.copyRequested(table.blockData.raw || "")
            }
            HoverHandler { id: tableHover }
        }
    }

    // ---- footer (copy) ---------------------------------------------------------
    RowLayout {
        visible: !view.isUser && !view.streaming && (view.message.text || "") !== ""
        spacing: 4
        opacity: hover.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        IconButton { size: 22; iconSize: 11; icon: "󰆏"; onClicked: view.copyRequested(view.message.text || "") }
        UiText { text: view.message.timestamp || ""; small: true; muted: true }
    }

    HoverHandler { id: hover }
}
