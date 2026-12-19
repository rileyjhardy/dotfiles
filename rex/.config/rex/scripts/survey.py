"""Print every hs-backend checkout of the repo in argv[1] as JSON."""
import json, os, socket, subprocess, sys
from concurrent.futures import ThreadPoolExecutor


def git(path, *args):
    r = subprocess.run(["git", "-C", path, *args], capture_output=True, text=True)
    return r.stdout.rstrip("\n") if r.returncode == 0 else ""


def ports(path):
    found = {"WEB_PORT": 3000, "VITE_PORT": 3036}
    try:
        with open(f"{path}/.env.local") as f:
            for line in f:
                key, _, value = line.strip().partition("=")
                if key in found and value.isdigit():
                    found[key] = int(value)
    except OSError:
        pass
    return found["WEB_PORT"], found["VITE_PORT"]


def listening(port):
    with socket.socket() as s:
        s.settimeout(1)
        return s.connect_ex(("127.0.0.1", port)) == 0


def survey(path):
    web, vite = ports(path)
    return {
        "path": path,
        "name": os.path.basename(path),
        "main": path == checkouts[0],
        "branch": git(path, "branch", "--show-current"),
        "head": git(path, "rev-parse", "--short", "HEAD"),
        "dirty": len(git(path, "status", "--porcelain").splitlines()),
        "ahead": int(git(path, "rev-list", "--count", "origin/dev..HEAD") or 0),
        "unpushed": int(git(path, "rev-list", "--count", "HEAD", "--not", "--remotes") or 0),
        "committed": int(git(path, "log", "-1", "--format=%ct") or 0),
        "web_port": web,
        "vite_port": vite,
        "running": listening(web),
    }


listing = git(sys.argv[1], "worktree", "list", "--porcelain").splitlines()
checkouts = [line[9:] for line in listing if line.startswith("worktree ")]
wanted = [p for p in checkouts if os.path.basename(p).startswith("hs-backend") and os.path.isdir(p)]
with ThreadPoolExecutor(8) as pool:
    print(json.dumps(list(pool.map(survey, wanted))))
