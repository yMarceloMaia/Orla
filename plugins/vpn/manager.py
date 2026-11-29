"""Manage user-selected OpenVPN profiles without storing their contents."""

import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import uuid
from pathlib import Path


CONFIG = Path.home() / ".config/orla/vpn.json"
ID = re.compile(r"[a-f0-9]{32}")
SESSION_PATH = re.compile(r"/net/openvpn/v3/sessions/[A-Za-z0-9_]+")


def profiles():
    if not CONFIG.exists():
        return []
    data = json.loads(CONFIG.read_text())
    if not isinstance(data, list):
        raise ValueError("The VPN profile list is invalid.")
    return [
        row for row in data if isinstance(row, dict) and ID.fullmatch(str(row.get("id")))
        and isinstance(row.get("name"), str) and isinstance(row.get("path"), str)
    ]


def store(rows):
    temp = CONFIG.with_suffix(".tmp")
    with os.fdopen(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as output:
        json.dump(rows, output, ensure_ascii=False)
    temp.replace(CONFIG)


def profile_file(value):
    path = Path(value).expanduser().resolve(strict=True)
    if not path.is_file() or path.suffix.lower() not in (".ovpn", ".conf"):
        raise ValueError("Choose an OpenVPN .ovpn or .conf file.")
    if any(char in str(path) for char in "\n\r"):
        raise ValueError("The profile path contains unsupported characters.")
    return path


def session_state(status):
    status = status.lower()
    if status == "web authentication required to connect" or "configuration requires user input" in status:
        return "auth_required"
    if status.startswith("connection, client connected"):
        return "connected"
    if "paused" in status:
        return "paused"
    if "disconnecting" in status:
        return "disconnecting"
    if any(word in status for word in ("failed", "disconnected", "timeout", "done", "stopped")):
        return "failed"
    return "connecting"


def parse_sessions(output):
    sessions = {}
    blocks = re.split(r"^ +Path: ", output, flags=re.MULTILINE)
    for block in blocks[1:]:
        session, _, details = block.partition("\n")
        if not SESSION_PATH.fullmatch(session.strip()):
            continue
        name = re.search(r"^ +Config name: (.+)$", details, re.MULTILINE)
        if not name:
            continue
        # session-start imports a temporary configuration and keeps its original
        # filename as the session name after the configuration object is removed.
        name = name[1].removesuffix("  (Config not available)")
        state = re.search(r"^ +Status: (.*)$", details, re.MULTILINE)
        sessions.setdefault(name, []).append((session.strip(), session_state(state[1] if state else "")))
    return sessions


def list_sessions(client):
    result = subprocess.run(
        [client, "sessions-list"], capture_output=True, text=True, errors="replace",
        timeout=10, env=os.environ | {"LC_ALL": "C"},
    )
    if result.returncode or not (result.stdout.strip() == "No sessions available" or
                                re.search(r"^ +Path: ", result.stdout, re.MULTILINE)):
        raise ValueError("OpenVPN 3 sessions could not be read. Check that its services are available.")
    return parse_sessions(result.stdout)


def profile_session(row, sessions):
    entries = sessions.get(row["path"], [])
    live = [(path, state) for path, state in entries if state != "failed"]
    if len(live) > 1:
        return None, "multiple"
    if live:
        return live[0]
    return None, "failed" if entries else "disconnected"


def find_profile(profile_id):
    row = next((row for row in profiles() if row["id"] == profile_id), None)
    if row is None:
        raise ValueError("This VPN profile is no longer available.")
    return row


def vpn_client():
    client = shutil.which("openvpn3")
    if not client:
        raise ValueError("Install OpenVPN 3 Linux to connect.")
    return client


def auth_request(client, session):
    result = subprocess.run(
        [client, "session-auth"], capture_output=True, text=True, errors="replace",
        timeout=10, env=os.environ | {"LC_ALL": "C"},
    )
    if result.returncode:
        raise ValueError("OpenVPN 3 could not read pending authentication requests.")
    # The listing can include login URLs. Extract only the request ID for this session.
    for block in re.split(r"^ +Path: ", result.stdout, flags=re.MULTILINE)[1:]:
        path, _, details = block.partition("\n")
        if path.strip() == session:
            request = re.search(r"^ *Auth Request: +([1-9][0-9]*) *$", details, re.MULTILINE)
            if request:
                return request[1]
    raise ValueError("This authentication request is no longer pending. Refresh the widget.")


def start_panel(client, path, profile_id, use_saved):
    try:
        import dbus
        import openvpn3
    except ImportError:
        return None
    import credentials
    def open_browser(session):
        try:
            command = [client, "session-auth", "--auth-req", auth_request(client, session)]
            result = subprocess.run(command, stdin=subprocess.DEVNULL, timeout=15)
            if result.returncode:
                credentials.emit("browserFailed")
        except (OSError, ValueError, subprocess.SubprocessError):
            credentials.emit("browserFailed")

    try:
        return credentials.start(client, path, profile_id, use_saved, dbus, openvpn3, open_browser)
    except dbus.DBusException:
        raise ValueError("OpenVPN 3 could not start the session. Check the connection log.") from None


def terminal(operation, profile_id, embedded=False, use_saved=True):
    row = find_profile(profile_id)
    client = vpn_client()
    command_prefix = ["stdbuf", "-oL", "-eL"] if embedded else []
    input_stream = subprocess.DEVNULL if embedded else None
    if operation == "connect":
        path = profile_file(row["path"])
        with CONFIG.with_name(f"vpn-{profile_id}.lock").open("a") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ValueError("A connection is already starting for this profile.") from None
            _, state = profile_session(row, list_sessions(client))
            if state not in ("disconnected", "failed"):
                raise ValueError("This profile already has an OpenVPN 3 session.")
            if embedded:
                result = start_panel(client, path, profile_id, use_saved)
                if result is not None:
                    return result
            command = [*command_prefix, client, "session-start", "--config", str(path)]
            if embedded:
                command.extend(("--timeout", "60"))
            return subprocess.call(command, cwd=path.parent, stdin=input_stream)
    session, state = profile_session(row, list_sessions(client))
    if operation == "authenticate":
        if not session or state != "auth_required":
            raise ValueError("No single session is waiting for authentication.")
        command = [*command_prefix, client, "session-auth", "--auth-req", auth_request(client, session)]
        result = subprocess.call(command, stdin=input_stream)
        if result == 0:
            print("Complete authentication in your browser or follow the instructions above.", flush=True)
        return result
    if not session:
        raise ValueError("No single active session is available for live logs.")
    print("Following new OpenVPN 3 log events. The terminal may stay quiet until an event occurs. Press Ctrl+C to close.", flush=True)
    return subprocess.call([client, "log", "--session-path", session])


def dialog(*args):
    return subprocess.run(["zenity", *args], capture_output=True, text=True)


def update(operation, selected=None):
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    with CONFIG.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        rows = profiles()
        if operation == "add":
            path = profile_file(selected)
            if any(row["path"] == str(path) for row in rows):
                return
            rows.append({"id": uuid.uuid4().hex, "name": path.stem[:100], "path": str(path)})
        else:
            profile_id, name = selected
            row = next((row for row in rows if row["id"] == profile_id), None)
            if row is None:
                raise ValueError("This VPN profile is no longer available.")
            if operation == "rename":
                row["name"] = name
            else:
                client = shutil.which("openvpn3")
                if client and profile_session(row, list_sessions(client))[1] not in ("disconnected", "failed"):
                    raise ValueError("Disconnect this profile before removing it.")
                from credentials import forget
                forget(profile_id)
                rows.remove(row)
        store(rows)


def dispatch(operation, arg=""):
    if operation == "status":
        client = shutil.which("openvpn3")
        rows = profiles()
        sessions = list_sessions(client) if client and rows else {}
        return {
            "rows": [
                {"id": row["id"], "name": row["name"], "session": session, "state": state}
                for row in rows for session, state in [profile_session(row, sessions)]
            ],
            "available": bool(client),
            "keyringAvailable": bool(shutil.which("secret-tool")),
        }
    if operation == "add":
        selected = dialog("--file-selection", "--title=Add a trusted OpenVPN profile",
                          "--file-filter=OpenVPN profiles | *.ovpn *.OVPN *.conf *.CONF")
        if selected.returncode == 0 and selected.stdout.strip():
            update("add", selected.stdout.rstrip("\n"))
        return {}
    if operation == "register":
        update("add", arg)
        return {}

    row = find_profile(arg)
    if operation == "rename":
        selected = dialog("--entry", "--title=Rename VPN profile", "--text=Profile name", "--entry-text=" + row["name"])
        name = selected.stdout.strip()
        if selected.returncode == 0 and name:
            update("rename", (arg, name[:100]))
        return {}
    if operation == "remove":
        update("remove", (arg, ""))
        return {}

    if operation == "forget":
        from credentials import forget
        forget(arg)
        return {"message": "Saved login cleared."}

    if operation != "disconnect":
        raise ValueError("Unknown VPN operation.")
    client = vpn_client()
    session, state = profile_session(row, list_sessions(client))
    if not session or state == "disconnecting":
        raise ValueError("No single active session is available to disconnect.")
    result = subprocess.run(
        [client, "session-manage", "--path", session, "--disconnect"],
        capture_output=True, timeout=15,
    )
    if result.returncode:
        raise ValueError("OpenVPN 3 could not disconnect. Refresh the session and try again.")
    return {}


def interrupt(*_):
    raise KeyboardInterrupt


if __name__ == "__main__":
    operation = sys.argv[1] if len(sys.argv) > 1 else ""
    embedded = operation in ("panel-connect", "panel-authenticate")
    if embedded or operation in ("connect", "authenticate", "logs"):
        if embedded:
            signal.signal(signal.SIGTERM, interrupt)
        result = 1
        try:
            result = terminal(operation.removeprefix("panel-"), sys.argv[2], embedded=embedded,
                              use_saved="--skip-saved" not in sys.argv[3:])
            if embedded or (result == 0 and operation != "authenticate"):
                sys.exit(result)
        except KeyboardInterrupt:
            sys.exit(130)
        except ValueError as error:
            print(error, file=sys.stderr)
        except (OSError, subprocess.SubprocessError):
            print("The OpenVPN 3 operation could not be completed.", file=sys.stderr)
        if not embedded and sys.stdin.isatty():
            try:
                input("Press Enter to close.")
            except (EOFError, KeyboardInterrupt):
                pass
        sys.exit(result)
    try:
        print(json.dumps(dispatch(*sys.argv[1:])))
    except ValueError as error:
        print(json.dumps({"error": str(error) if not isinstance(error, (json.JSONDecodeError, UnicodeError)) else "The VPN configuration could not be read."}))
    except (OSError, subprocess.SubprocessError):
        print(json.dumps({"error": "The VPN operation could not be completed. Check that the profile file and system tools are available."}))
