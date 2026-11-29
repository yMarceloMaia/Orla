import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    property var sample: null

    Process {
        id: sampler
        command: ["python3", decodeURIComponent(Qt.resolvedUrl("sampler.py").toString().slice(7))]
        stdout: SplitParser {
            onRead: line => service.sample = JSON.parse(line)
        }
        onExited: {
            service.sample = null;
            retry.restart();
        }
    }

    Timer {
        id: retry
        interval: 5000
        onTriggered: sampler.running = true
    }

    Component.onCompleted: sampler.running = true
}
