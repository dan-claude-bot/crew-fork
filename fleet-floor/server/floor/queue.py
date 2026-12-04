"""Needs you (#943): one queue for everything that waits on the operator.

The foreman's data plane, built before the foreman (0.1.5 speaks it). Three
sources, merged newest first:

  planner   its open proposals (issues labelled `proposal`, not `approved`)
  mechanic  its remedies waiting for approval (labelled `remedied`, not
            `approved` or `done`) — only under MECHANIC_AUTONOMY=propose
  sentinel  the instruments' open findings that need a human, unless an
            operator dismissed that opening of it

Approve labels the issue `approved` (the chair or the host carries it out on
its next tick); Dismiss acknowledges a finding until it clears and opens again.
Every read and write goes through the CLI or the engine's App, as the rest of
the floor does; nothing here decides anything.
"""

import json
import os
import subprocess
import time

from floor import engine, planner as host_planner
from floor.fleets import list_fleets
from floor.roster import CONFIG_DIR, CREW_ROOT

CLI = os.environ.get("CREW_FLOOR_CREW_CLI") or os.path.join(CREW_ROOT, "cli", "crew")


def _cli_json(args):
    env = dict(os.environ)
    if CONFIG_DIR:
        env["CREW_CONFIG_DIR"] = CONFIG_DIR
    try:
        p = subprocess.run(["bash", CLI] + args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, env=env, timeout=60, start_new_session=True)
        return json.loads(p.stdout.decode("utf-8", "replace") or "null")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def _chair_home(chair):
    for fid, d in list_fleets():
        if fid == chair:
            try:
                with open(os.path.join(d, "repos.txt"), encoding="utf-8") as f:
                    for line in f:
                        tok = line.split("#", 1)[0].split()
                        if tok:
                            return tok[0]
            except OSError:
                return None
    return None


def _state_dir():
    pol = _cli_json(["policy", "--json"]) or {}
    sd = pol.get("sched_dir") or ""
    return os.path.dirname(sd) if sd else ""


def _acks(state):
    try:
        with open(os.path.join(state, "sentinel", "acks.json"), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def snapshot():
    items, errors = [], []
    pl = host_planner.snapshot()
    for p in pl.get("proposals") or []:
        items.append({"source": "planner", "kind": "proposal", "ref": p["number"], "repo": pl.get("home"),
                      "title": p["title"], "url": p["url"], "at": p["updated"], "actions": ["approve"]})
    if pl.get("error"):
        errors.append("planner: " + pl["error"])
    home = _chair_home("mechanic")
    if home:
        try:
            tok = engine.token_for(home.split("/", 1)[0])
            st, js = engine._request("GET", "/repos/%s/issues?labels=remedied&state=open&per_page=30" % home, bearer=tok)
            if st == 200 and isinstance(js, list):
                for i in js:
                    names = [l.get("name") for l in i.get("labels") or []]
                    if "approved" in names or "done" in names:
                        continue
                    items.append({"source": "mechanic", "kind": "remedy", "ref": i["number"], "repo": home,
                                  "title": i.get("title") or "", "url": i.get("html_url") or "",
                                  "at": i.get("updated_at") or "", "actions": ["approve"]})
            else:
                errors.append("mechanic: %s's remedies unreadable (%s)" % (home, st))
        except engine.EngineError as e:
            errors.append("mechanic: %s" % e)
    state = _state_dir()
    acks = _acks(state) if state else {}
    for f in _cli_json(["sentinel", "--json"]) or []:
        if not f.get("needs_human") or acks.get(f["id"]) == f.get("since"):
            continue
        items.append({"source": "sentinel", "kind": f.get("severity", "warn"), "ref": f["id"],
                      "title": f.get("what", f["id"]), "url": "", "at": f.get("since", ""),
                      "actions": ["dismiss"]})
    items.sort(key=lambda x: x.get("at") or "", reverse=True)
    return {"items": items, "errors": errors, "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}


def approve(source, ref, actor):
    if source == "planner":
        return host_planner.approve(ref, actor)
    if source == "mechanic":
        home = _chair_home("mechanic")
        if not home:
            return 404, {"ok": False, "error": "no mechanic on this host (crew mechanic init)"}
        return host_planner.approve(ref, actor, repo=home)
    return 400, {"ok": False, "error": "only a planner proposal or a mechanic remedy is approved"}


def dismiss(ref, actor):
    state = _state_dir()
    if not state:
        return 500, {"ok": False, "error": "the host's state directory is unreadable"}
    found = {f["id"]: f for f in (_cli_json(["sentinel", "--json"]) or [])}
    if ref not in found:
        return 404, {"ok": False, "error": "no open finding %r" % (ref,)}
    acks = _acks(state)
    acks[ref] = found[ref].get("since")
    os.makedirs(os.path.join(state, "sentinel"), exist_ok=True)
    with open(os.path.join(state, "sentinel", "acks.json"), "w", encoding="utf-8") as f:
        json.dump(acks, f, sort_keys=True)
    try:
        with open(os.path.join(state, "sentinel", "log.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps({"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                                "event": "dismissed", "id": ref, "by": actor or "-"}) + "\n")
    except OSError:
        pass
    return 200, {"ok": True}


def spend():
    return _cli_json(["usage", "--json"]) or {"error": "crew usage --json gave no answer"}


def sentinel():
    return {"findings": _cli_json(["sentinel", "--json"]) or []}


def pressure(hours=24):
    """The Host tab's Pressure panel (#945-#947): `crew pressure --json`."""
    return _cli_json(["pressure", "--json", "--hours", str(hours)]) or {"error": "crew pressure --json gave no answer"}


def flow():
    """The Pressure panel's flow table (#948): `crew flow --json`, cached 15 min."""
    return _cli_json(["flow", "--json"]) or {"error": "crew flow --json gave no answer"}
