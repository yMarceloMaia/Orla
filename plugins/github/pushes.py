"""Find recent local GitHub pushes and resolve their pull request links."""

import json
import os
import re
import sqlite3
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote

ORLA = Path(__file__).resolve().parents[2]
REPO = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+")
PUSH = re.compile(rb" [0-9a-f]{40,64} .+ (\d+) [+-]\d{4}\tupdate by push$")


def projects():
    state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    database = state / "orla/projects/registry.sqlite"
    yield ORLA
    if database.is_file():
        with sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True, timeout=1) as db:
            for (path,) in db.execute("SELECT path FROM projects"):
                yield Path(path)


def git(path, *args):
    result = subprocess.run(["git", "-C", str(path), *args], capture_output=True, text=True, timeout=3)
    return result.stdout.strip() if result.returncode == 0 else ""


def repository(url):
    match = re.fullmatch(r"(?:https://github\.com/|ssh://git@github\.com/|git@github\.com:)([^/]+/[^/]+?)(?:\.git)?/?", url)
    return match[1] if match and REPO.fullmatch(match[1]) else ""


def latest_push(file, limit):
    try:
        if not file.is_file() or file.stat().st_mtime < limit:
            return None
        with file.open("rb") as stream:
            size = stream.seek(0, os.SEEK_END)
            stream.seek(max(0, size - 4096))
            lines = stream.read().splitlines()
        match = PUSH.search(lines[-1]) if lines else None
        timestamp = int(match[1]) if match else 0
        return timestamp if timestamp >= limit else None
    except OSError:
        return None


def scan(excluded):
    limit = time.time() - 48 * 3600
    candidates = {}
    visited = set()
    for root in projects():
        if not (root / ".git").exists():
            continue
        try:
            directory = git(root, "rev-parse", "--path-format=absolute", "--git-common-dir")
            if not directory or directory in visited:
                continue
            visited.add(directory)
            refs = Path(directory) / "logs/refs/remotes"
            for remote in git(root, "remote").splitlines():
                pushes = [(file, when) for file in (refs / remote).rglob("*")
                          if (when := latest_push(file, limit)) is not None]
                if not pushes:
                    continue
                repo = repository(git(root, "remote", "get-url", "--push", "--", remote))
                if not repo or repo.split("/")[0].lower() == excluded.lower():
                    continue
                for file, when in pushes:
                    branch = file.relative_to(refs / remote).as_posix()
                    if branch != "HEAD":
                        key = (repo, branch)
                        candidates[key] = max(when, candidates.get(key, 0))
        except (OSError, subprocess.SubprocessError):
            continue
    return [{"repo": repo, "branch": branch, "time": when}
            for (repo, branch), when in sorted(candidates.items(), key=lambda entry: (-entry[1], entry[0]))[:6]]


def api(endpoint, *fields):
    command = ["gh", "api", "--hostname", "github.com", "--method", "GET", endpoint]
    for field in fields:
        command.extend(["-f", field])
    result = subprocess.run(command, capture_output=True, text=True, timeout=6, check=True)
    return json.loads(result.stdout)


def suggestions(candidates, excluded):
    found = []
    metadata = {}
    for candidate in candidates[:6]:
        repo, branch = candidate["repo"], candidate["branch"]
        if not REPO.fullmatch(repo) or not branch or len(branch) > 255:
            continue
        try:
            if repo not in metadata:
                metadata[repo] = api("repos/" + repo)
            source = metadata[repo]
            target = source.get("parent") or source
            base_repo = target["full_name"]
            base = target["default_branch"]
            if not REPO.fullmatch(base_repo) or base_repo.split("/")[0].lower() == excluded.lower():
                continue
            same_repo = base_repo.lower() == repo.lower()
            if same_repo and branch == base:
                continue
            head = repo.split("/")[0] + ":" + branch
            if api(f"repos/{base_repo}/pulls", "state=open", "head=" + head, "per_page=1"):
                continue
            comparison = quote(base, safe="") + "..." + quote(branch if same_repo else head, safe=":")
            if api(f"repos/{base_repo}/compare/{comparison}", "per_page=1").get("ahead_by", 0) > 0:
                found.append({"repo": base_repo, "branch": branch,
                              "url": f"https://github.com/{base_repo}/compare/{comparison}?quick_pull=1"})
            if len(found) == 3:
                break
        except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
            continue
    return found


if __name__ == "__main__":
    try:
        operation, excluded = sys.argv[1:3]
        payload = scan(excluded) if operation == "scan" else suggestions(json.loads(sys.argv[3]), excluded)
    except (OSError, sqlite3.Error, ValueError, IndexError, TypeError, KeyError):
        payload = []
    print(json.dumps(payload))
