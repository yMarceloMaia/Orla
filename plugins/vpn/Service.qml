import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    readonly property string helper: decodeURIComponent(Qt.resolvedUrl("manager.py").toString().slice(7))
    property var rows: []
    property bool available: true
    property bool keyringAvailable: false
    property int panels: 0
    property string error: ""
    property string message: ""
    readonly property bool busy: operation.running
    readonly property bool refreshing: reader.running
    property string actingOn: ""
    property string action: ""
    property bool refreshPending: false
    property string flowId: ""
    property var flowOwner: null
    readonly property var flowRow: rows.find(row => row.id === flowId)
    readonly property bool flowBusy: flow.running
    property string flowAction: ""
    property string flowError: ""
    property bool cancelRequested: false
    property bool terminalNeeded: false
    property bool browserOpened: false
    property bool credentialsRequested: false
    property bool canRemember: false
    property bool skipSaved: false
    property string loginMessage: ""
    property var flowLines: []

    function openFlow(id) {
        if (flowId === id || flowBusy)
            return;
        flowId = id;
        skipSaved = false;
        loginMessage = "";
        flowLines = [];
        flowError = "";
        terminalNeeded = false;
        browserOpened = false;
        refresh();
    }

    function appendLine(line) {
        let clean = line.replace(/[\x00-\x1f\x7f]/g, "").trim();
        if (!clean || clean.startsWith("Attaching to session") || /Username\/password provided|Dynamic challenge provided/i.test(clean))
            return;
        clean = clean.replace(/\b[a-z][a-z0-9+.-]*:\/\/\S+/gi, "[link hidden]");
        flowLines = flowLines.slice(-239).concat(clean.slice(0, 800));
    }

    function readFlowLine(line) {
        if (line.startsWith("{")) {
            let event;
            try { event = JSON.parse(line); } catch (_) {}
            if (event?.vpnEvent) {
                switch (event.vpnEvent) {
                case "session": refresh(); break;
                case "credentials":
                    canRemember = event.canRemember;
                    credentialsRequested = true;
                    break;
                case "usingSaved": appendLine("Using the login from your system keyring."); break;
                case "saved": loginMessage = "Login saved in your system keyring."; break;
                case "saveFailed": loginMessage = "Connected. The system keyring could not save the login."; break;
                case "saveDeferred": loginMessage = "This sign-in required browser authentication. No login was saved."; break;
                case "browserFailed": browserOpened = false; break;
                case "rejected":
                    skipSaved = true;
                    flowError = "The VPN rejected the login. Connect again to re-enter your credentials.";
                    appendLine(flowError);
                    break;
                case "terminalNeeded": terminalNeeded = true; break;
                case "canceled": cancelRequested = true; appendLine("Sign-in canceled."); break;
                }
                return;
            }
        }
        if (/Empty input not allowed|Configuration requires user input|Could not open the URL automatically/i.test(line))
            terminalNeeded = true;
        if (/awaiting external authentication/i.test(line))
            browserOpened = true;
        if (/session path:|web based authentication|awaiting external authentication/i.test(line))
            refresh();
        appendLine(line);
    }

    function replyCredentials(value) {
        if (!credentialsRequested || !flow.running)
            return;
        flow.write(JSON.stringify(value) + "\n");
        credentialsRequested = false;
    }

    function runFlow(kind) {
        if (flowBusy || busy || !flowId)
            return;
        if (kind === "connect") {
            flowLines = [];
            browserOpened = false;
            loginMessage = "";
        }
        terminalNeeded = false;
        cancelRequested = false;
        flowError = "";
        flowAction = kind;
        appendLine(kind === "connect" ? "Starting OpenVPN 3…" : "Opening the sign-in page…");
        flow.command = ["systemd-run", "--user", "--scope", "--quiet", "--collect", "--expand-environment=no",
            "--", "python3", "-u", helper, "panel-" + kind, flowId, ...(skipSaved ? ["--skip-saved"] : [])];
        flow.running = true;
    }

    function refresh() {
        if (reader.running)
            refreshPending = true;
        else
            reader.running = true;
    }
    function run(kind, id) {
        if (busy)
            return;
        if (kind === "disconnect" && id === flowId) {
            cancelRequested = true;
            flowError = "";
        }
        action = kind;
        actingOn = id || "";
        message = "";
        operation.command = id ? ["python3", helper, kind, id] : ["python3", helper, kind];
        operation.running = true;
    }
    onPanelsChanged: if (panels > 0) refresh()
    Component.onCompleted: refresh()
    Process {
        id: reader
        command: ["python3", service.helper, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text)
                    return;
                const data = JSON.parse(text);
                service.error = data.error || "";
                if (data.rows) {
                    const before = service.flowRow?.state;
                    if (JSON.stringify(service.rows) !== JSON.stringify(data.rows))
                        service.rows = data.rows;
                    const after = service.flowRow?.state;
                    if (after && before !== after) {
                        const events = {
                            connecting: "OpenVPN 3 is establishing the tunnel.",
                            auth_required: "The VPN is waiting for authentication.",
                            connected: "The VPN tunnel is connected.",
                            failed: "OpenVPN 3 reported a connection failure.",
                            disconnected: "The VPN session has ended."
                        };
                        if (events[after])
                            service.appendLine(events[after]);
                    }
                    service.available = data.available;
                    service.keyringAvailable = data.keyringAvailable ?? false;
                }
            }
        }
        onExited: if (service.refreshPending) {
            service.refreshPending = false;
            Qt.callLater(service.refresh);
        }
    }
    Process {
        id: operation
        stdout: StdioCollector {
            onStreamFinished: if (text) {
                const result = JSON.parse(text);
                service.message = result.error || result.message || "";
            }
        }
        onExited: code => {
            if (code !== 0)
                service.message = "The VPN operation could not be completed.";
            service.actingOn = "";
            service.action = "";
            service.refresh();
        }
    }
    Process {
        id: flow
        stdinEnabled: true
        stdout: SplitParser { onRead: line => service.readFlowLine(line) }
        stderr: SplitParser { onRead: line => service.readFlowLine(line) }
        onExited: code => {
            service.credentialsRequested = false;
            if (code !== 0 && !service.cancelRequested && !service.flowError)
                service.flowError = service.terminalNeeded
                    ? "Continue in the terminal to complete authentication."
                    : "OpenVPN 3 exited with code " + code + ". Check the connection log.";
            service.flowAction = "";
            service.refresh();
        }
    }

    Timer {
        running: true
        repeat: true
        interval: service.flowBusy || (service.panels && ["connecting", "auth_required"].includes(service.flowRow?.state))
            ? 1400 : service.busy ? 2000 : service.panels ? 4000 : 15000
        onTriggered: service.refresh()
    }
}
