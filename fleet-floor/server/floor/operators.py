"""The floor's operator logins: one per person, not one shared password (#923).

The file is `crew operator add|rm|list`'s (shared/lib/host/operators.sh), one
login per line:

    <name>:scrypt:<n>:<r>:<p>:<salt, base64>:<hash, base64>

in the service's data dir by default (/var/lib/crew/floor-operators), owned by
the service account, mode 0600. It holds no password, only scrypt hashes.

Once it names one login, the floor answers to those logins and to nothing else:
the shared CREW_FLOOR_USER/CREW_FLOOR_PASS stops opening it, which is the point
(removing a person is removing their line, not rotating a password two people
share). With no file, or an empty one, the shared login is what it always was.

A fleet's child floor never reads this file: it answers only the front, with the
token only the front holds, and takes the operator's name from the front.

Two costs are kept small:
- scrypt is deliberately slow, and the page sends several requests a second,
  so a login that verified is remembered (by a digest of user:password, never
  the password) until the file changes;
- a guesser is slowed: five failures from one address within a minute and that
  address is refused for the rest of the minute, before any hash is computed.
"""

import base64
import hashlib
import hmac
import os
import re
import threading
import time

RE_NAME = re.compile(r"^[a-z][a-z0-9._-]{0,31}$")
FAILS_PER_MINUTE = int(os.environ.get("CREW_FLOOR_AUTH_FAILS", "5"))
_lock = threading.Lock()
_state = {"path": None, "mtime": None, "logins": {}, "ok": {}}
_fails = {}


def operators_path():
    """CREW_FLOOR_OPERATORS, else <data dir>/floor-operators — the same
    resolution the CLI makes."""
    explicit = os.environ.get("CREW_FLOOR_OPERATORS")
    if explicit:
        return explicit
    from floor.fleets import service_conf_value
    data = os.environ.get("CREW_DATA_DIR") or service_conf_value("CREW_DATA_DIR") or "/var/lib/crew"
    return os.path.join(data, "floor-operators")


def _parse(text):
    logins = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(":")
        if len(parts) != 7 or parts[1] != "scrypt" or not RE_NAME.match(parts[0]):
            continue
        try:
            n, r, p = int(parts[2]), int(parts[3]), int(parts[4])
            salt, digest = base64.b64decode(parts[5]), base64.b64decode(parts[6])
        except (ValueError, TypeError):
            continue
        logins[parts[0]] = (n, r, p, salt, digest)
    return logins


def _load():
    """The logins as the file holds them now; re-read when it changes. The
    remembered verifications go with the old file: a removed line, or a changed
    password, takes effect on the next request."""
    path = operators_path()
    try:
        st = os.stat(path)
        key = (st.st_mtime_ns, st.st_size, st.st_ino)
    except OSError:
        key = None
    with _lock:
        if _state["path"] == path and _state["mtime"] == key:
            return _state["logins"]
        logins = {}
        if key is not None:
            try:
                with open(path, encoding="utf-8") as f:
                    logins = _parse(f.read())
            except OSError:
                logins = {}
        _state.update(path=path, mtime=key, logins=logins, ok={})
        return logins


def active():
    """True when the file names at least one login: the floor answers to those."""
    return bool(_load())


def names():
    return sorted(_load())


def throttled(addr, now=None):
    now = now or time.time()
    with _lock:
        recent = [t for t in _fails.get(addr, []) if now - t < 60]
        _fails[addr] = recent
        return len(recent) >= FAILS_PER_MINUTE


def note_failure(addr, now=None):
    with _lock:
        _fails.setdefault(addr, []).append(now or time.time())


def verify(user, password):
    """The login's name when USER:PASSWORD is one of the file's, else None."""
    logins = _load()
    rec = logins.get(user)
    if rec is None:
        return None
    memo = hashlib.sha256(("%s:%s" % (user, password)).encode("utf-8")).hexdigest()
    with _lock:
        if _state["ok"].get(memo) == user:
            return user
    n, r, p, salt, digest = rec
    try:
        got = hashlib.scrypt(password.encode("utf-8"), salt=salt, n=n, r=r, p=p,
                             dklen=len(digest), maxmem=128 * 1024 * 1024)
    except (ValueError, MemoryError):
        return None
    if not hmac.compare_digest(got, digest):
        return None
    with _lock:
        _state["ok"][memo] = user
    return user
