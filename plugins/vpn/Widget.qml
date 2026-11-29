import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../components"

ToolButton {
    id: tile
    required property var host
    readonly property var service: host.service
    readonly property var rows: service?.rows || []
    readonly property int connected: rows.filter(row => row.state === "connected").length
    readonly property bool awaitingAuth: rows.some(row => row.state === "auth_required")
    readonly property bool transitioning: rows.some(row => ["connecting", "disconnecting"].includes(row.state)) ||
        service?.action === "disconnect"
    readonly property string summary: connected > 1 ? connected + " online" : connected ? "Online" :
        awaitingAuth ? "Sign in" : transitioning ? "Pending" : service?.error || service?.available === false ? "Unavailable" : "Offline"
    readonly property bool manualIconOnly: host.preference("iconOnly", false)
    readonly property bool compact: manualIconOnly || host.vertical || host.compact
    readonly property bool keepOpen: panel.visible || credentialDialog.visible
    readonly property bool light: host.background.hslLightness > 0.5
    readonly property color online: light ? "#166449" : "#8de5b1"
    readonly property color danger: light ? "#a43838" : "#ffa4a4"
    readonly property color waiting: light ? "#83521a" : "#f1c082"
    readonly property color muted: Qt.alpha(host.ink, 0.68)
    readonly property int dockExtraWidth: manualIconOnly ? 0 : 48
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    padding: 5
    Accessible.name: "VPN Manager"
    onClicked: panel.visible = !panel.visible

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.host.savePreference("iconOnly", !tile.manualIconOnly)
    }

    component Plain: Label {
        textFormat: Text.PlainText
        color: tile.host.ink
    }
    component LockMark: Rectangle {
        id: mark
        property color tone: tile.connected ? tile.online : tile.host.accent
        radius: 7
        color: Qt.alpha(tone, 0.14)
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height / 2 - 8
            width: 9
            height: 11
            radius: 4
            color: "transparent"
            border.color: mark.tone
            border.width: 2
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height / 2 - 1
            width: 14
            height: 9
            radius: 2
            color: mark.tone
        }
    }
    component Action: Button {
        id: button
        property color tone: tile.host.ink
        property bool emphasized: false
        implicitHeight: 32
        padding: 7
        opacity: enabled ? 1 : 0.48
        contentItem: Plain {
            text: button.text
            color: button.tone
            font.weight: Font.Medium
            font.pixelSize: 12
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 6
            color: Qt.alpha(button.tone, button.down ? 0.20 : button.hovered ? 0.15 : button.emphasized ? 0.11 : 0.04)
            border.color: button.visualFocus ? tile.host.accent : Qt.alpha(button.tone, 0.16)
        }
    }
    contentItem: RowLayout {
        spacing: 5
        LockMark {
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: Math.min(28, tile.host.edge - 10)
            Layout.preferredHeight: Layout.preferredWidth
        }
        ColumnLayout {
            visible: !tile.compact
            Layout.fillWidth: true
            spacing: 0
            Plain { text: "VPN"; color: tile.muted; font.pixelSize: 10 }
            Plain {
                text: tile.summary
                color: tile.connected ? tile.online : tile.transitioning ? tile.waiting : tile.host.ink
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
    }
    background: Rectangle {
        radius: 10
        color: Qt.tint(tile.host.background, Qt.alpha(tile.host.ink, tile.hovered || tile.keepOpen ? 0.10 : 0.04))
        border.color: tile.visualFocus || tile.keepOpen ? Qt.alpha(tile.host.accent, 0.65) : Qt.alpha(tile.host.ink, 0.18)
    }

    component CredentialField: TextField {
        id: field
        Layout.fillWidth: true
        implicitHeight: 42
        leftPadding: 12
        rightPadding: 12
        font.pixelSize: 14
        color: tile.host.ink
        selectionColor: Qt.alpha(tile.host.accent, 0.36)
        selectedTextColor: tile.host.ink
        selectByMouse: true
        maximumLength: 1024
        background: Rectangle {
            radius: 8
            color: Qt.tint(tile.host.background, Qt.alpha(tile.host.ink, field.activeFocus ? 0.025 : 0.055))
            border.color: field.activeFocus ? tile.host.accent : Qt.alpha(tile.host.ink, field.hovered ? 0.26 : 0.14)
        }
    }

    FloatingWindow {
        id: credentialDialog
        visible: !!panel?.detail && tile.service?.flowOwner === panel && !!tile.service?.credentialsRequested
        screen: tile.QsWindow.window?.screen ?? null
        title: "Orla VPN Sign-in"
        color: tile.host.background
        implicitWidth: Math.min(426, tile.host.screenWidth - 24)
        implicitHeight: credentialFields.implicitHeight + 40

        function linearChannel(channel) {
            return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
        }
        readonly property color buttonFill: Qt.tint(tile.host.background, Qt.alpha(tile.host.accent, 0.94))
        readonly property real buttonLuminance: 0.2126 * linearChannel(buttonFill.r)
            + 0.7152 * linearChannel(buttonFill.g) + 0.0722 * linearChannel(buttonFill.b)
        readonly property color buttonInk: buttonLuminance > 0.179 ? "black" : "white"

        function submit() {
            if (!username.text || !password.text)
                return;
            tile.service.replyCredentials({username: username.text, password: password.text, remember: remember.checked});
        }
        onVisibleChanged: {
            if (visible) {
                Qt.callLater(() => username.forceActiveFocus());
            } else {
                username.clear();
                password.clear();
                remember.checked = false;
                if (tile.service?.flowOwner === panel && tile.service?.credentialsRequested)
                    tile.service.replyCredentials({cancel: true});
            }
        }
        ColumnLayout {
            id: credentialFields
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16
            Keys.onEscapePressed: tile.service.replyCredentials({cancel: true})

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                LockMark {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    radius: 11
                    tone: tile.host.accent
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Plain {
                        text: "Sign in to VPN"
                        font.pixelSize: 19
                        font.weight: Font.DemiBold
                    }
                    Plain {
                        text: panel.selected?.name || ""
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        color: tile.muted
                        font.pixelSize: 13
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Plain { text: "Username"; font.weight: Font.Medium }
                CredentialField {
                    id: username
                    Accessible.name: "VPN username"
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData
                    onAccepted: password.forceActiveFocus()
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Plain { text: "Password"; font.weight: Font.Medium }
                CredentialField {
                    id: password
                    Accessible.name: "VPN password"
                    echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    onAccepted: credentialDialog.submit()
                }
            }

            CheckBox {
                id: remember
                visible: !!tile.service?.canRemember
                Layout.fillWidth: true
                text: "Remember this login"
                Accessible.description: "Store this login in the system keyring."
                implicitHeight: Math.max(48, contentItem.implicitHeight + 14)
                padding: 10
                spacing: 9
                indicator: Rectangle {
                    implicitWidth: 17
                    implicitHeight: 17
                    x: remember.leftPadding
                    y: Math.round((remember.height - height) / 2)
                    radius: 4
                    color: remember.checked ? credentialDialog.buttonFill : "transparent"
                    border.color: remember.checked ? credentialDialog.buttonFill : Qt.alpha(tile.host.ink, 0.42)
                    Plain {
                        anchors.centerIn: parent
                        visible: remember.checked
                        text: "✓"
                        color: credentialDialog.buttonInk
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }
                }
                contentItem: ColumnLayout {
                    spacing: 2
                    anchors.left: parent.left
                    anchors.leftMargin: remember.leftPadding + remember.indicator.width + remember.spacing
                    anchors.right: parent.right
                    anchors.rightMargin: remember.rightPadding
                    anchors.verticalCenter: parent.verticalCenter
                    Plain { text: remember.text; font.weight: Font.Medium }
                    Plain {
                        text: "Store in the system keyring"
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: tile.muted
                        font.pixelSize: 11
                    }
                }
                background: Rectangle {
                    radius: 8
                    color: Qt.alpha(tile.host.ink, remember.hovered ? 0.075 : 0.045)
                    border.color: remember.visualFocus ? tile.host.accent : Qt.alpha(tile.host.ink, 0.10)
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(tile.host.ink, 0.13)
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                Action {
                    text: "Cancel"
                    implicitHeight: 38
                    horizontalPadding: 13
                    onClicked: tile.service.replyCredentials({cancel: true})
                }
                Action {
                    id: signIn
                    text: "Sign in"
                    enabled: !!username.text && !!password.text
                    implicitHeight: 38
                    implicitWidth: 104
                    contentItem: Plain {
                        text: signIn.text
                        color: signIn.enabled ? credentialDialog.buttonInk : tile.muted
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    opacity: 1
                    background: Rectangle {
                        radius: 7
                        color: signIn.enabled
                            ? Qt.tint(credentialDialog.buttonFill, Qt.alpha(credentialDialog.buttonInk, signIn.down ? 0.17 : signIn.hovered ? 0.08 : 0))
                            : Qt.alpha(tile.host.ink, 0.07)
                        border.color: signIn.visualFocus ? tile.host.ink : Qt.alpha(tile.host.ink, 0.12)
                    }
                    onClicked: credentialDialog.submit()
                }
            }
        }
    }

    PopupWindow {
        id: panel
        visible: false
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.host.vertical ? (tile.host.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: Math.min(detail ? 560 : 448, tile.host.screenWidth - 16)
        implicitHeight: Math.min(detail ? 410 : top.implicitHeight + list.implicitHeight + 42,
                                 tile.host.screenHeight - tile.host.extent - 12, 470)
        property bool showFlow: false
        readonly property bool detail: showFlow && !!tile.service?.flowRow
        readonly property var selected: tile.service?.flowRow
        readonly property string flowState: selected?.state || "disconnected"
        readonly property bool signingIn: flowState === "auth_required"
        readonly property bool tunnelUp: flowState === "connected"
        readonly property bool starting: tile.service?.flowAction === "connect" || flowState === "connecting"
        readonly property bool stopping: tile.service?.action === "disconnect" && tile.service?.actingOn === selected?.id
        readonly property color flowTone: tunnelUp ? tile.online : signingIn || starting || stopping ? tile.waiting
            : flowState === "failed" || tile.service?.flowError ? tile.danger : tile.muted
        function openFlow(id, connectNow) {
            tile.service.openFlow(id);
            if (tile.service.flowId !== id)
                return;
            tile.service.flowOwner = panel;
            showFlow = true;
            if (connectNow)
                tile.service.runFlow("connect");
        }
        Process {
            command: ["stdbuf", "-oL", "-eL", "openvpn3", "log", "--session-path", panel.selected?.session || ""]
            running: panel.visible && panel.detail && !!panel.selected?.session
            stdout: SplitParser { onRead: line => {
                if (panel.visible && panel.detail)
                    tile.service.appendLine(line);
            } }
            stderr: SplitParser { onRead: line => {
                if (panel.visible && panel.detail)
                    tile.service.appendLine(line);
            } }
        }
        property string removeId: ""
        property string manageId: ""
        property bool counted: false
        function openTerminal(action, id) {
            Quickshell.execDetached(["systemd-run", "--user", "--scope", "--quiet", "--collect", "--expand-environment=no",
                "--", "xdg-terminal-exec", "--", "python3", tile.service.helper, action, id]);
        }
        onVisibleChanged: {
            if (tile.service && counted !== visible) {
                counted = visible;
                tile.service.panels += visible ? 1 : -1;
            }
            if (!visible) {
                removeId = "";
                manageId = "";
            }
        }
        Component.onDestruction: if (counted && tile.service)
            tile.service.panels--
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: tile.host.background
            border.color: Qt.alpha(tile.host.ink, 0.20)
        }
        ColumnLayout {
            visible: !panel.detail
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10
            ColumnLayout {
                id: top
                Layout.fillWidth: true
                spacing: 7
                RowLayout {
                    Layout.fillWidth: true
                    LockMark { Layout.preferredWidth: 30; Layout.preferredHeight: 30 }
                    Plain {
                        text: "VPN Manager"
                        Layout.fillWidth: true
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                    }
                    RefreshButton {
                        ink: tile.host.ink
                        busy: tile.service?.refreshing ?? false
                        onClicked: tile.service.refresh()
                    }
                    Action {
                        text: "×"
                        Accessible.name: "Close"
                        implicitWidth: 30
                        onClicked: panel.visible = false
                    }
                }
                Plain {
                    visible: !!text
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: tile.danger
                    text: tile.service?.message || tile.service?.error ||
                        (tile.service?.available === false ? "Install OpenVPN 3 Linux to connect." : "")
                }
                RowLayout {
                    Layout.fillWidth: true
                    Plain {
                        text: tile.rows.length === 1 ? "1 OpenVPN profile" : tile.rows.length + " OpenVPN profiles"
                        Layout.fillWidth: true
                        font.pixelSize: 12
                        color: tile.muted
                    }
                    Action {
                        text: "Add profile…"
                        Accessible.name: "Add OpenVPN profile"
                        tone: tile.host.accent
                        emphasized: !tile.rows.length
                        enabled: !tile.service?.busy
                        onClicked: tile.service.run("add")
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Qt.alpha(tile.host.ink, 0.12)
                }
            }
            ScrollView {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                clip: true
                ColumnLayout {
                    id: list
                    width: scroll.availableWidth
                    spacing: 8
                    Plain {
                        visible: !tile.rows.length
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: tile.muted
                        text: "Add a trusted .ovpn or .conf file to configure a connection."
                    }
                    Repeater {
                        model: tile.rows
                        delegate: Pane {
                            id: profile
                            required property var modelData
                            readonly property bool active: modelData.state === "connected"
                            readonly property bool awaitingAuth: modelData.state === "auth_required"
                            readonly property bool canDisconnect: awaitingAuth || ["connected", "paused", "connecting"].includes(modelData.state)
                            readonly property bool idle: ["disconnected", "failed"].includes(modelData.state)
                            readonly property bool changing: tile.service.busy && tile.service.actingOn === modelData.id
                            readonly property bool managing: panel.manageId === modelData.id
                            readonly property color stateTone: active ? tile.online : modelData.state === "failed" ? tile.danger :
                                changing || awaitingAuth || ["connecting", "disconnecting"].includes(modelData.state) ? tile.waiting : tile.muted
                            readonly property string status: changing && tile.service.action === "disconnect" ? "Disconnecting…" :
                                ({connected: "Connected", paused: "Paused", connecting: "Connecting…", multiple: "Multiple sessions",
                                  auth_required: "Authentication required", disconnecting: "Disconnecting…", failed: "Connection failed", disconnected: "Disconnected"})[modelData.state]
                            Layout.fillWidth: true
                            padding: 11
                            background: Rectangle {
                                radius: 8
                                color: Qt.alpha(profile.active ? tile.online : tile.host.ink, profile.active ? 0.045 : 0.025)
                                border.color: Qt.alpha(profile.active ? tile.online : tile.host.ink, profile.active ? 0.22 : 0.12)
                            }
                            contentItem: ColumnLayout {
                                spacing: 8
                                RowLayout {
                                    Layout.fillWidth: true
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Plain {
                                            text: profile.modelData.name
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            font.pixelSize: 15
                                            font.weight: Font.DemiBold
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Rectangle {
                                                implicitWidth: 6; implicitHeight: 6; radius: 3
                                                color: profile.stateTone
                                            }
                                            Plain {
                                                text: profile.status
                                                color: profile.stateTone
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                    Action {
                                        visible: profile.canDisconnect || profile.idle
                                        enabled: !tile.service.busy && !tile.service.error && tile.service.available &&
                                            (!tile.service.flowBusy || tile.service.flowId === profile.modelData.id)
                                        text: profile.awaitingAuth ? "Sign in" : profile.canDisconnect ||
                                            (tile.service.flowBusy && tile.service.flowId === profile.modelData.id) ? "View connection" : "Connect"
                                        tone: tile.host.accent
                                        emphasized: profile.awaitingAuth || !profile.canDisconnect
                                        onClicked: panel.openFlow(profile.modelData.id, profile.idle && !tile.service.flowBusy)
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Plain {
                                        visible: profile.modelData.state === "multiple"
                                        text: "Manage these sessions with openvpn3 sessions-list."
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        font.pixelSize: 11
                                        color: tile.muted
                                    }
                                    Item { Layout.fillWidth: true }
                                    Action {
                                        text: profile.managing ? "Done" : "Manage"
                                        enabled: !tile.service.busy
                                        onClicked: {
                                            panel.manageId = profile.managing ? "" : profile.modelData.id;
                                            panel.removeId = "";
                                        }
                                    }
                                }
                                Flow {
                                    visible: profile.managing
                                    spacing: 6
                                    Layout.fillWidth: true
                                    Action {
                                        text: "Rename"
                                        enabled: !tile.service.busy
                                        onClicked: tile.service.run("rename", profile.modelData.id)
                                    }
                                    Action {
                                        text: "Forget saved login"
                                        visible: tile.service.keyringAvailable
                                        enabled: !tile.service.busy && !tile.service.flowBusy
                                        onClicked: tile.service.run("forget", profile.modelData.id)
                                    }
                                    Action {
                                        visible: profile.idle && !tile.service.flowBusy && panel.removeId !== profile.modelData.id
                                        enabled: !tile.service.busy
                                        text: "Remove"
                                        onClicked: panel.removeId = profile.modelData.id
                                    }
                                    Action {
                                        visible: panel.removeId === profile.modelData.id
                                        text: "Keep"
                                        onClicked: panel.removeId = ""
                                    }
                                    Action {
                                        visible: panel.removeId === profile.modelData.id
                                        enabled: !tile.service.busy && profile.idle
                                        text: "Remove profile"
                                        tone: tile.danger
                                        onClicked: {
                                            panel.removeId = "";
                                            tile.service.run("remove", profile.modelData.id);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        ColumnLayout {
            visible: panel.detail
            anchors.fill: parent
            anchors.margins: 14
            spacing: 11
            RowLayout {
                Layout.fillWidth: true
                Action {
                    text: "‹"
                    Accessible.name: "Back to VPN profiles"
                    implicitWidth: 30
                    onClicked: panel.showFlow = false
                }
                LockMark { Layout.preferredWidth: 30; Layout.preferredHeight: 30 }
                Plain {
                    text: panel.selected?.name || ""
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                }
                Action {
                    text: "×"
                    Accessible.name: "Close"
                    implicitWidth: 30
                    onClicked: panel.visible = false
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: statusContent.implicitHeight + 18
                radius: 9
                color: Qt.alpha(panel.flowTone, 0.07)
                border.color: Qt.alpha(panel.flowTone, 0.23)
                ColumnLayout {
                    id: statusContent
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 5
                    Plain {
                        Layout.fillWidth: true
                        color: panel.flowTone
                        font.weight: Font.DemiBold
                        text: panel.stopping ? "Disconnecting…" : panel.tunnelUp ? "Connected" :
                            tile.service?.credentialsRequested ? "Waiting for VPN credentials" :
                            panel.signingIn ? "Waiting for sign-in" : panel.starting ? "Connecting…" :
                            panel.flowState === "failed" || tile.service?.flowError ? "Connection interrupted" :
                            panel.flowState === "paused" ? "Paused" : panel.flowState === "multiple" ? "Multiple sessions" : "Disconnected"
                    }
                    Plain {
                        visible: !!text
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: tile.muted
                        font.pixelSize: 12
                        text: tile.service?.message || tile.service?.error || (panel.tunnelUp ? tile.service?.loginMessage || "" :
                            tile.service?.flowError || (panel.signingIn ?
                                tile.service?.browserOpened ? "Finish signing in in your browser. You can reopen the page below."
                                    : "Open the sign-in page to finish connecting."
                                : panel.starting ? "Establishing the VPN tunnel with OpenVPN 3." : ""))
                    }
                }
            }
            Plain {
                text: "Connection log"
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 48
                radius: 9
                color: Qt.alpha(tile.host.ink, 0.04)
                border.color: Qt.alpha(tile.host.ink, 0.12)
                ScrollView {
                    id: logScroll
                    anchors.fill: parent
                    anchors.margins: 5
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    clip: true
                    TextArea {
                        id: connectionLog
                        readOnly: true
                        selectByMouse: true
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        color: tile.host.ink
                        font.family: "monospace"
                        font.pixelSize: 11
                        padding: 6
                        background: null
                        placeholderText: panel.selected?.session ? "Waiting for new log events…" : "Log output appears here."
                        text: tile.service?.flowLines.join("\n") || ""
                        onTextChanged: {
                            const flick = logScroll.contentItem;
                            if (flick.atYEnd || flick.contentHeight - flick.height - flick.contentY < 36)
                                Qt.callLater(() => {
                                    flick.contentY = Math.max(0, flick.contentHeight - flick.height);
                                });
                        }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Action {
                    text: tile.service?.browserOpened ? "Reopen sign-in" : "Sign in"
                    visible: panel.signingIn && !tile.service?.credentialsRequested && !tile.service?.terminalNeeded
                    emphasized: true
                    tone: tile.host.accent
                    enabled: !tile.service.flowBusy && !tile.service.busy && !tile.service.error
                    onClicked: tile.service.runFlow("authenticate")
                }
                Action {
                    text: "Connect"
                    visible: ["disconnected", "failed"].includes(panel.flowState)
                    emphasized: true
                    tone: tile.host.accent
                    enabled: !tile.service.flowBusy && !tile.service.busy && !tile.service.error && tile.service.available
                    onClicked: tile.service.runFlow("connect")
                }
                Action {
                    text: panel.tunnelUp || panel.flowState === "paused" ? "Disconnect" : "Cancel connection"
                    visible: !!panel.selected?.session
                    enabled: !tile.service.busy && !tile.service.error && panel.flowState !== "disconnecting"
                    tone: tile.danger
                    onClicked: tile.service.run("disconnect", panel.selected.id)
                }
                Action {
                    text: "Continue in terminal"
                    visible: tile.service?.terminalNeeded && !panel.tunnelUp
                    enabled: !tile.service.flowBusy && !tile.service.busy
                    onClicked: panel.openTerminal(panel.signingIn ? "authenticate" : "connect", panel.selected.id)
                }
                Action {
                    text: "Logs in terminal"
                    visible: !!panel.selected?.session && !panel.signingIn
                    onClicked: panel.openTerminal("logs", panel.selected.id)
                }
            }
        }
    }
}
