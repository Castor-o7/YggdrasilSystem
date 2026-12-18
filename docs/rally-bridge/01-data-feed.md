# Rally bridge, 01: the data feed

YGG-0 design research, data-feed lane (soaring-oasis, 2026-12-15). No code changed. The rally service was
down when this was written (after the reboot), so everything below comes from reading code and docs. None
of it was observed live. Paths are relative to `~/src/rally` (R), `~/src/marshal` (M) and this repo (Y).

## What the cockpit can read

| Source | Shape | Cost | Auth | How it fails |
|---|---|---|---|---|
| **Service `/v1/export?after=N`** (R `src/server.rs:398`, `:1026`) | `{head, records[], next?}`: only the records after seq N | One kept-state read. Incremental, so a no-change poll returns an empty list | Bearer token from a pairing file; GET works for a read-only credential (R `docs/service.md:117,128`) | Like every service read, see below |
| **`rally brief`** / `GET /v1/brief` (R `src/main.rs:372`, `:5021`) | Teams, open claims, waiting submissions, blockers, operator questions, handover, each with kind and age. The CLI adds `roster_read`, `rally`, `roadmaps` and `digest` (`:5049-5100`) | Service: one read. CLI: also spawns the roster shim (`:5049`), reads `/v1/rallies` and one read per roadmap (`:3421`). `--watchman` adds `gh` compares for `builds` (`:5034`): too heavy to poll | Pairing | Degrades and never fails: a bad projects list is noted (`:5064`) and a missing roster becomes `roster_read` |
| **`rally waiting`** / `/v1/waiting` (`:391`, `:5106`) | Submissions waiting for a reader, oldest first, with the commits to read | One read | Pairing | As the service |
| **`rally stalls`** (`:703`, `:4811`, `stalls_pass` `:2385`) | Prompts per team: `cant_be_woken_with_claim`, `missed_check_in`, `declared_blocked`, `out_of_work`, `every_team_waiting` (R `docs/stalls.md:14-22`) | Computed in the CLI from ledger reads, the roster shim (`:2411`) and optional `flock` lock probes (Linux only). With `--hung-after`, each lock holder's CPU is sampled for 5 s | Pairing, plus the roster | `--quiet-after` has **no agreed default** (`:707-710`), and without it the quiet rows aren't checked. `--prompts-only` exits non-zero when a source can't be read (`:735-740`) |
| **`rally inbox`** / `/v1/inbox` (`:641`, `:4594`) | `{as_of, open, urgent, items[], items_total}`, urgent first (R `src/inbox.rs:135`) | One read | Pairing | As the service |
| **`rally rallies`** / `/v1/rallies` (`:649`, `:4466`) | `{as_of, open, rallies[]}`, newest first (R `src/views.rs:1248`) | One read | Pairing | As the service |
| **`rally past <seq>`** (`:399`, `:5017`, `read_past` `:3527`) | The ledger replayed to one record | **Heavy**: replays the whole ledger, and has its own rate bucket (R `src/server.rs:119-125`) | Pairing | Not for polling. Only for a scrub or replay feature, if one is ever wanted |
| **Viewer `/api/status`** (R `src/web.rs:2042`, `:2364`) | Everything the page draws: `ledger`, `roster`, `backup`, `projects` (with `progress` and `verified`), `rally` (with `board`), `muster_summary`, `tick` (`:2413-2422`) | Free to read: the viewer already refreshes ledger and roster every 30 s and roadmaps every 5 min (`:73-75`) | **Signed-in browser session**: cookie, `Host` allowlist, `Origin`/`Sec-Fetch-Site` checks (`guard` `:2513`). The session is minted from `web-key` via a one-time code (R `docs/web.md:34-44`) | Loopback only (`:2052`), so a Mac cockpit can't reach the viewer on Murph. Missing parts read `{"available": false, "reason": "still reading it."}` (`:2368-2376`) |
| **Viewer `/api/tick`** (`:980`, `:2535`) | The viewer's one write: ticks off an operator inbox item | — | Session plus a per-session token | **Out of bounds.** It's a write, and the bridge is read-only |
| **`marshal-shim roster`** (M `crates/shim/src/main.rs:175`, `roster_read.rs:90`) | `{read_at, sessions:[{session_id, nickname, wake, recorded:{bound_to_connection, waiting, waiting_until}, declared:{machine, operator, activity, activity_at, last_activity_at, last_tool, current_task, project, cwd, git_branch, pid, harness, role, …}}]}` (`roster_read.rs:33-89`) | One process, one websocket subscribe, then exit. It registers nothing and doesn't appear on the roster (`:1-5`) | **Optional, and off on Murph today.** Both lines of Marshal now have an auth mode, see "Marshal's auth" below | Exits non-zero after 10 s, with "couldn't reach the daemon" or "sent no roster" (`roster_read.rs:30`, `:100-110`). `recorded` is the daemon's record and `declared` is self-reported, so neither is proof (M `README.md:381`) |
| **Marshal resources** (`marshal://roster`, `rooms`, `messages`; M `README.md:330-337`) | MCP resources | They need an MCP session, which would register the cockpit as a peer | None | **Not used.** Messages are agents' private traffic, and the roster is already covered by `marshal-shim roster` |

**Common to every service read** (R `src/client.rs`). TLS is pinned to a self-signed certificate's
fingerprint (`:1-5`), and the request sends `Authorization: Bearer <token>` (`:274-283`) from a pairing file
`{address, fingerprint, token}` (R `src/access.rs:39`). Each connect or read step has a 15 s limit and the
whole request 75 s (`:19-23`). A 429 carries `Retry-After` (`:114`). The service allows 120 requests in a
burst, then 5/s per credential (R `src/server.rs:60-80`). That's ample, but it's shared with whatever else
uses the same credential. A 404 `no such route` is reported as "the service is older than RAL-n"
(`client.rs:174-195`). Every list carries `untrusted_text`: names, notes and evidence are agent-written (R
`src/views.rs:16`).

**Where things run.** The service is on Murph, at Murph's LAN address, port `6300`; the address comes from DHCP and moves, so read it from the pairing's `client.json` rather than from here (R `docs/deploy-murph.md:3`,
`docs/service.md:117`). The cockpit runs on Murph (Plasma) and on the M2 (Y `README.md`). From the Mac, the
service is reachable over the LAN, and the viewer is not.

**Marshal's auth** (checked 2026-12-15, after Josh asked; the first draft said "no auth", from an old
checkout on a PR branch). Both current lines of Marshal have an auth mode, and both are off by default:
- **Upstream** (`upstream/main`, which is what's installed: `marshal-daemon 0.60.2`): OIDC through
  shared Pulse sessions, switched on by the `MARSHAL_AUTH_*` variables (`crates/daemon/src/auth.rs:30-40`).
  With none of them set, the daemon runs open. Its own comment says so (`crates/daemon/src/main.rs:19-21`).
- **Josh's fork** (`castor/main`): `marshal-daemon --tls`, a pinned self-signed certificate and per-machine
  pairing (`pair-code`, `marshal-shim pair`). The host's own tools use `local-token` (M `README.md:39-58` on
  that branch).
- **The daemon running on Murph** (pid 973): `marshal-daemon 0.60.2` with no `MARSHAL_AUTH_*` set, and
  `MARSHAL_BIND=0.0.0.0:6155` and `MARSHAL_HOOK_BIND=0.0.0.0:6156` from its user unit. `ss` shows both
  listening on every interface. **So today the roster, messages and hooks can be reached from the LAN
  without credentials.** That's a finding for the lamplighter, and it isn't changed here.

For the feed: on Murph, `marshal-shim roster` reads over loopback either way. Under `--tls` it would use
the local token (decision 3).

**Gaps against the mockup.** The mockup's Lamplighter disc ("4 / 4 daemons lit", `/tmp` and disk) has no
read-only source in Rally or Marshal. `brief --watchman`'s `builds` covers what is live, through `gh`, and
`stalls`' digest check covers the digest. Daemon liveness and system health are the lamplighter's job, and its report is passed through (decision 4). "Next team
check 14:53" has no source either: wake and stall cadences are cron settings, not ledger facts.

## Proposal: `yggrally`

The pattern is yggstat/yggapps (NERViewer `SPEC.md:138-200`; Y `helper/yggapps.py:1-30`): one JSON object
per line on stdout, flushed per line. Python 3 standard library plus the `rally` and `marshal-shim` binaries.
It exits when stdout closes or the parent dies, and `--once` serves as the build smoke test. The cockpit
reads it through a `HelperStatSource`-style pipe. That keeps NERViewer principle 4: **the art layer reads
an autoload (`Rally.state`, `Rally.history`) and never a socket.**

**It reads, never writes.** It calls only GETs, or read-only CLI commands (`brief`, `waiting`, `inbox`,
`rallies`, and `stalls` without `--prompts-only`). It never calls `/api/tick`, `rally inbox done`, `wake`
or any `marshal-shim` send. It reads the service through the CLI's own client, so it doesn't reimplement TLS
pinning. It reads with the viewer's read-only pairing, `viewer.json` (decision 1), passed with `--config`.

**Cadence.**
- **Change probe, every 10 s:** `/v1/export?after=<head>`, one cheap read. New records go out as a
  `records` line immediately. This is the push, and it carries the mockup's ledger ticker.
- **Full state, on change or every 30 s:** `brief`, `waiting`, `inbox`, `rallies`. They run only when the
  head moved, or on the 30 s heartbeat that matches the viewer (R `src/web.rs:73`).
- **Roster, every 30 s:** `marshal-shim roster`. Its 10 s connect limit means a down daemon costs one
  10 s wait per cycle, never more.
- **Stalls, every 60 s:** `rally stalls --quiet-after <adaptive window>` (decision 2).
- **Roadmaps, every 5 min**, as the viewer does, or taken from `brief.roadmaps`.

Budget at rest: about 6 to 10 service reads a minute and two short process spawns. That's well under 1% of
the 5/s limit, and nothing in the cockpit's frame loop.

**Lines.** Every line has `t` and `kind`. A missing field means "not read", never zero.

```json
{"t":…, "kind":"state", "interval":30,
 "service": {"up":true, "commit":"…", "read_at":…} | {"up":false, "reason":"took too long to reply", "since":…},
 "rally":   {"open":true, "name":"0xC", "opened_at":…, "projects":["DSM"]},
 "ledger":  {"head":3418},
 "roadmaps":[{"prefix":"DSM", "done":14, "total":22, "cleared":true}],
 "waiting": {"count":2, "rows":[{"story":"DSM-131", "team":"…", "age_ms":…, "read_commit":"…"}]},
 "inbox":   {"open":1, "urgent":1, "items":[{"seq":5543, "ask":"…", "note":"…", "holds_up":"service", "at_ms":…, "raised_by":"rally", "item":"action"}]},
 "teams":   [{"name":"deft-pelican", "story":"DSM-125", "part":1, "claim_age_ms":…,
              "session":{"wake":"channel", "activity":"working", "last_activity_at":…}, "stall":"missed_check_in"}],
 "marshal": {"up":true, "sessions":7, "read_at":…}}
{"t":…, "kind":"records", "after":3417, "records":[{"seq":3418, "at":…, "change":"verify", "story":"DSM-124", "team":"…"}]}
```

`teams[]` joins the brief's claims to roster sessions by nickname, the way `rally stalls` does (R
`docs/stalls.md:34-40`). Text fields pass through as agent-written. The cockpit draws them only in plain
Labels: no BBCode, and no file paths opened.

**Events, for the journey (04).** The helper detects these and puts them on `{"kind":"events", …}` lines.
Every event carries the seq it was seen at.

| Event | Detected from | Notes |
|---|---|---|
| `rally_opened`, `rally_closed` | An `open_rally` or `close_rally` record in the export tail (R `src/main.rs:4551`, `:4581`). Cross-checked against `rallies.open` changing on the next full read | Carries the rally's name and projects |
| `landed` | A `merge` record in the tail (`:5348`), with story and commit | Only landings recorded with `rally merge`. One without it is invisible to the ledger, and the brief says so (R `docs/brief.md:16`) |
| `need_set`, `need_cleared` | `inbox.open` goes from 0 to more than 0, or back to 0 | `rally inbox` is the right source. It already merges operator items with questions to the operator, which are blockers on team `operator` (R `src/inbox.rs:1-5`). `urgent` rides along, so the journey can choose a stronger squall |

**Backlog after a reconnect.** The helper keeps the last head it reported, in memory, and the cockpit
passes it back on a respawn with `--after N`. On reconnect, `export?after=N` returns everything missed,
paged by `next`. The helper sends exactly one line for it:
`{"kind":"events", "backlog":true, "from":N, "to":M, "counts":{"landed":3, "rally_opened":0, "rally_closed":1}, "latest":{"landed":{"story":…, "commit":…}}, "need":{"was":false, "now":true}}`.
Counts are coalesced. `need` compares the state before the outage with the state after it, never the
flips during it. The journey's "close > need > merge" choice is the journey's own, and the helper doesn't
make it. A gap too long to page through (more than, say, 2,000 records) sends `"truncated":true` with the
counts so far.

**The tree's contract (02).** The cockpit-side `Rally` autoload adopts the tree lane's source contract
as-is: `apps`, `alive_apps()`, `source_name` and `clock`, filled with `Workspace.App` records (Y
`game/autoload/workspace.gd:26-47`, `:49-51`, `:290`). The helper's lines stay feed-shaped (`teams[]`),
and the autoload maps them, because App's `rects` and `wkey` are window facts the helper has no reason to
know. The mapping: `id` and `name` are the team or nickname. `launched` is the claim's start or the
team's first record. `windows` is the team's sessions on the roster, and `visible` the ones not idle.
`cpu` is heat from activity recency, 0 to 1. `active` marks the team with the newest record. `hidden` means
the team declared itself `resting`. `alive` means in the open rally. `seen` and `gone` come from the
autoload's clock. `pid` is 0, `rects` empty.

**`source_name`:** `"rally"` while the service reads, `"none"` while it's down, and `"scripted"` for the
synthetic source. That matches `workspace.gd:199` and `:327`.

**When a source is down.** The cockpit's own idioms already cover this:
- **Rally service down:** `source_name = "none"`, and branches ghost with their cap kept, then come back
  to life on the first good read. This is the tree lane's rule and the same loss logic Workspace uses
  (`workspace.gd:186-201`). The watchman and roadmap discs keep their last values, dated.
- **Marshal down, service up:** `source_name` stays `"rally"`. Teams keep their claims and branches from
  the ledger, but `windows`, `visible` and heat hold their last read value, and `marshal.up = false` says
  why. A team withers only when it leaves the open rally, or leaves a roster that *was* read. Missing data
  is never read as a departure.
- The last known state is kept and dated. A disc whose source has been down past two of its intervals
  gets the failing treatment: a rabbit in its inner disc, and more as the outage lasts (Y `SPEC.md` Plan 4,
  `SigilBlock.failing`). Its numbers dim to the ghost register and show "as of 14:33". Nothing goes blank,
  and nothing is guessed.
- Helper missing, exited or silent for six intervals: `Rally.failed(reason)`, as `HelperStatSource` does.
  The reason (exit code and the last line of stderr) goes to the help card, never the hull.
- An old service, where a 404 means "older than RAL-n", is a `reason`, not a crash.

## Josh's decisions (2026-12-15)

1. **Credential: share the viewer's.** `yggrally` reads with `viewer.json`, the read-only pairing beside
   `client.json` (R `docs/web.md:21`). It shares the viewer's 5/s budget, which is ample at about 10 reads a
   minute, and its reads show under the viewer's credential.
2. **Stall window: adaptive, 15 to 60 minutes.** `yggrally` works out the window and passes it as
   `rally stalls --quiet-after <window>`:
   - *Response time* is the gap between consecutive records by the same team on a story it holds (claim to
     submit, submit to the next record, and so on), within the open rally.
   - *Window* is the mean of the last 20 such gaps across the rally's teams, clamped to [15m, 60m]. Until
     5 gaps exist it's 30m. It's recomputed on each full read and sent as `stalls.window_ms`, with
     `stalls.window_from` = `"mean of n gaps"` or `"default"`, so the banner can say what it used.
   - This decides only what the cockpit flags. Whether the watchman's own `stalls` and `wake` crons
     adopt the same window is the watchman's call.
3. **The Mac and Marshal.** See "Marshal's auth" above: auth exists but is off, and the running daemon is
   open on the LAN. Recommendation: the Mac shows rally state only until the daemon runs with one of the
   auth modes. Then the Mac reads the roster through a pairing (`--tls`) or a session (OIDC). Murph reads
   over loopback in every case. **Josh, 12-16: upstream's OIDC**, not castor's `--tls` pairing; the
   switch itself is **tabled 12-16** (Josh, via the lamplighter), so the daemon stays as it is and the
   cockpit helper needs no OIDC work for now. Whether Marshal stays LAN-bound at all is still open.
4. **The Lamplighter disc belongs to the lamplighter.** Its job is system health: daemons available,
   `/tmp` and disk not clogged, because a rally stalls without them. `yggrally` doesn't probe daemons
   itself. It passes the lamplighter's own report through as a `lamplighter` section once one exists.
   Proposed shape, to agree with that lane: `{"read_at", "daemons":[{"name", "up", "since"}], "tmp":{"used",
   "total"}, "disk":{"used_frac"}, "on_watch"}`, written by the lamplighter to a status file or printed by
   a read-only command. A lamplighter report older than three of its own intervals counts as a stall in
   itself: the disc gets the rabbit treatment, because a lamplighter gone quiet is how a rally stalls
   unseen.
5. **Records ticker (a default; easy to change).** It shows `open_rally`, `close_rally`, `claim`,
   `submit`, `verify`, `send_back`, `merge`, `operator_item` and `close_item`: the kind, story ID, team and
   short commit. **No notes**, since they're agent-written `untrusted_text`. It leaves out `annotate`,
   `team_state`, `ready`, `assign`, `block` and `unblock` (stalls and the inbox already cover blockers) and
   Rally's own evidence checks. The filter is one list in the helper.

## Proposed stories (scope only, IDs reserved later)

- **yggrally helper:** the contract above, with `--once` and `--interval`, exit on orphan, per-source `up`
  and `reason`, a `records` push from `/v1/export`, and a smoke test in `helper/build.sh`.
- **Synthetic rally source:** scripted scenarios (calm, caution, service down, Marshal down, old service)
  at the same cadence, to design the hull against before live data. This is NERViewer's
  `SyntheticStatSource` pattern.
- **`Rally` autoload:** owns the source, keeps the last known state with ages, and exposes `failed` and
  `stalled`. It fills App-shaped team records and sets `source_name` per the tree contract. The art layer
  reads only this. This is the same story as 02's "Rally records contract", so reserve one ID for both.
- **Event detection and backlog:** the `events` lines, `--after N` on respawn, and one coalesced backlog
  line after a reconnect.
- **Failure rendering:** rabbits and the ghost register for the rally instruments, and dated last-known
  values.
- **Adaptive stall window:** response-time gaps, the clamped mean, and `window_ms` and `window_from` on
  the state line.
- **Lamplighter report contract (with the lamplighter's lane):** the status file or command and its
  shape. `yggrally` only passes it through.
- **Marshal on the Mac:** read the roster through a pairing or session once the daemon's auth is on.
  Blocked on Josh's choice of auth mode.
- **(Upstream, optional)** `marshal-shim roster --watch`: one held subscription that prints on change.
  It would replace the 30 s spawn with push. It belongs to Marshal's roadmap, not YGG's.
