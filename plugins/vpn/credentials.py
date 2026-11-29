"""Serve OpenVPN 3 credential requests over the widget's private process pipe."""

import json
import os
import re
import select
import shutil
import subprocess
import sys
import time
from contextlib import suppress


CONFIG_PATH = re.compile(r"/net/openvpn/v3/configuration/[A-Za-z0-9_]+")
FIELDS = ("username", "password")


def keyring(action, profile_id, value=None):
    tool = shutil.which("secret-tool")
    if not tool:
        return None
    args = [tool, action]
    if action == "store":
        args.append("--label=Orla VPN")
    return subprocess.run(
        [*args, "application", "orla-vpn", "profile", profile_id],
        input=value, stdin=subprocess.DEVNULL if value is None else None,
        capture_output=True, text=True, timeout=20,
    )


def forget(profile_id):
    try:
        result = keyring("clear", profile_id)
    except (OSError, subprocess.SubprocessError):
        raise ValueError("Could not access the system keyring.") from None
    if result and result.returncode != 0 and result.stderr.strip():
        raise ValueError("Could not remove the saved login from the system keyring.")


def login(value):
    if not isinstance(value, dict):
        return None
    if all(isinstance(value.get(field), str) and 0 < len(value[field]) <= 1024
           and not any(char in value[field] for char in "\x00\r\n")
           for field in FIELDS):
        return {field: value[field] for field in FIELDS}
    return None


def saved_login(profile_id):
    try:
        result = keyring("lookup", profile_id)
        return login(json.loads(result.stdout)) if result and result.returncode == 0 else None
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def emit(event, **data):
    print(json.dumps({"vpnEvent": event, **data}), flush=True)


def request_login():
    emit("credentials", canRemember=bool(shutil.which("secret-tool")))
    if not select.select([sys.stdin], [], [], 180)[0]:
        return None, False
    try:
        request = json.loads(sys.stdin.readline(16384))
    except ValueError:
        return None, False
    return login(request), isinstance(request, dict) and request.get("remember") is True


def start(client, path, profile_id, use_saved, dbus, api, open_browser):
    result = subprocess.run(
        [client, "config-import", "--config", str(path), "--name", str(path)],
        cwd=path.parent, capture_output=True, text=True, timeout=20,
        env=os.environ | {"LC_ALL": "C"},
    )
    config_path = CONFIG_PATH.search(result.stdout)
    if result.returncode or not config_path:
        raise ValueError("OpenVPN 3 could not import this profile. Check the file or try the terminal.")
    bus = dbus.SystemBus()
    config = api.ConfigurationManager(bus).Retrieve(config_path[0])
    try:
        session = api.SessionManager(bus).NewTunnel(config)
    except dbus.DBusException:
        with suppress(dbus.DBusException):
            config.Remove()
        raise

    keep_session = False
    try:
        emit("session")
        slots = session.FetchUserInputSlots()
        if slots:
            fields = {slot.GetVariableName(): slot for slot in slots
                      if slot.GetTypeGroup() == (api.ClientAttentionType.CREDENTIALS,
                                                  api.ClientAttentionGroup.USER_PASSWORD)}
            if set(fields) != set(FIELDS) or len(fields) != len(slots):
                return terminal_fallback()
            credentials = saved_login(profile_id) if use_saved else None
            from_keyring = credentials is not None
            remember = False
            if from_keyring:
                emit("usingSaved")
            else:
                credentials, remember = request_login()
                if not credentials:
                    emit("canceled")
                    return 0
            for field in FIELDS:
                fields[field].ProvideInput(credentials[field])
        else:
            credentials, from_keyring, remember = None, False, False

        session.Ready()
        session.Connect()
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            status = session.GetStatus()["minor"]
            if status == api.StatusMinor.CONN_CONNECTED:
                keep_session = True
                if remember and credentials:
                    try:
                        saved = keyring("store", profile_id, json.dumps(credentials))
                    except (OSError, subprocess.SubprocessError):
                        saved = None
                    emit("saved" if saved and saved.returncode == 0 else "saveFailed")
                return 0
            if status == api.StatusMinor.SESS_AUTH_URL:
                keep_session = True
                if remember:
                    emit("saveDeferred")
                open_browser(str(session.GetPath()))
                return 0
            if status == api.StatusMinor.CONN_AUTH_FAILED:
                emit("rejected")
                return 1
            if status in (api.StatusMinor.CONN_FAILED, api.StatusMinor.CONN_DISCONNECTED,
                          api.StatusMinor.CONN_DONE):
                raise ValueError("OpenVPN 3 could not establish the tunnel. Check the connection log.")
            if status == api.StatusMinor.CFG_REQUIRE_USER and session.FetchUserInputSlots():
                keep_session = True
                return terminal_fallback()
            time.sleep(0.4)
        raise ValueError("The VPN connection timed out.")
    except dbus.DBusException:
        raise ValueError("OpenVPN 3 could not complete the connection. Check the connection log.") from None
    finally:
        with suppress(dbus.DBusException):
            config.Remove()
        if not keep_session:
            with suppress(dbus.DBusException):
                session.Disconnect()


def terminal_fallback():
    emit("terminalNeeded")
    return 1
