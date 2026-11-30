"""The host's room, from the console (#922).

`crew host --json`, run against the fleet definition this floor serves: the
host's CPUs, memory and storage pool beside what every box this account can
see is allotted, each member's size as its roster line asks it, and the
presets a resize offers. One implementation of the reading — the CLI's
(shared/lib/host/size.sh) — so the page and `crew host` cannot disagree.

Cached for HOST_CACHE_S: the reading asks `box info` once per box, and the
member page polls.
"""

import json
import os
import subprocess
import threading
import time

from floor.roster import CONFIG_DIR, CREW_ROOT, ROSTER

CLI = os.environ.get("CREW_FLOOR_CREW_CLI") or os.path.join(CREW_ROOT, "cli", "crew")
HOST_TIMEOUT_S = 120
HOST_CACHE_S = int(os.environ.get("CREW_FLOOR_HOST_CACHE_S", "20"))
_lock = threading.Lock()
_cache = {"at": 0.0, "body": None}


def host_snapshot(fresh=False):
    """The reading, or {"error": …} when the CLI could not give one."""
    with _lock:
        if not fresh and _cache["body"] is not None and time.time() - _cache["at"] < HOST_CACHE_S:
            return _cache["body"]
    env = dict(os.environ)
    if CONFIG_DIR:
        env["CREW_CONFIG_DIR"] = CONFIG_DIR
    # The roster this floor serves, so a member here is a member there.
    env["CREW_ROSTER"] = ROSTER
    try:
        p = subprocess.run(["bash", CLI, "host", "--json"], stdin=subprocess.DEVNULL,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
                           timeout=HOST_TIMEOUT_S, start_new_session=True)
    except subprocess.TimeoutExpired:
        return {"error": "crew host did not finish within %ds" % HOST_TIMEOUT_S}
    except OSError as e:
        return {"error": "crew host could not run: %s" % e}
    if p.returncode != 0:
        err = p.stderr.decode("utf-8", "replace").strip().splitlines()
        return {"error": (err[-1] if err else "crew host exited %d" % p.returncode)}
    try:
        body = json.loads(p.stdout.decode("utf-8", "replace"))
    except ValueError:
        return {"error": "crew host --json did not answer JSON"}
    with _lock:
        _cache["at"], _cache["body"] = time.time(), body
    return body


def invalidate():
    """A resize finished: the next read asks the host again."""
    with _lock:
        _cache["at"] = 0.0
