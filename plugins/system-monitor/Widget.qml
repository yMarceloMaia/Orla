import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell

ToolButton {
    id: widget
    required property var host

    readonly property var sample: host.service?.sample ?? null
    readonly property bool manualIconOnly: host.preference("iconOnly", false)
    readonly property int dockExtraWidth: !manualIconOnly && host.preferredEdge >= 40 ? 136 : 0
    readonly property bool compact: manualIconOnly || host.compact || host.vertical || host.edge < 40
    readonly property bool keepOpen: details.visible
    readonly property color surface: host.background
    readonly property color muted: Qt.alpha(host.ink, 0.7)
    readonly property color temperatureInk: surface.hslLightness > 0.5 ? "#875118" : "#f1c082"
    readonly property var metrics: [
        {name: "CPU", value: percent(sample?.cpu), detail: "Total system load",
            fraction: Number.isFinite(sample?.cpu) ? sample.cpu / 100 : NaN},
        {name: "RAM", value: memoryPercent(sample?.ram), detail: memoryDetail(sample?.ram), fraction: memoryRatio(sample?.ram)},
        {name: "Swap", value: memoryPercent(sample?.swap), detail: memoryDetail(sample?.swap), fraction: memoryRatio(sample?.swap)},
        {name: "Temp", value: sample?.temperature ? Math.round(sample.temperature.celsius) + "°C" : "—",
            detail: sample?.temperature?.source ?? "CPU temperature sensor unavailable", fraction: NaN}
    ]
    Accessible.name: "System Monitor"
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    horizontalPadding: compact ? 3 : 8
    verticalPadding: compact ? 3 : 4
    onClicked: details.visible = !details.visible

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: widget.host.savePreference("iconOnly", !widget.manualIconOnly)
    }

    function percent(value) {
        return Number.isFinite(value) ? Math.round(value) + "%" : "—";
    }
    function memoryRatio(memory) {
        return memory?.total > 0 ? memory.used / memory.total : NaN;
    }
    function memoryPercent(memory) {
        return percent(memoryRatio(memory) * 100);
    }
    function bytes(value) {
        return value >= 1073741824 ? (value / 1073741824).toFixed(1) + " GiB" : Math.round(value / 1048576) + " MiB";
    }
    function memoryDetail(memory) {
        if (!memory)
            return "Reading unavailable";
        if (!memory.total)
            return "No swap configured";
        return bytes(memory.used) + " of " + bytes(memory.total);
    }

    component PanelButton: Button {
        id: button
        implicitHeight: 34
        contentItem: Text {
            text: button.text
            font.weight: Font.Medium
            color: widget.host.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 6
            color: Qt.alpha(widget.host.ink, button.down ? 0.19 : button.hovered ? 0.13 : 0.04)
            border.color: button.visualFocus ? widget.host.accent : Qt.alpha(widget.host.ink, 0.15)
        }
    }

    component MeterGlyph: Rectangle {
        radius: 8
        color: Qt.alpha(widget.host.accent, 0.12)
        Row {
            anchors.centerIn: parent
            spacing: 3
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    readonly property real fraction: widget.metrics[index].fraction
                    width: 4
                    height: 14
                    radius: 2
                    color: Qt.alpha(widget.host.accent, 0.25)
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Number.isFinite(parent.fraction) ? parent.height * Math.max(0, Math.min(1, parent.fraction)) : 0
                        radius: 2
                        color: widget.host.accent
                    }
                }
            }
        }
    }

    component MeterTrack: Rectangle {
        id: track
        required property real fraction
        radius: height / 2
        color: Qt.alpha(widget.host.ink, 0.12)
        Rectangle {
            width: Number.isFinite(track.fraction) ? track.width * Math.max(0, Math.min(1, track.fraction)) : 0
            height: track.height
            radius: track.radius
            color: widget.host.accent
        }
    }

    contentItem: Item {
        MeterGlyph {
            visible: widget.compact
            anchors.centerIn: parent
            width: Math.min(29, parent.width)
            height: width
        }
        RowLayout {
            visible: !widget.compact
            anchors.fill: parent
            uniformCellSizes: true
            spacing: 6
            Repeater {
                model: 4
                delegate: ColumnLayout {
                    id: summary
                    required property int index
                    readonly property var reading: widget.metrics[index]
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: summary.reading.name
                        font.pixelSize: 10
                        color: widget.muted
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: summary.index === 3 ? summary.reading.value.replace("°C", "°") : summary.reading.value
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: summary.index === 3 && widget.sample?.temperature ? widget.temperatureInk : widget.host.ink
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 3
                        MeterTrack {
                            visible: summary.index < 3
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 2
                            fraction: summary.reading.fraction
                        }
                    }
                }
            }
        }
    }
    background: Rectangle {
        radius: 10
        color: Qt.tint(widget.surface, Qt.alpha(widget.host.ink, widget.hovered || widget.keepOpen ? 0.10 : 0.04))
        border.color: widget.visualFocus || widget.keepOpen ? Qt.alpha(widget.host.accent, 0.8) : Qt.alpha(widget.host.ink, 0.18)
    }

    PopupWindow {
        id: details
        visible: false
        color: "transparent"
        anchor.item: widget
        anchor.edges: widget.host.vertical ? (widget.host.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: Math.min(330, widget.host.screenWidth - 16)
        implicitHeight: readings.implicitHeight + 30
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: widget.surface
            border.color: Qt.alpha(widget.host.ink, 0.2)
        }
        ColumnLayout {
            id: readings
            anchors.fill: parent
            anchors.margins: 15
            spacing: 11
            RowLayout {
                Layout.fillWidth: true
                MeterGlyph {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                }
                Text {
                    Layout.fillWidth: true
                    text: "System Monitor"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: widget.host.ink
                }
                PanelButton {
                    text: "×"
                    Accessible.name: "Close"
                    implicitWidth: 30
                    onClicked: details.visible = false
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(widget.host.ink, 0.13)
            }
            Repeater {
                model: 4
                delegate: ColumnLayout {
                    id: metric
                    required property int index
                    readonly property var reading: widget.metrics[index]
                    Layout.fillWidth: true
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: metric.index === 3 ? "CPU temperature" : metric.reading.name
                            font.weight: Font.Medium
                            color: widget.host.ink
                        }
                        Text {
                            textFormat: Text.PlainText
                            text: metric.reading.value
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: metric.index === 3 && widget.sample?.temperature ? widget.temperatureInk : widget.host.ink
                        }
                    }
                    MeterTrack {
                        visible: Number.isFinite(metric.reading.fraction)
                        Layout.fillWidth: true
                        implicitHeight: 4
                        fraction: metric.reading.fraction
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: metric.reading.detail
                        font.pixelSize: 11
                        color: widget.muted
                        elide: Text.ElideRight
                    }
                }
            }
            PanelButton {
                Layout.alignment: Qt.AlignRight
                horizontalPadding: 12
                text: "Open btop"
                onClicked: {
                    details.visible = false;
                    Quickshell.execDetached(["systemd-run", "--user", "--scope", "--quiet", "--collect",
                        "--", "xdg-terminal-exec", "--", "btop"]);
                }
            }
        }
    }
}
