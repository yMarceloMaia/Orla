import QtQuick
import "../../components"
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell

ToolButton {
    id: tile
    required property string profile
    required property string summaryPeriod
    signal selectSummaryPeriod(string period)
    readonly property string displayedPeriod: (summaryPeriod === "5 hours" || summaryPeriod === "5 horas") ? "5 hours" : "Weekly"
    readonly property int accountIndex: names.indexOf(profile)
    readonly property bool compact: accountIndex >= 0
    property bool condensed: false
    property int preferredEdge: edge
    readonly property int dockExtraWidth: compact ? 0 : Math.max(0, preferredSummaryWidth - preferredEdge)
    readonly property int preferredSummaryWidth: names.length * 62 + 10
    signal selectProfile(string name)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.selectProfile(tile.names[tile.accountIndex + 1] || "all")
    }
    required property int edge
    required property bool vertical
    required property bool leftEdge
    required property bool busy
    required property var accounts
    required property color ink
    required property color surface
    signal refresh()
    readonly property bool opened: details.visible
    readonly property var names: accounts.length ? accounts.map(a => a.name) : ["Claude", "Codex"]
    function paletteIndex(index) {
        return names[index] === "Codex" ? 2 : index > 0 ? 1 : 0;
    }
    function tint(index) {
        return ["#e49a76", "#deb66d", "#79aea7"][paletteIndex(index)];
    }
    function quotaFor(index, period) {
        return accounts[index]?.windows.find(w => w.label === period);
    }
    width: vertical || compact || condensed ? edge : preferredSummaryWidth
    height: edge
    padding: 5
    readonly property bool showAccountHint: visible && compact && hovered && !details.visible
    Accessible.name: compact ? names[accountIndex] + " · weekly usage" : "Plan usage · " + displayedPeriod + " · " + names.join(", ")
    onClicked: details.visible = !details.visible
    background: Rectangle {
        radius: 10
        color: Qt.tint(tile.surface, Qt.alpha(tile.ink, tile.hovered ? 0.10 : 0.04))
        gradient: tile.compact ? accountFill : null
        Gradient {
            id: accountFill
            GradientStop { position: 0; color: ["#875036", "#806027", "#386963"][tile.paletteIndex(tile.accountIndex)] }
            GradientStop { position: 1; color: ["#492b21", "#44351d", "#203e3c"][tile.paletteIndex(tile.accountIndex)] }
        }
        border.color: tile.compact ? Qt.alpha(tile.tint(tile.accountIndex), tile.hovered ? 0.85 : 0.55) : Qt.alpha(tile.ink, 0.16)
    }
    contentItem: Item {
        Item {
            id: dial
            visible: tile.compact
            anchors.fill: parent
            readonly property var quota: tile.quotaFor(tile.accountIndex, "Weekly")
            property double now: Date.now()
            readonly property int hours: quota?.reset ? Math.max(0, Math.ceil((quota.reset * 1000 - now) / 3600000)) : 0
            Timer { running: dial.visible; repeat: true; triggeredOnStart: true; interval: 60000; onTriggered: dial.now = Date.now() }
            Canvas {
                id: ring
                anchors.fill: parent
                readonly property real used: dial.quota?.used || 0
                readonly property color tint: tile.tint(Math.max(0, tile.accountIndex))
                readonly property color track: Qt.alpha(tint, 0.23)
                onUsedChanged: requestPaint()
                onTintChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const radius = Math.min(width, height) * 0.44;
                    ctx.lineWidth = Math.max(2, radius * 0.22);
                    ctx.lineCap = "round";
                    for (const [fraction, color] of [[1, track], [used / 100, tint]]) {
                        if (fraction <= 0) continue;
                        ctx.beginPath();
                        ctx.strokeStyle = color;
                        ctx.arc(width / 2, height / 2, radius, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * fraction);
                        ctx.stroke();
                    }
                }
            }
            Column {
                anchors.centerIn: parent
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: dial.quota ? Math.round(dial.quota.used) + "%" : "—"
                    font.bold: true; font.pixelSize: Math.max(8, Math.round(dial.width * 0.24)); color: "#fff9f1"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: dial.width >= 32 && !!dial.quota?.reset
                    text: (dial.hours >= 24 ? Math.floor(dial.hours / 24) + "d " : "") + dial.hours % 24 + "h"
                    font.pixelSize: Math.max(7, Math.round(dial.width * 0.16)); color: "#fff0da"
                }
            }
        }
        Row {
            visible: !tile.vertical && !tile.compact && !tile.condensed
            anchors.centerIn: parent
            spacing: 6
            Repeater {
                model: tile.names
                Column {
                    id: summary
                    required property int index
                    required property string modelData
                    readonly property var quota: tile.quotaFor(index, tile.displayedPeriod)
                    width: 56
                    spacing: 1
                    Text { text: parent.modelData; textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; color: tile.ink; font.pixelSize: 10 }
                    Text { text: summary.quota ? Math.round(summary.quota.used) + "%" : "—"; color: tile.ink; font.pixelSize: tile.edge < 40 ? 11 : 14; font.bold: true }
                    Rectangle {
                        width: parent.width; height: 3; radius: 1.5
                        color: Qt.alpha(tile.ink, 0.16)
                        Rectangle { width: parent.width * (summary.quota?.used || 0) / 100; height: parent.height; radius: parent.radius; color: tile.tint(summary.index) }
                    }
                }
            }
        }
        Column {
            visible: (tile.vertical || tile.condensed) && !tile.compact
            anchors.centerIn: parent
            spacing: 4
            Repeater {
                model: tile.names.length
                Rectangle {
                    required property int index
                    width: tile.edge * 0.64; height: 4; radius: 2
                    color: Qt.alpha(tile.ink, 0.18)
                    Rectangle { width: parent.width * (tile.quotaFor(parent.index, tile.displayedPeriod)?.used || 0) / 100; height: parent.height; color: tile.tint(parent.index); radius: 2 }
                }
            }
        }
    }
    PopupWindow {
        id: details
        visible: false
        grabFocus: true
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.vertical ? (tile.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: 342
        implicitHeight: body.implicitHeight + 32
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: tile.surface
            border.color: Qt.alpha(tile.ink, 0.2)
        }
        ColumnLayout {
            id: body
            anchors.fill: parent
            anchors.margins: 16
            palette.buttonText: tile.ink
            focus: true
            Keys.onEscapePressed: details.visible = false
            spacing: 9
            RowLayout {
                Label { Layout.fillWidth: true; text: "Plan usage"; font.bold: true; font.pixelSize: 18; color: tile.ink }
                RefreshButton { busy: tile.busy; ink: tile.ink; onClicked: tile.refresh() }
            }
            RowLayout {
                visible: !tile.compact
                spacing: 6
                Label {
                    Layout.fillWidth: true
                    text: "Dock summary"
                    color: Qt.alpha(tile.ink, 0.75)
                    font.pixelSize: 12
                }
                Repeater {
                    model: ["Weekly", "5 hours"]
                    delegate: ToolButton {
                        id: periodButton
                        required property string modelData
                        text: modelData
                        checkable: true
                        checked: tile.displayedPeriod === modelData
                        onClicked: {
                            checked = Qt.binding(() => tile.displayedPeriod === modelData);
                            tile.selectSummaryPeriod(modelData);
                        }
                        palette.buttonText: tile.ink
                        background: Rectangle {
                            radius: 6
                            color: Qt.alpha(tile.ink, periodButton.checked ? 0.15 : periodButton.hovered ? 0.10 : 0.045)
                            border.color: Qt.alpha(tile.ink, periodButton.visualFocus ? 0.75 : 0.16)
                        }
                    }
                }
            }
            Repeater {
                model: tile.names
                ColumnLayout {
                    id: profile
                    required property int index
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: profile.modelData; textFormat: Text.PlainText; font.bold: true; color: tile.ink }
                    Label {
                        visible: !!text
                        text: tile.accounts[profile.index]?.error || (!tile.accounts.length ? "Loading…" : "")
                        color: Qt.alpha(tile.ink, 0.75)
                    }
                    Repeater {
                        model: tile.accounts[profile.index]?.windows || []
                        RowLayout {
                            id: period
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.preferredWidth: 54; text: period.modelData.label; font.pixelSize: 11; color: tile.ink }
                            Rectangle {
                                Layout.fillWidth: true; height: 4; radius: 2
                                color: Qt.alpha(tile.ink, 0.15)
                                Rectangle { width: parent.width * period.modelData.used / 100; height: parent.height; radius: 2; color: tile.tint(profile.index) }
                            }
                            Label { Layout.preferredWidth: 32; horizontalAlignment: Text.AlignRight; text: Math.round(period.modelData.used) + "%"; font.pixelSize: 11; color: tile.ink }
                            Label {
                                Layout.preferredWidth: 99; horizontalAlignment: Text.AlignRight
                                text: period.modelData.reset ? "↻ " + Qt.formatDateTime(new Date(period.modelData.reset * 1000), "dd/MM HH:mm") : "—"
                                font.pixelSize: 11; color: Qt.alpha(tile.ink, 0.76)
                                Accessible.name: "Resets: " + text
                            }
                        }
                    }
                }
            }
        }
    }
}
