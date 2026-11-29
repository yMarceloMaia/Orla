import QtQuick
import "../../components"
import QtQuick.Layouts
import QtQuick.Controls.Basic
import Quickshell

ToolButton {
    id: tile
    required property bool compact
    signal toggleCompact()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.toggleCompact()
    }
    required property int edge
    required property bool vertical
    required property bool leftEdge
    required property int maxPanelWidth
    required property int maxPanelHeight
    required property var data
    required property string errorText
    required property bool busy
    required property color ink
    required property color surface
    property var pushSuggestions: []
    readonly property bool opened: popup.visible
    signal refresh()
    width: vertical || compact ? edge : edge + 105
    height: edge
    padding: 6
    Accessible.name: "GitHub Activity"
    onClicked: popup.visible = !popup.visible
    background: Rectangle {
        radius: 10
        color: Qt.tint(tile.surface, Qt.alpha(tile.ink, tile.hovered ? 0.10 : 0.04))
        border.color: Qt.alpha(tile.ink, 0.16)
    }
    contentItem: RowLayout {
        spacing: 7
        Column {
            visible: !tile.vertical && !tile.compact
            Text { text: Number(tile.data.total || 0).toLocaleString(Qt.locale(), "f", 0); visible: tile.data.total !== undefined; font.bold: true; color: tile.ink }
            Text { text: tile.data.total !== undefined ? "this year" : "GitHub"; font.pixelSize: 10; color: tile.ink }
        }
        ContributionGrid {
            Layout.fillWidth: true
            Layout.fillHeight: true
            weeks: tile.data.weeks || []
            ink: tile.ink
            limit: tile.vertical || tile.compact ? 7 : 18
        }
    }
    Rectangle {
        parent: tile
        visible: tile.pushSuggestions.length > 0
        x: tile.width - width - 4
        y: 4
        z: 2
        width: 8
        height: width
        radius: width / 2
        color: tile.ink
        border.color: tile.surface
    }
    PopupWindow {
        id: popup
        visible: false
        grabFocus: true
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.vertical ? (tile.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        property bool reviews: true
        readonly property var group: reviews ? tile.data.reviews : tile.data.authored
        onVisibleChanged: if (visible)
            reviews = !!tile.data.reviews?.count || !tile.data.authored?.count
        onReviewsChanged: list.positionViewAtBeginning()
        implicitWidth: Math.min(470, tile.maxPanelWidth)
        implicitHeight: Math.min(450, tile.maxPanelHeight)
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: tile.surface
            border.color: Qt.alpha(tile.ink, 0.22)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            palette.buttonText: tile.ink
            palette.text: tile.ink
            focus: true
            Keys.onEscapePressed: popup.visible = false
            spacing: 8
            RowLayout {
                Label { Layout.fillWidth: true; text: "GitHub"; color: tile.ink; font.bold: true; font.pixelSize: 18 }
                RefreshButton { busy: tile.busy; ink: tile.ink; onClicked: tile.refresh() }
            }
            ColumnLayout {
                visible: tile.pushSuggestions.length > 0
                Layout.fillWidth: true
                spacing: 4
                Label { text: "Ready for a pull request"; color: tile.ink; font.weight: Font.DemiBold }
                Repeater {
                    model: tile.pushSuggestions
                    delegate: Pane {
                        id: suggestion
                        required property var modelData
                        Layout.fillWidth: true
                        padding: 7
                        background: Rectangle {
                            radius: 7
                            color: Qt.alpha(tile.ink, 0.055)
                        }
                        contentItem: RowLayout {
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Label {
                                    Layout.fillWidth: true
                                    text: suggestion.modelData.branch
                                    textFormat: Text.PlainText
                                    elide: Text.ElideMiddle
                                    color: tile.ink
                                    font.weight: Font.Medium
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: suggestion.modelData.repo
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    color: Qt.alpha(tile.ink, 0.7)
                                }
                            }
                            ToolButton {
                                id: openPrButton
                                text: "Open PR"
                                horizontalPadding: 10
                                verticalPadding: 7
                                contentItem: Text {
                                    text: openPrButton.text
                                    textFormat: Text.PlainText
                                    color: tile.ink
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    radius: 8
                                    color: Qt.alpha(tile.ink, openPrButton.down ? 0.19 : openPrButton.hovered ? 0.12 : 0.06)
                                    border.color: Qt.alpha(tile.ink, openPrButton.visualFocus ? 0.8 : 0.18)
                                }
                                onClicked: Qt.openUrlExternally(suggestion.modelData.url)
                            }
                        }
                    }
                }
            }
            Label { visible: !!tile.errorText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: tile.errorText; color: tile.ink }
            RowLayout {
                visible: tile.data.total !== undefined
                Label {
                    text: Number(tile.data.total ?? 0).toLocaleString(Qt.locale(), "f", 0)
                    color: tile.ink
                    font.pixelSize: 28
                    font.weight: Font.DemiBold
                }
                Label { text: "contributions this year"; color: Qt.alpha(tile.ink, 0.74) }
            }
            ContributionGrid {
                visible: tile.data.total !== undefined
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(58, width * 7 / 53)
                weeks: tile.data.weeks || []; ink: tile.ink
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                Repeater {
                    model: 2
                    delegate: ToolButton {
                        required property int index
                        readonly property bool selected: popup.reviews === (index === 0)
                        text: index === 0 ? "Reviews · " + (tile.data.reviews?.count ?? "…") : "My PRs · " + (tile.data.authored?.count ?? "…")
                        onClicked: popup.reviews = index === 0
                        padding: 4
                        font.weight: selected ? Font.DemiBold : Font.Normal
                        palette.buttonText: selected ? tile.ink : Qt.alpha(tile.ink, 0.7)
                        background: Rectangle {
                            color: parent.hovered || parent.visualFocus ? Qt.alpha(tile.ink, 0.07) : "transparent"
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width; height: 2
                                color: tile.ink; visible: parent.parent.selected
                            }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
            }
            ListView {
                id: list
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
                model: popup.group?.rows || []
                ScrollBar.vertical: ScrollBar {}
                delegate: ToolButton {
                    required property var modelData
                    width: list.width
                    onClicked: Qt.openUrlExternally(modelData.url)
                    id: row
                    ToolTip.visible: branches.truncated && (hovered || visualFocus)
                    ToolTip.text: branches.text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                    ToolTip.delay: 500
                    padding: 8
                    background: Rectangle {
                        color: row.hovered || row.visualFocus ? Qt.alpha(tile.ink, 0.08) : "transparent"
                        radius: 6
                    }
                    contentItem: ColumnLayout {
                        spacing: 4
                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.title; textFormat: Text.PlainText; elide: Text.ElideRight
                            color: tile.ink; font.weight: Font.DemiBold
                        }
                        Text {
                            id: branches
                            Layout.fillWidth: true
                            visible: !!row.modelData.head && !!row.modelData.base
                            text: visible ? row.modelData.head + " → " + row.modelData.base : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: Qt.alpha(tile.ink, 0.82)
                            font.pixelSize: 12
                        }
                        Label {
                            visible: row.modelData.conflict === true
                            text: "Merge conflict"
                            color: tile.ink
                            font.bold: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.repo + " #" + row.modelData.number
                                textFormat: Text.PlainText; elide: Text.ElideMiddle
                                color: Qt.alpha(tile.ink, 0.72); font.pixelSize: 11
                            }
                            Rectangle {
                                width: 7; height: 7; radius: 4
                                color: ({SUCCESS:"#39ad67", FAILURE:"#e96865", ERROR:"#e96865", PENDING:"#d3a546", EXPECTED:"#d3a546"})[row.modelData.checks] || Qt.alpha(tile.ink, 0.38)
                            }
                            Text {
                                text: ({SUCCESS:"Passed", FAILURE:"Failed", ERROR:"Error", PENDING:"Pending", EXPECTED:"Waiting", NONE:"No checks"})[row.modelData.checks] || "No checks"
                                color: tile.ink; font.pixelSize: 11
                            }
                        }
                    }
                }
                Label { anchors.centerIn: parent; visible: !list.count && tile.data.total !== undefined; text: popup.reviews ? "No review requests" : "No open PRs"; color: tile.ink }
            }
            ToolButton {
                visible: popup.group?.count > list.count
                text: "View all on GitHub"
                onClicked: Qt.openUrlExternally("https://github.com/pulls?q=" + encodeURIComponent(tile.data.search + " " + (popup.reviews ? "review-requested:@me" : "author:@me")))
            }
        }
    }
}
