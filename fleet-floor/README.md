# Fleet Floor

A live-ops view of the `heavy-duty/crew` fleet. Two levels in one self-contained,
dependency-free `index.html` — no build tools, no network, no external assets (its three faces, Chakra Petch and IBM Plex Sans and Mono, are inlined by `build.sh` from `src/fonts/`, SIL Open Font License):

- **God-view floor** — the fleet as a **conference call**: a vertically
  scrolling grid, one **webcam tile per box**. Each unit faces the camera in
  close-up over a static, defocused backdrop in its role's colour (builder /
  reviewer / triage), under an AR overlay of the facts an operator scans for:
  state, uptime, **idle time over the last 24h**, queue depth, signal, a
  **heartbeat trace** that flatlines with the box, the open session's timer and
  a live **caption** naming the work item being handled, and a **party-frame
  bar** chosen by its state (a run's progress, its disk, or its signal). The portrait in each
  tile is a **deterministic still** — built once per (unit, state, size) at a
  per-unit canonical time, on a supersampled sprite pass so every vendor lands
  at the same effective resolution — animated at composite time by a sub-pixel
  bob in the sprite's own rhythm, with a rare **glitch grammar** (displaced
  slices, chroma splits, block smears) carrying the webcam fiction. Motion is
  continuous; lag is performed, never rendered by accident (#226).
- **Agent console** — click any unit to zoom into its full room, framed as the
  member's own HUD.

### The HUD (#930)

Both levels are an RTS HUD over their canvas: a **console** docked along the
bottom, and a **dock** on the right. The console is three plates, and it stays
put whatever is open, so health is always in view:

- the **map** (left): on the Call, every seat as a square coloured by state,
  with the scrolled window outlined, and a click opens a seat; on the Cell,
  the **party**, every member by role, with `[` `]` to step;
- the **info plate** (middle): on the Call, the fleet and its switcher, the
  clock, the fleet's **status effects** (silent, limited, disarmed, resize
  pending…), the machine's CPU, memory and pool as segmented bars, and the
  state counters; on the Cell, the member's portrait, name and state, its
  vitals as bars, what it is on **now** against its usual session length,
  and its status effects (logins, engine integrity, model, pending resize,
  paused, stuck…);
- the **command card** (right): the tabs and actions by key, as below.

The dock holds, on the Call, the **board** (who is doing what, then what is
queued) and the **activity** feed, newest first; on the Cell, the member's
**quest log** and its **recent** sessions (a click opens the transcript).
Every Call's dock opens on **Needs you** (#943): the planner's proposals, the
mechanic's remedies waiting for approval and the sentinel's findings that need
a person, one list with **Approve** or **Dismiss**, and the planner's latest
decision under it. The fleet switcher lists the planner first, apart from the project
fleets; its own page is its Cell, where it wears **ADMIRAL** — the leader
prototype (`dev/prototypes/leader/`) ported as `buildAdmiral()`, a role droid in
command brass with no vendor colour, on its FLAG-1 bridge. The fleet switcher
lists every chair (#941, #942): the sentinel wears **SQUIDDY** in the static
gallery (`dev/prototypes/sentinel/`), and the mechanic claude's droid until its
own art lands. The Host tab adds **Sentinel** (the open findings) and **Spend**
(tokens and cost by fleet, member, role and account, and each account's limit
history); a member's Cell and the Call's plate carry their own spend.

The seats lay themselves out by count: a gallery, then a grid, then smaller
tiles that scroll; past sixteen, **squads** by role, with the grid one toggle
away. An empty seat adds a member. **Focus** puts the working members on stage
and the rest in a strip. On the Cell, the room's **props** are shortcuts into
their tabs.

A tab opens in the **panel** on the right, in place of the dock, over the
scene, which stays live.
Every tab is an address:

| Keys | The Call | The Cell |
|------|----------|----------|
| `1`–`5` / `1`–`7` | Crew `#/members`, Repositories `#/repositories`, Vault `#/credentials`, Host `#/host` (the machine, every box, the host's **Policy**, editable, and **The queue**), Jobs `#/jobs` | Live, Health, Size, Logins, Scope, Settings, Logs — `#/m/<box>/<tab>` |
| letters | `S` Start all, `X` Stop all, `N` Wake silent, `U` Up, `D` Down | `P` Pause/Resume, `R` Restart, `M` Message |
| moving | `←` `→` pick a seat, `Enter` opens it, `F` focus, `G` grid or squads | `[` `]` previous / next member |
| `Esc` | closes the panel | closes the panel, then back to the Call |

`#/m/<box>` is the Cell itself, and #870's `#/member/<box>` opens its
Settings. On a phone (under ~700px) the same page is a simpler list: every
member with its bar and state, the board, Start all / Stop all, and for one
member its bars, effects, quest log and Pause / Stop / Restart / Logs. Sizes,
logins, the vault and repositories stay on the desktop, and the phone says so.

The four vendors render as distinct units — **claude** an armored humanoid,
**codex** a 6-legged spider, **grok** a floating astronaut, **kimi** a hovering
screen-face drone — each with idle / working / offline states.

## Run it

Two modes, and the page picks between them itself at load.

### LIVE — the real fleet, on `IP:PORT`

```sh
crew floor                       # → http://<host-ip>:8420/, prints the password
crew floor --port 9000 --user dan --pass hunter2
crew floor --local               # loopback only
```

Run it **on the box host**, over an **operator fleet definition**. It serves the
page and polls every roster box every 60s, and the badge turns green **LIVE**.

The grid draws what is **deployed**, not what is **declared** (#204). A roster
written ahead of provisioning is a full floor of boxes that do not exist, and a
never-hired console is indistinguishable at a glance from a hired box that has
gone dark — so a box that has not been created, or that answered and reported no
engine, is **counted but not drawn**, and the floor starts empty and fills as
boxes are hired. A **stopped** or **unreachable** box keeps its console: its
hired state cannot be measured while it is in that state, and the one that went
dark is what the page is for. The collector decides this and publishes it as
`hired: yes | no | unknown`; the page never infers it from an empty engine
string, which is true of all four situations and right about only two. Nothing
is filtered out of `/api/fleet`, so `crew status` and the drill's floor-vs-CLI
agreement check still see every roster member.
Because the page can power-cycle boxes and start sessions, HTTP Basic auth is
mandatory — without `--pass` one is generated and printed once at startup.

**One login per person (#923).** `crew operator add <name>` (the password on
stdin, or a hidden prompt) gives each operator a login of their own, stored as
an scrypt hash in `<data dir>/floor-operators`, mode 0600. Once that file names
a login, the floor answers to those logins and **not** to the shared password,
and every journal (jobs, registries, roster, credentials) names the login that
acted. `crew operator rm <name>` takes effect on that person's next request; the
file is re-read when it changes, with no restart. With no login left, the shared
password opens it again. A fleet's child floor never reads the file: it answers
the front, which passes it the login. Five failed sign-ins from one address in a
minute hold that address off for the rest of it. Basic auth crosses the network
in the clear, so the floor belongs on a network that encrypts (the tailnet),
never on a public port.

For the same reason the console refuses under the shipped `examples/` fallback
(#244): those buttons resume cron and start model sessions, so a definition
nobody wrote does not get one. `crew init` scaffolds one, `CREW_CONFIG_DIR`
selects it, and `crew status` inspects a host that has neither. `--roster`
selects a roster file rather than a fleet, so it does not lift the refusal.
Both doors are the same: `crew floor` and `python3 fleet-floor/server/floor.py`
refuse identically.

### DEMO — no host, no fleet

```sh
open fleet-floor/index.html      # or double-click it
```

Opened from disk there is no collector to talk to, so the page stays on the
placeholder fleet, badged **DEMO DATA**, with the operator actions shown but
disabled. This is what the prototype always was, and it still works with no
network and no dependencies.

`index.html` is committed pre-built. To regenerate it from `src/`:

```sh
fleet-floor/build.sh             # concatenates src/{style.css,body.html,app.js}
```

## How live mode works (#38 / #39)

Both issues proposed a box-initiated collector — the box POSTs telemetry and
long-polls for commands — because the boxes have **no inbound network path**.
That is true of the network and beside the point: the operator host already
holds a control channel into every box, **`box exec`**, which is how `crew
status`, `crew hire` and `crew upgrade` have always worked. So the direction is
inverted, and nothing runs box-side at all:

```
host  --box exec-->  box     read duty evidence      (#38 telemetry)
host  --box exec-->  box     fire operator action    (#39 control)
```

### Three tiers, not one poll

The evidence poll used to answer every health question at one cadence, and one
of them over the network. They are now separated by what they cost:

| tier | how | network | cadence |
|---|---|---|---|
| **ping** | `box exec <box> -- true` | none | 10s |
| **evidence** | `probe.sh` — duty.log, cron, uptime, repos, lock age | none | 60s |
| **credentials** | markers the duty engine writes | **none** | read with evidence |

**The ping is an exec, not a socket.** A listening port is answered by the
guest *kernel*, so it stays green through a userspace that can no longer fork;
an exec needs the incus agent, a fork, an exec and a disk read, and fails
exactly when the box is wedged. It runs on its own thread with its own lock —
sharing the poll lock would queue every ping behind a 45s probe and the fast
tier would run at the slow tier's cadence — and is overlaid onto the snapshot
at read time, so it is never served up to a minute stale. Three consecutive
misses declare a box unreachable; one dropped ping is scheduler noise.

**The wedge verdict is the collector's, and it is served.** `CREW_FLOOR_PING_FAILS`
moves that three, so anything that re-derives "unreachable" from the miss count
is holding a number the operator may have changed. `fleet.wedged()` decides it
once — the page paints `UNREACHABLE` from it, restart escalates to a force stop
on it, `wake-silent` routes that box out of the wake set on it, and
`ping.wedged` carries it to the console beside the evidence. A stale
heartbeat is *unmeasured*, not unreachable, and takes the graceful path: the
cost of being wrong there is a killed session.

**And the console confirms the mode it then asks for.** One rule read at two
times is still two answers: the page confirms from a snapshot up to one poll
old, and the collector re-reads the ping map when the POST lands. So a restart
carries `mode` — `graceful` or `force`, whichever the confirmation named — as
the operator's *authorisation*, not as an instruction. The collector decides
for itself as before, compares, and **refuses `409` having fired nothing** if
the box moved in between. A request naming no mode means `graceful`, a bare
restart's meaning before all this, so nothing can escalate without having shown
a human the word.

**Credentials are reported, never polled.** `gh auth status` inside every box
on every poll was ~7,000 api.github.com requests a day to re-derive a fact
that changes when a token expires, and at ~450ms it was the slowest thing in a
probe whose every other read is local. The duty engine already calls GitHub
every tick, so it learns for free: `gh_identity` is the same `gh api user` the
tick was making to resolve `$ME`, but its rejection is now recorded instead of
swallowed by `|| true`. That is a stronger claim than `gh auth status`, which
only proves the token authenticates against `GET /` — a token with the wrong
scopes passes it happily.

Vendor credentials are read from the local store by the agent profile's
`bot_cli_present`, which answers **one boolean**: can this box work, or not.
It returns three values — 0 yes, 1 definitely not, 2 cannot tell locally — and
only 1 raises an alert, because a false "your token is dead" at 3am costs more
than a missed one.

| agent | credential store | boolean derived from |
|---|---|---|
| claude | `~/.claude/.credentials.json` | `refreshTokenExpiresAt` vs now |
| kimi | `$KIMI_CODE_HOME/credentials/kimi-code.json` | `exp` of the refresh JWT vs now |
| codex | `${CODEX_HOME}/auth.json`, *or the desktop keyring* | presence — refresh token is opaque |
| grok | `$GROK_HOME/auth.json` (a map of issuer::client slots) | presence — refresh token is opaque |

**No expiry date is tracked anywhere.** An earlier cut counted down to the day
each credential died, and it was the flaky half of an otherwise stable idea:
four providers express expiry four different ways — epoch millis, a JWT claim,
an ISO string, a response header — and two of the four cannot answer locally
at all. Finding the credential is comparatively stable, so what survives is
the boolean every provider agrees on.

The trap that remains is *which* credential is tested. Every one of these
files also carries a short-lived ACCESS token expiry the CLI refreshes
silently, on the order of hours; testing that would report a working box as
logged out several times a day. Only the refresh credential answers "must a
human log in again", and where it is opaque the profile falls back to presence
and says so with `2` — codex can hold its credential in the desktop keyring
and grok can authenticate from `XAI_API_KEY`, so a missing `auth.json` there
is not a logout. `bot_cli_probe`, which may use the network, stays for the
boot gate and `crew hire`, where a human is present and one round-trip buys
certainty.

**The stuck lock.** `duty.sh` has always written `.duty.lock.since` and nothing
ever read it. A session hung on a vendor call keeps cron ticking, so duty.log
stays fresh, SILENT is satisfied, and the box renders green while doing
nothing. It is now reported as **STUCK** past two tick boundaries — roughly 20
minutes before `run_session`'s own timeout resolves it.

- **Telemetry** — [`server/probe.sh`](server/probe.sh) is piped into each box and
  reads what the duty engine already writes: `duty/VERSION`, `duty.log` (the
  `SESSION START/END` lines and each tick's wake reasons), `repos.txt`, cron,
  uptime, `gh auth status` and the agent profile's own `bot_cli_probe`. The
  queue chips are the work the **last tick actually detected**, not a
  placeholder list. A box is **SILENT** when it has not logged a line for two
  tick boundaries — the same death rule the engine uses.
- **Control** — a member's lifecycle is the CLI's own verbs (#898,
  `floor/member.py`): **Stop** is `crew stop` — held off, keeping its claims,
  finishing its run unless "Force stop" is ticked — and **Start** is `crew
  start`; **Pause** is `crew pause` (frozen in place) and **Resume** `crew
  resume` (the same session continues); **Unhire** is `crew unhire` (claims
  back to the board, box stopped and kept); a pool service set to *none*
  is `crew logout`. The host tick obeys the intent these write and never
  starts a held member, which the page draws **HELD** with the hold's own
  sentence. Restart is `box down`/`box start`, with one exception: **force stop** is `box incus <box> -- stop --force`, its own
  action and never an escalation from a graceful one, and **restart** takes
  that same path *only* where the box has stopped answering the heartbeat, so
  a guest that cannot schedule its own shutdown can still be stopped (#486).
  **A lever that could not act reports that, and skips the step it cannot
  reach** — a restart whose stop failed does not go on to start the box, and
  `wake-silent` sends no resume down a channel that is not answering: it names
  the wedged box for a restart instead, that escalation being the operator's
  to fire and not a fleet-wide button's to take (#487). *Nothing to stop* is
  not a failed stop, so a restart against a box that is already stopped starts
  it without firing `box down` — which errors on a stopped instance, and would
  otherwise take the start down with it.
  A message starts a real one-shot session of that box's own vendor CLI, logged
  to `duty/logs/` and marked in `duty.log` like any other session. The prompt
  travels as **stdin bytes** and is read from a file inside the box, so it never
  enters a shell command line. The Messages tab is a chat: the thread scrolls
  above a composer pinned to the bottom, and it takes **one message at a time**
  — the composer locks, and says why, while a reply is pending (or the box is
  busy, offline, or the page is not live); a reply that has not come in 30
  minutes is marked failed and the composer frees.
- **Nothing is installed in a box**, no box egress is needed, and a box that is
  stopped or wedged fails its probe and is reported — rather than silently
  queueing commands nobody drains.

The collector is [`server/floor.py`](server/floor.py) — Python **stdlib only**,
no build step, no dependencies.

| route | method | purpose |
|---|---|---|
| `/` | GET | the page |
| `/api/fleet` | GET | latest telemetry snapshot |
| `/api/roster` | GET | the fleet's definition as it is on disk: members, the agent and role profiles a line may name, each agent's offered models and default (#915), the path, and the `etag` a save hands back (#764) |
| `/api/actions` | GET | what is in flight right now: per box the action holding it, its step and age; for the fleet the action and its progress (#766) |
| `/api/credentials` | GET | per member, the credential kinds its gh and its agent take — never a credential (#765) |
| `/api/command` | POST | `message`, `pause`, `resume`, `restart`, `power-on/off` (`power-off` takes `force: true`), `force-stop`, `unhire` (`logout: true`), `logout` (`service`), `start-all`, `stop-all` (`force: true`), `wake-silent`, `registry-set`, `registry-override`, `registry-inherit`, `roster-set`, `credentials-set` |
| `/api/health` | GET | `?box=<name>`: the member's last 24 hours by status — totals and segments, from the store's one row per change (#899) |
| `/api/jobs` | GET | the host's running job, whichever fleet started it, and this fleet's recent jobs with their output; `?id=<job>` for one job in full (#815) |
| `/api/jobs` | POST | `{"verb", "box"?, "plan"?, "confirm"?}` with verb one of `up`, `create`, `hire`, `upgrade`, `down`, `resize`: run one of the CLI's verbs as a job. Up, Create and Resize run only as `plan: true` first, then with `confirm: <plan id>` (#815). Resize also takes `size`, `cpu`, `memory`, `disk` and `restart`, and its confirmation must carry the planned ones (#922) |
| `/api/host` | GET | `crew host --json`: the host's CPUs, memory and pool, the account's grant caps, every box's size beside what its roster line asks, and the presets; cached 20 s, `?fresh=1` reads it again (#922) |
| `/api/policy` | GET, POST | GET is `crew policy --json`: every `host.conf` key with its value, source and hint, the budget it yields, and the last host pass (`sched`: who is awake and why, the queue in rank order). POST `{"set": {KEY: VALUE}}` runs `crew policy set`, which validates every pair before writing any; host-wide (#935, #936) |
| `/api/planner` | GET | The host's planner (#938): its home repository, open proposals, approved ones waiting for its wake, its latest decision records — read through the engine's App; cached 60 s, `?fresh=1` reads again |
| `/api/planner/approve` | POST | `{"number": n}`: labels the planner's proposal `approved` (and says so in a comment) through the engine's App; the planner carries it out on its next wake. An App without issue write answers the issue's link to label it there |
| `/api/queue` | GET | Needs you (#943): planner proposals, mechanic remedies awaiting approval, findings that need a person, newest first, each with its source |
| `/api/queue/approve`, `/api/queue/dismiss` | POST | `{"source", "ref"}`: label a proposal or a remedy `approved`; `{"ref"}`: dismiss a finding until it clears and opens again |
| `/api/spend` | GET | `crew usage --json` (#944): every fleet's spend, 24 h and 7 d, by fleet, member, kind and account, and `daily`: each UTC day of the last 7 by fleet |
| `/api/sentinel` | GET | `crew sentinel --json` (#941): the instruments' open findings |
| `/api/pressure` | GET | `crew pressure --json --hours <n>` (#945-#947): the host pass's history by hour — box-time held by cause, time to wake by class, awake and idle memory against the budget, stops for room, boot time — and each login's headroom against the week it last hit its limit |
| `/api/flow` | GET | `crew flow --json` (#948): merged PRs in 7 days per repository — lead time from `ready`, review rounds, CI wait, cost per merged PR — off the engine's App, cached 15 min |
| `/api/fleets` | GET | the host's fleets: id, directory, member count, whether the host schedule walks it, and its page `/f/<id>/` (#814) |
| `/api/fleets` | POST | `{"id": "<id>"}`: a new, empty fleet, made with the CLI's `init --fleet` (#814) |
| `/f/<id>/…` | any | fleet `<id>`'s page and API: the same routes as above, for that fleet (#814) |
| `/api/logs` | GET | tail `duty.log` or one session log |
| `/healthz` | GET | liveness |

**Two things the page still cannot do.** "Open box terminal" copies `box shell
<name>` for you — a browser cannot attach a shell. And a box that is not running
cannot be messaged; the request is refused rather than queued.

### Actions are claimed while in flight (#766)

**Box actions.** These are pause, resume, restart, power, force-stop, unhire, logout, a message and a credential set. Each one **claims its box** for its duration. A second action on that box, whether from another click, another tab or another operator, is refused `409` with `busy: true`. The reply names the first action, its step, its age and who started it, and nothing is fired.

**Fleet actions.** Start all, stop all and wake silent **claim the fleet**, one at a time. Each box is claimed only while its own call runs. A box another action holds is left alone and its row says so (`ok: null`, `step: busy`).

**Claims never block.** Busy is an answer, not a queue.

**One action control (#900).** Every page control that fires an action
declares it (`data-act`, `data-scope`), and one binder gives each the same
behaviour: disabled the moment it is pressed, its row saying "Pausing… 12s ·
step" while it runs; every control on the same member disabled, with a tooltip
naming what holds it, whether this tab or another operator asked; and the
verdict beside the controls when it ends. Confirmations — Stop's force
checkbox, Unhire's logout checkbox — are one shared dialog.

**Health (#899).** A member's page shows its last 24 hours by status: one
bar per status family, its length the share of the time the store covers,
moving to the new length on every poll, and a 24-hour strip of when. The poll
lands each member's status in the store only when it changes.

**What every tab sees.** The page reads `GET /api/actions`: every second while anything is in flight, every few seconds otherwise. So in every tab:

- a control that would act on something held is disabled, dimmed and not clickable;
- the control doing the work spins;
- the status line names the step (a restart reads `down`, then `start`) and counts its seconds;
- a fleet action draws a progress bar of boxes done out of boxes asked.

**A refused click loses nothing.** A message prompt or a credential value refused for a busy box stays in its field.

### Credentials are settable, never readable (#765)

**Credentials** (beside **Roster**) sets a member's GitHub token and its agent's login. Each row shows the box, what the last poll read (gh and the vendor: flowing, missing, stale or waiting), a service and kind picker (the kinds come from the agent's profile, `AGENT_CRED_KINDS`), and a password field.

- **How Set works.** It sends the value once, in the `credentials-set` body, and clears the field before the reply lands. The collector hands the value to the box as the stdin of the credentials shell (`shared/lib/host/credentials.sh`, the same one the CLI's login verb runs). The value lands 0600 where the CLI reads it.
- **What comes back.** The reply is the box's one-line verdict: the gh login it now answers as, or whether the agent reads as logged in.
- **Where the value never goes.** It is never in argv, the collector's log, `.credentials-journal.log` (who set which kind, for which member, and the verdict), the reply, or a file on the host. No endpoint reads a credential back.
- **Refusals.** A kind the agent does not take, an empty value or an unknown box is refused 400, and nothing reaches a box. The box must be running.

### Several fleets, one floor (#814)

The floor serves every fleet definition on the host. Its own fleet — the one
the CLI resolves — is at `/`, as it always was, and also at `/f/<its id>/`.
Every other fleet in the index (`~/.config/crew/fleets/<id>/`) is at
`/f/<id>/`: the request is proxied to a child floor started for that fleet
alone, bound to loopback behind a password only the front holds. A child holds
one fleet's roster, store and registries, so nothing posted to `/f/<id>/` can
reach another fleet's boxes, whatever it names. The page reads its fleet from
its own URL, so a reload keeps it and two tabs can sit on two fleets. The
switcher beside the brand lists the host's fleets and opens one; **+ New
fleet** runs the CLI's `init --fleet <id>` and opens the empty fleet.

### The CLI's verbs, from the floor (#815)

**▲ Up** and **▼ Down** in the operations bar run `crew up` and `crew down`
for the page's fleet. Each roster row offers its member's next verb:
**Create** (`crew up <box>`: that member alone, created, started and hired),
**Hire**, or **Upgrade**. A hired member that reads disarmed (no tick line,
and not paused) is offered **Hire** beside Upgrade: `crew hire <box>` arms its
cron, which Upgrade leaves as it found it (#912). They are the CLI's own
verbs, run as host processes: the floor adds no flow of its own.

- **One job at a time on the host.** A second job anywhere, on any fleet, is
  refused with the running one named. While one runs, the job bar shows it in
  every tab — a spinner, the verb, the fleet, the elapsed time and the line it
  last printed — and every job button is held.
- **The plan first.** Up and Create run `--dry-run` first and show it; the run
  is a button on that plan, and the collector refuses a run that names no plan,
  a failed or stale one (15 minutes), or one read before the roster changed.
- **Beside the schedule, never inside it.** A job takes the host maintenance
  lock the scheduled verbs take, so the cron never acts mid-job and a job is
  refused while a scheduled run holds it.
- **The record.** Each job's output streams to a panel and is written to
  `store/jobs/<stamp>-<id>.log`; `.jobs-journal.log` holds who, which verb,
  which fleet, the plan it confirmed and the exit status.

### The roster is editable (#764)

`fleet.roster` is the fleet — one line per box: name, agent, role(s), and the
gold box/snapshot it is minted from — and **Roster** (beside **Registries**)
edits it the way the registries are edited: an overlay painted from the file
as it is on disk right now, one row per box (add, remove, save), each row's
standing read off the poll (hired, not created, new). A save is validated
whole before anything moves — box names in incus's alphabet, agents that
exist as profiles and roles from the shipped set (the only ones the CLI
accepts), no duplicates, `from` as `<box>/<snapshot>`, and a NEW name that
is not already a box on the host (adopting an existing box into the fleet is
a hand edit, where that choice is visible) — refused with the line and the
reason. The save names the file it edits: `GET /api/roster` answers an
`etag`, the save hands it back, and a roster edited since the overlay opened
(by hand, from another tab) is refused `409` with nothing written — checked
before the validation, so a stale save costs no `box list`, and again on the
very bytes the write is built from, so an edit that lands during that list
is caught too. A line's roles are saved in the order the line was written
(the box sources them in that order, and the last one's figures are its); a
newly ticked role is appended, and a role the overlay cannot show (not a
shipped one) is kept as written and refused by name rather than dropped. The
write replaces the members in place and keeps every other line where it was
— the header, a note between members, a commented-out parked member, a
trailing remark — through a symlink if the roster is one, with the file's
own mode, fsynced, and journalled in `.roster-journal.log` (who, the state
the write applied, the deltas). It is refused under the shipped examples
fallback, as every writer is.

Saving writes the definition and nothing else. A new line becomes a box with
its row's **Create** (#815), or when the operator runs `crew up` on the host
(it creates, starts and hires every roster box); the login is the operator's,
in the Credentials panel. A removed line's box is
left alone: the console stops watching it and the host tick stops waking it,
and nothing is ever deleted. The collector reads the roster on every poll, so
the edit is live at the next one.

A line's size (`size=<size>`, #922) rides it too, checked by the CLI's rule. The
member page's **SIZE** section shows what the box carries, what its line asks
(PENDING when they differ), the presets and custom figures, and the host's room
from `GET /api/host`. **Show the plan** runs `crew resize <box> … --dry-run` as a
job, and its confirmation runs exactly those arguments. A running member takes
the size at its next restart, or now with the graceful restart ticked. The
resize job leaves the host maintenance lock to the CLI, which takes it around
its own apply and restart.

A line's model (`model=<name>`, #915) rides it the same way. `GET /api/roster`
names, per agent, the models its profile offers and its default (`models`),
and a save refuses a model the agent's profile does not offer, or any model
for a profile that offers none. The member page's **Edit** and **Add member**
offer a select for an agent with models ("default (opus)" first, for claude)
and say so for one without; each member card names the model. A changed
model reaches a hired member at its next wake, when the host tick re-stages
the roster into its box.

## Tests

```sh
fleet-floor/test/run.sh                 # collector + box-side + CLI + page, no fleet needed
                                        #   (it builds its own operator definition under $TMP)
fleet-floor/test/run.sh --no-browser    # everything except the page
fleet-floor/test/run.sh --part page     # one part: collector, cli, page or page-live
fleet-floor/test/run.sh --changed main  # only the parts your diff against main needs
drill/rehearsal-app.sh                  # the same, against this host's REAL boxes
drill/rehearsal-all.sh                  # three roles, then the app
```

`run.sh` is four **parts** (#902), and each one is its own process with its
own scratch dir, stub state, operator config and collectors, so no part reads
what another left behind:

| Part | What it runs |
|---|---|
| `collector` | the Python suites (`test/*.py`), `test/floor/*.sh` except `workspaces.sh`, and `test/boxside.sh`, against one collector |
| `cli` | `test/cli.sh`: `crew floor` itself |
| `page` | the walk-count ledger rows, then `browser.js` live and in DEMO mode, and `motion.js`, against a collector of its own |
| `page-live` | `test/floor/workspaces.sh` (the workspaces and lobby walks), then `stale.js`, `churn.js`, `transition.js`, `stopped.js` and `hired.js`, each on a collector of its own |

With no `--part`, every part runs, one after another, and the run ends with
each part's counts and wall time and one summary over all of them. With
`--changed <ref>`, `test/parts.map` turns the diff against `<ref>`'s merge
base (uncommitted and untracked files included) into the parts it needs. The
map is plain text, one `<pattern><TAB><parts>` rule per line, first match
wins; a path no rule names runs every part, so a missing row costs time and
never coverage. `--print-parts` prints the selection without running it.
`ci-floor` runs one job per part, chosen by the same map on a pull request
(every part on a push to `main`, the weekly run and a dispatch), and its job
named `ci-floor` is green only when every part is.

Two halves, because neither can do the other's job:

- **`fleet-floor/test/run.sh`** drives the collector against a stub `box` CLI
  (`test/stub-box`, shaped by `test/fixtures/fleet.txt`). That is the only way
  to reach the states that matter and that no real host has on demand: a
  **wedged** box whose `box exec` never returns, an **unreachable** one, one
  whose cron went **silent**, one **paused**, one **hired seconds ago with no
  sessions**, one **not created at all**, and one whose `duty.log` is
  **corrupt** or contains **markup**. A fleet of healthy boxes would pass a
  badly broken renderer.
- **`drill/rehearsal-app.sh`** proves what the stub cannot fake: that `box
  exec` into a real box yields the evidence the floor claims to read, that the
  floor and `crew status` **agree** about every box (they share `probe.sh`'s
  sources, so a disagreement means one is lying to an operator), and — with
  `--allow-control --boxes <name>` — that pause/resume really moves the box's
  crontab. That block **arms the tick line itself** before exercising the
  verbs and disarms it again on every exit path: every drill box is disarmed
  for its whole run (`rehearsal.sh` disarms before any tick), so without the
  arm the verbs act on nothing and prove only that the transport is reachable.
  It is **read-only by default**; a drill that quietly power-cycles a
  working fleet member is worse than no drill. It also runs the page walk in
  read-only mode and **proves** it stayed read-only, by putting a logging
  wrapper ahead of the real `box` on `PATH` and checking that not one mutating
  call was made. That assertion lives here rather than in CI because it is
  about not mutating a *real* fleet, and this is the only place there is one —
  in CI it cost a second full walk to make a weaker claim.

`test/boxside.sh` is what stops the rest being circular: every other collector
assertion runs against `stub-box`, which *imitates* what `probe.sh` emits, so a
real bug in `probe.sh`, in the operator-message script or in `PAUSE_SH`/
`RESUME_SH` would sail straight through. None of them needs a box to run, so
all are executed for real and their output fed to the actual parser —
including the message script's quoting, which must deliver an operator's
prompt as **one argv element, byte-identical**, metacharacters and all, and
the two control scripts against a `crontab(1)` stand-in the test controls:
armed, disarmed, no crontab at all, and a write that is refused.

The page half (`test/browser.js`) needs `playwright-core` and a Chrome —
`npm i --no-save playwright-core`, and `PW_CHROME` to point at one. It asserts the
things a screenshot cannot: that a control targeted the box the operator was
looking at, that hostile log text stayed text, that a down box states its
reason, that the log viewer is not a blockable popup. `test/stale.js` kills
the collector under a live page and checks the page admits it rather than
serving a frozen fleet that looks calm; `test/churn.js` and
`test/transition.js` cover the other two ways what is on screen stops being
true — the box leaves the roster, or goes down — while someone is standing in
its console. When the driver or browser is missing these **skip loudly** — a
silently-skipped UI test reads exactly like a passing one — and in CI they do
not skip at all: `FLOOR_TEST_REQUIRE_BROWSER=1` makes a missing browser a
failure, because on the merge gate a skip and a pass are indistinguishable.

The walk runs against two very different fleets, so it is told which it is
looking at. `FLOOR_TEST_FIXTURE=1` (set by `test/run.sh`, **never** by the
drill) says the fleet is `fixtures/roster.txt`, whose contents are guaranteed:
a box with hostile log text, a box inside its first session, several offline.
There the walk *demands* those boxes and fails loudly if it cannot reach one,
because the checks that depend on them would otherwise vanish in silence. A
real fleet has no such boxes and, when healthy, nothing offline at all — so
without the flag the walk asserts only what any fleet must satisfy. `cli.sh`
asserts both halves: `run.sh` sets it, the drill does not.

## Files

```
fleet-floor/
  index.html        # built, self-contained — this is what runs
  build.sh          # sh concatenator, no deps
  src/style.css     # command-center + cinematic-room styles
  src/body.html     # DOM: canvas, the consoles, docks, quest logs, panes
  src/app.js        # canvas render engine (robots/rooms/states), floor, console,
                    #   the live/demo switch, and the demo feed
  server/floor.py   # the collector: serves the page, polls the fleet, applies actions
  server/probe.sh   # read-only duty evidence reader, run inside a box via box exec
  test/run.sh       # collector + box-side + CLI + page, against a stub box CLI
  test/parts.map    # which of run.sh's parts a changed path needs
  test/floor/       # collector assertions, one suite per server/floor/ module
  test/boxside.sh   # runs probe.sh and the message script FOR REAL
  test/cli.sh       # `crew floor` arguments, the auth decision, the #244 refusal
  test/stub-box     # fake `box`, driven by test/fixtures/fleet.txt
  test/browser.js   # playwright-core walk of the real page
  test/stale.js     # kills the collector, checks the page says so
  test/churn.js     # removes a box from the roster under an open console
  test/transition.js# takes a box down under an open console
  test/hired.js     # the empty floor, and the first box hired into it (#204)
```
