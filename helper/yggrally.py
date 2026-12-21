#!/usr/bin/env python3
# yggrally — the Yggdrasil System's rally feed (YGG-6). Read-only.
#
# The same shape as yggapps and NERViewer's yggstat: one JSON object per line
# on stdout, flushed per line; exits when its stdout closes or its parent
# dies. The lines are the contract in SPEC.md "The rally feed"; the cockpit's
# Rally autoload reads them through HelperRallySource and the art layer never
# touches the network.
#
# What it reads, and nothing else:
#   - the Rally service's /v1 routes, over TLS pinned to the pairing's
#     certificate fingerprint, with the pairing's token sent only after the
#     certificate matched (as Rally's own client: src/client.rs). The pairing
#     is the viewer's read-only one, ~/.config/rally/viewer.json (Josh,
#     2026-12-15). GET only: it never writes, never uses the viewer's
#     /api/status or /api/tick;
#   - the roster, from the first of --roster's command lines that prints one
#     (default "rally roster,marshal-shim roster"). `rally roster` (RAL-207)
#     comes first, so no extra binary is needed (YGG-58); marshal-shim, which
#     has had `roster` again since the fork's 0.61, is the fallback. The
#     lamplighter's standalone marshal-roster, a 0.60.2-era reader, is retired
#     (YGG-80). The readers run without XDG_CONFIG_HOME, so they find the
#     daemon's address, pin and token in ~/.config/marshal, as this reads
#     Rally's pairing from ~/.config/rally: a cockpit given a scratch config
#     dir for Godot still reads the real Marshal (under TLS it would fail).
#     When readers fail, the reason given is the first that ran's.
#     When no reader runs (each missing or not knowing the command) Marshal
#     is down with "no_reader": true, a caution on the cockpit, never "Marshal
#     unreachable"; only a reader that runs and gets no roster is that
#     (YGG-42). Marshal only: Muster is retired;
#   - `rally stalls`, read-only, for the stall rows;
#   - the lamplighter's own health report (helper/lamplighter_health.py),
#     ~/.local/state/lamplighter/health.json unless --lamplighter names
#     another, passed through; stale past three of its intervals is down.
#
# Cadence: /v1/export?after=<head> every --probe seconds (cheap and
# incremental); new records go out at once as a "records" line and bring the
# next state read forward; otherwise a full "state" line every --interval
# seconds. The roster is read every --roster-every seconds, stalls every
# --stalls-every, roadmap progress every --roadmaps-every.
#
# Each source fails alone and says why: a down service gives a state line
# with {"service": {"up": false, "reason": ...}} and the rest still read.
#
# Events (YGG-13), on "events" lines: rally_opened and rally_closed (open_rally
# and close_rally records), landed (a merge record), need_set and need_cleared
# (the operator's urgent inbox items crossing 0). After an outage, or from --after N on a
# respawn, everything missed comes as ONE backlog line of coalesced counts,
# never as events one by one.
#
# The stall window adapts (Josh, 2026-12-15): the mean of the last 20 gaps
# between consecutive records by one team on one story of the open rally,
# clamped to 15-60 min, and 30 min until 5 gaps exist. It is what `rally
# stalls --quiet-after` is given, and the state line says which it used.
#
#   yggrally [--interval 30] [--probe 10] [--once] [--after N] [--config PATH]
#            [--rally BIN] [--roster "CMD ARGS,CMD ARGS"] [--lamplighter FILE]
#
# Python 3 standard library only.

import hashlib
import re
import shlex
import hmac
import json
import os
import select
import socket
import ssl
import subprocess
import sys
import time
import urllib.parse
from collections import deque

try:                       # the sessions' process-tree CPU (YGG-70), beside this file
	import proc_cpu
except ImportError:
	proc_cpu = None

READ_TIMEOUT = 15.0        # each connect or read step, as Rally's client
REQUEST_DEADLINE = 30.0    # a whole request
MAX_REPLY = 16 * 1024 * 1024
EXPORT_PAGES = 5           # pages of 200 records read in one probe at most
VOYAGE_PAGES = 20          # pages of the open rally's records read in one state read at most
# A story's state in the open rally, by its latest lifecycle record (YGG-65).
# A merge or an evidence check leaves it where it was.
VOYAGE_STATE = {"new_story": "ready", "ready": "ready", "claim": "claimed", "submit": "submitted",
	"amend": "submitted", "send_back": "sent_back", "verify": "verified", "release": "released"}
VOYAGE_OPEN = ("claimed", "submitted", "sent_back")
# The effort signal (YGG-70). declared.last_activity_at moves with each of a
# session's tool calls and has no keepalive (measured 12-16), so a team is
# active in a roster read when its newest one moved since the read before.
EFFORT_WINDOW_MS = 300000  # active_frac: the share of the reads in this trailing window
# Stuck (YGG-71), one rule for the watchman's disc and the sap's bud: a claim,
# no activity for STUCK_AFTER_MS, and CPU known and under STUCK_CPU cores.
STUCK_AFTER_MS = 300000
STUCK_CPU = 0.2
# Deaf (YGG-82, not drawn yet): connected, not parked in a wait, and either
# idle with no wake path (wake "none", or "unreachable", MAR-114) this long...
DEAF_IDLE_MS = 600000
# ...or declaring busy with no activity this long: a frozen turn.
DEAF_BUSY_MS = 1800000
# Crew idle (YGG-82, not drawn yet): every team quiet this long.
CREW_IDLE_MS = 600000
SEED_RECORDS = 600         # records read at start, for each team's last record
SEED_TICKER = 5            # of those, the newest ticker records sent at start (YGG-49)
LAMPLIGHTER = os.path.expanduser("~/.local/state/lamplighter/health.json")
STALL_WINDOW_MS = 30 * 60 * 1000   # until GAPS_NEEDED gaps exist
STALL_WINDOW_MIN = 15 * 60 * 1000
STALL_WINDOW_MAX = 60 * 60 * 1000
GAPS_KEPT = 20
GAPS_NEEDED = 5
TRAIL_KEPT = 5000          # recent (at, team, story), for the gaps
TICKER = {"open_rally", "close_rally", "claim", "submit", "verify", "send_back",
          "merge", "operator_item", "close_item"}


def log(msg):
	sys.stderr.write("yggrally: %s\n" % msg)
	sys.stderr.flush()


def now_ms():
	return int(time.time() * 1000)


class Down(Exception):
	"""A source can't be read now; its message is the reason, in a few words."""


class NoReader(Down):
	"""No roster reader runs here: each is missing or doesn't know the command.
	Marshal may be fine; the cockpit can't tell (YGG-42)."""


## A reader that ran but doesn't have the command: clap's and marshal-shim's words.
UNKNOWN_COMMAND = re.compile(r"unrecognized (sub)?command|unknown (sub)?command|unknown argument|"
	r"unrecognized argument|invalid (sub)?command|no such (sub)?command", re.I)


# --- The service -------------------------------------------------------------

class Service:
	def __init__(self, config):
		self.config = config
		self.pairing = None

	def _pairing(self):
		if self.pairing is None:
			try:
				with open(self.config) as f:
					p = json.load(f)
				self.pairing = (str(p["address"]), str(p["fingerprint"]).lower(), str(p["token"]))
			except FileNotFoundError:
				raise Down("no pairing at %s" % self.config)
			except (ValueError, KeyError, TypeError):
				raise Down("the pairing at %s can't be read" % self.config)
		return self.pairing

	def get(self, path):
		address, fingerprint, token = self._pairing()
		host, _, port = address.rpartition(":")
		deadline = time.monotonic() + REQUEST_DEADLINE
		ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
		ctx.minimum_version = ssl.TLSVersion.TLSv1_2
		# Trust comes from the pinned fingerprint alone, checked below before
		# anything is sent; the handshake's own signatures are still checked.
		ctx.check_hostname = False
		ctx.verify_mode = ssl.CERT_NONE
		try:
			raw = socket.create_connection((host.strip("[]"), int(port)), timeout=READ_TIMEOUT)
		except (OSError, ValueError) as e:
			raise Down("the service can't be reached (%s)" % (e.strerror or e))
		try:
			with ctx.wrap_socket(raw, server_hostname="rally") as s:
				der = s.getpeercert(binary_form=True) or b""
				if not hmac.compare_digest(hashlib.sha256(der).hexdigest(), fingerprint):
					raise Down("the service's certificate doesn't match the pairing")
				s.sendall(("GET %s HTTP/1.1\r\nHost: rally\r\nConnection: close\r\n"
					"Authorization: Bearer %s\r\nAccept: application/json\r\n\r\n" % (path, token)).encode())
				data = bytearray()
				while True:
					left = deadline - time.monotonic()
					if left <= 0:
						raise Down("the service took too long to reply")
					s.settimeout(min(READ_TIMEOUT, left))
					try:
						piece = s.recv(65536)
					except (ssl.SSLEOFError, ConnectionResetError):
						if data:
							break
						raise
					if not piece:
						break
					data += piece
					if len(data) > MAX_REPLY:
						raise Down("the service's reply was too large")
		except socket.timeout:
			raise Down("the service took too long to reply")
		except ssl.SSLError as e:
			raise Down("TLS with the service failed (%s)" % e.reason)
		except OSError as e:
			raise Down("the service dropped the connection (%s)" % (e.strerror or e))
		return self._reply(path, bytes(data))

	@staticmethod
	def _reply(path, data):
		head, sep, body = data.partition(b"\r\n\r\n")
		if not sep:
			raise Down("the service's reply was cut off")
		lines = head.decode("latin-1").split("\r\n")
		try:
			status = int(lines[0].split()[1])
		except (IndexError, ValueError):
			raise Down("the service's reply can't be read")
		headers = {}
		for h in lines[1:]:
			k, _, v = h.partition(":")
			headers[k.strip().lower()] = v.strip()
		if headers.get("transfer-encoding", "").lower() == "chunked":
			body = _unchunk(body)
		elif "content-length" in headers and len(body) < int(headers["content-length"]):
			raise Down("the service's reply was cut off")
		text = body.decode("utf-8", "replace")
		if status == 429:
			raise Down("the service asked to slow down")
		if status == 401:
			raise Down("the service refused the pairing's token")
		if status == 404 and '"no such route"' in text:
			raise Down("the service is older than this route: %s" % path.split("?")[0])
		if status != 200:
			raise Down("the service answered %d" % status)
		try:
			return json.loads(text)
		except ValueError:
			raise Down("the service's reply isn't JSON")


def _unchunk(body):
	out = bytearray()
	while body:
		size_line, _, rest = body.partition(b"\r\n")
		try:
			size = int(size_line.split(b";")[0], 16)
		except ValueError:
			raise Down("the service's reply can't be read")
		if size == 0:
			break
		out += rest[:size]
		body = rest[size + 2:]
	return bytes(out)


def q(value):
	return urllib.parse.quote(str(value), safe="")


# --- The feed ----------------------------------------------------------------

class Feed:
	def __init__(self, opts):
		self.opts = opts
		self.service = Service(opts["config"])
		self.head = None           # the newest record seq read
		self.last_record = {}      # team -> at_ms of its newest record seen
		self.first_record = {}     # team -> at_ms of its oldest record seen
		self.last_ran = {}         # team -> ms it was last seen running (YGG-33)
		self.titles = {}           # story -> its title, from its new_story record (YGG-72)
		self.roster = None         # last good roster, as marshal-shim prints it
		self.activity = {}         # nickname -> deque of (read_at_ms, newest last_activity_at)
		self.cpu = {}              # session_id -> {"cores", "read_ms"}, from the last roster read
		self.cpu_at = 0            # when that read was made: effort.cpu_at_ms
		self.cpu_sampler = proc_cpu.Sampler() if proc_cpu is not None else None
		self.jobs = {}             # session_id -> proc_cpu.jobs' row, from the last roster read (YGG-82)
		self.marshal = {"up": False, "reason": "not read yet"}
		self.stalls = None
		self.roadmaps = None
		self.voyage = None         # the open rally's tally: {"seq", "after", "stories"} (YGG-65)
		self.service_down_since = None
		self.marshal_down_since = None
		self.projects = []         # the open rally's, as last read
		self.rally_name = ""
		self.trail = deque(maxlen=TRAIL_KEPT)
		self.need = None           # the inbox had items, as last read; None before
		self.events = []           # events waiting for the next "events" line
		# A gap in what was read: set by an outage, or by --after N. The next
		# probe's records are counted into it, and the state read after that
		# closes it with the inbox's need, as one backlog line.
		self.gap = None
		self.backlog = None        # a closed gap, ready to send
		self.unsent = []           # ticker records a state read's own probe found
		if opts.get("after") is not None:
			self.gap = self._open_gap(int(opts["after"]), None)

	@staticmethod
	def _open_gap(after, need_was):
		return {"from": after, "need_was": need_was, "counts": {"landed": 0, "rally_opened": 0, "rally_closed": 0},
			"latest": {}, "truncated": False}

	def lost(self):
		"""The service couldn't be read: what's missed from here is a backlog."""
		if self.gap is None and self.head is not None:
			self.gap = self._open_gap(self.head, self.need)

	# The ledger's tail. Returns the new ticker records, oldest first. The
	# first read only learns the recent past (each team's last record, the
	# gaps), unless --after N asked for what came after N. It also queues
	# the newest SEED_TICKER ticker records of that past in `unsent`, so a
	# restarted cockpit's ticker isn't blank (YGG-49). They raise no events:
	# a landing seen again at start is history, not news.
	def probe(self):
		seeding = self.head is None and self.gap is None
		past = []
		if self.head is None:
			top = self.service.get("/v1/export?after=%d" % (2 ** 62))
			head = int(top["head"]["seq"])
			known = self.gap["from"] if self.gap is not None else head
			after = max(0, min(known, head) - SEED_RECORDS)
			pages = EXPORT_PAGES + SEED_RECORDS // 200
		else:
			known = after = self.head
			pages = EXPORT_PAGES
		fresh = []
		head = after
		for _ in range(pages):
			page = self.service.get("/v1/export?after=%d" % after)
			for row in page.get("records", []):
				seq = int(row["seq"])
				try:
					rec = json.loads(row["record"])
				except (ValueError, KeyError, TypeError):
					continue
				r = self._note(seq, rec)
				if seq > known:
					fresh.append(r)
				elif seeding and r["change"] in TICKER:
					past.append(r)
				after = seq
			head = int(page["head"]["seq"])
			if after >= head or not page.get("records"):
				break
		if after < head and self.gap is not None:
			self.gap["truncated"] = True   # too far behind to page through
		self.head = max(after, head)
		if past:
			self.unsent.extend(past[-SEED_TICKER:])
		ticker = [r for r in fresh if r["change"] in TICKER]
		for r in ticker:
			self._event_of(r)
		return ticker

	def _event_of(self, r):
		kind = {"merge": "landed", "open_rally": "rally_opened", "close_rally": "rally_closed"}.get(r["change"])
		if not kind:
			return
		if self.gap is not None:
			self.gap["counts"][kind] += 1
			if kind == "landed":
				self.gap["latest"]["landed"] = {"story": r["story"], "commit": r.get("commit", "")}
			return
		e = {"kind": kind, "seq": r["seq"]}
		if kind == "landed":
			e.update({"story": r["story"], "commit": r.get("commit", ""), "team": r["team"]})
		else:
			e["rally"] = r.get("name") or self.rally_name
		self.events.append(e)

	def take_events(self):
		"""The next "events" line, or None: a closed backlog, else the events."""
		if self.backlog is not None:
			b, self.backlog = self.backlog, None
			self.events = []
			return b
		if not self.events:
			return None
		out, self.events = self.events, []
		return {"t": time.time(), "kind": "events", "events": out}

	def window(self):
		"""The stall window, ms, and what it came from."""
		by = {}
		for at, team, story in self.trail:
			if any(story.startswith(p + "-") for p in self.projects):
				by.setdefault((team, story), []).append(at)
		gaps = []
		for ats in by.values():
			ats.sort()
			gaps += [(b, b - a) for a, b in zip(ats, ats[1:]) if b > a]
		gaps.sort()
		gaps = [g for _, g in gaps[-GAPS_KEPT:]]
		if len(gaps) < GAPS_NEEDED:
			return STALL_WINDOW_MS, "default"
		mean = sum(gaps) / len(gaps)
		return int(min(STALL_WINDOW_MAX, max(STALL_WINDOW_MIN, mean))), "mean of %d gaps" % len(gaps)

	def _note(self, seq, rec):
		body = rec.get("body") or {}
		at = int(rec.get("at_ms", 0))
		team = body.get("team") or ""
		if not team:
			team = (rec.get("source") or {}).get("declared_name") or ""
		if team:
			self.last_record[team] = max(at, self.last_record.get(team, 0))
			self.first_record.setdefault(team, at)
			if body.get("story"):
				self.trail.append((at, team, str(body["story"])))
		out = {"seq": seq, "at_ms": at, "change": str(body.get("change", "")),
			"story": str(body.get("story", "")), "team": team}
		if body.get("commit"):
			out["commit"] = str(body["commit"])[:12]
		if body.get("change") == "open_rally" and body.get("name"):
			out["name"] = str(body["name"])
		return out

	def _note_activity(self, roster):
		"""Each nickname's newest last_activity_at at this roster read, and
		the CPU of this host's sessions (YGG-70)."""
		at = int(roster.get("read_at") or now_ms())
		newest = {}
		for s in roster.get("sessions", []):
			if not isinstance(s, dict):
				continue
			name = str(s.get("nickname", ""))
			last = (s.get("declared") or {}).get("last_activity_at")
			if name and isinstance(last, (int, float)):
				newest[name] = max(int(last), newest.get(name, 0))
		for name, last in newest.items():
			reads = self.activity.setdefault(name, deque())
			reads.append((at, last))
			while reads and reads[0][0] < at - EFFORT_WINDOW_MS - 60000:
				reads.popleft()
		if self.cpu_sampler is not None:
			host = socket.gethostname().split(".")[0].lower()
			roots = {}
			for s in roster.get("sessions", []):
				d = (s.get("declared") or {}) if isinstance(s, dict) else {}
				if str(d.get("machine", "")).split(".")[0].lower() == host and s.get("session_id") \
						and isinstance(d.get("pid"), int):
					roots[str(s["session_id"])] = d["pid"]
			try:
				self.cpu = self.cpu_sampler.sample(roots) or {}
				self.cpu_at = now_ms()
			except Exception as e:   # a reader's fault mustn't stop the feed
				log("proc_cpu: %s" % e)
				self.cpu = {}
			jobs = getattr(self.cpu_sampler, "jobs", None)   # a stand-in may have none
			try:
				self.jobs = (jobs(roots) or {}) if jobs else {}
			except Exception as e:
				log("proc_cpu jobs: %s" % e)
				self.jobs = {}

	@staticmethod
	def _stuck(effort, claimed, resting, now, waiting=False):
		"""effort.stuck_since_ms, its last activity, while the team is stuck
		(YGG-71); None otherwise. Unknown CPU isn't stuck: a long command and
		a hang look the same without it. Nor is a team parked in a Marshal
		wait (YGG-73): it's waiting on someone, the operator or a peer."""
		last = effort.get("last_activity_ms")
		if not claimed or resting or waiting or last is None or "cpu" not in effort:
			return None
		if now - last < STUCK_AFTER_MS or effort["cpu"] >= STUCK_CPU:
			return None
		return last

	def _effort(self, name, mine):
		"""A team's effort (YGG-70): active_frac, the share of roster reads in
		the trailing window in which its newest last_activity_at moved;
		last_activity_ms, that newest; and cpu, its sessions' process trees in
		cores, only when this host read some of them on this read."""
		reads = [r for r in self.activity.get(name, ())]
		now = reads[-1][0] if reads else now_ms()
		pairs = [(a, b) for a, b in zip(reads, reads[1:]) if b[0] >= now - EFFORT_WINDOW_MS]
		moved = sum(1 for a, b in pairs if b[1] > a[1])
		out = {"active_frac": round(moved / len(pairs), 3) if pairs else 0.0}
		lasts = [int((s.get("declared") or {}).get("last_activity_at") or 0) for s in mine]
		if any(lasts):
			out["last_activity_ms"] = max(lasts)
		got = [self.cpu[str(s.get("session_id"))] for s in mine if str(s.get("session_id")) in self.cpu]
		if got:
			out["cpu"] = round(sum(float(g["cores"]) for g in got), 3)
			out["cpu_at_ms"] = self.cpu_at   # when, not how long (proc_cpu's read_ms)
		out.update(self._team_jobs(mine))
		return out

	def _team_jobs(self, mine):
		"""YGG-82, not drawn yet: across a team's sessions read on this host,
		when its newest and oldest job process started, and the bounded wait
		(`timeout N ...`) ending last, preferring one still inside its limit."""
		rows = [self.jobs[str(s.get("session_id"))] for s in mine if str(s.get("session_id")) in self.jobs]
		out = {}
		news = [r["newest_child_ms"] for r in rows if "newest_child_ms" in r]
		olds = [r["oldest_child_ms"] for r in rows if "oldest_child_ms" in r]
		if news:
			out["newest_child_ms"] = max(news)
			out["oldest_child_ms"] = min(olds)
		bs = [r["bounded"] for r in rows if "bounded" in r]
		if bs:
			out["bounded"] = max(bs, key=lambda b: (b["inside"], b["ends_ms"]))
		return out

	@staticmethod
	def _waits_on_operator(activity):
		"""Whether a declared activity is Claude Code's `waiting` (YGG-89): bare
		from a shim before MAR-169, "waiting: <what for>" since."""
		a = str(activity or "")
		return a == "waiting" or a.startswith("waiting:")

	@staticmethod
	def _deaf_s(s, now):
		"""YGG-82, not drawn yet: how long, in whole seconds, session `s`
		(a roster row) has been deaf, or None. Deaf is connected and not parked
		in a Marshal wait, and either idle with no wake path (wake "none" or
		"unreachable") for DEAF_IDLE_MS, or declaring busy with no activity for
		DEAF_BUSY_MS. An ended session is off the roster, so never deaf; one
		mid-turn touches last_activity_at far more often than that."""
		if not isinstance(s, dict):
			return None
		rec = s.get("recorded") or {}
		d = s.get("declared") or {}
		if rec.get("waiting") or s.get("wake") == "waiting" or rec.get("bound_to_connection") is False:
			return None
		# Parked on its usage limit (MAR-165): known why it's quiet, so not deaf.
		if Feed._limited(s) is not None:
			return None
		last = d.get("last_activity_at")
		if not isinstance(last, (int, float)) or last <= 0:
			return None
		quiet = now - int(last)
		busy = str(d.get("activity") or "") == "busy" or s.get("wake") == "busy"
		if busy:
			return quiet // 1000 if quiet >= DEAF_BUSY_MS else None
		if s.get("wake") in ("none", "unreachable") and quiet >= DEAF_IDLE_MS:
			return quiet // 1000
		return None

	@staticmethod
	def _limited(s):
		"""MAR-165, not drawn yet: {"since_ms", "until_ms"} while roster row
		`s` is parked on its usage limit (its last turn ended on the limit and
		it hasn't run since; `recorded.usage_limited`, wake "limited"), with
		either time left out when the daemon doesn't know it; None otherwise.
		A daemon from before MAR-165 says neither, so nothing reads limited."""
		if not isinstance(s, dict):
			return None
		u = (s.get("recorded") or {}).get("usage_limited")
		if not isinstance(u, dict) and s.get("wake") != "limited":
			return None
		out = {}
		for key, field in (("since", "since_ms"), ("until", "until_ms")):
			v = u.get(key) if isinstance(u, dict) else None
			if isinstance(v, (int, float)) and not isinstance(v, bool) and v > 0:
				out[field] = int(v)
		return out

	@staticmethod
	def _usage_limited(teams):
		"""MAR-165, not drawn yet: {"teams", "all", "until_ms"} while any team
		in the picture is limited, for "why is nothing moving". `all` is true
		when every team that isn't resting and has a session on the roster is
		limited; `until_ms` is the earliest reset among the limited teams that
		know theirs, left out when none does. None when no team is limited."""
		limited = [t for t in teams if "usage_limited" in (t.get("session") or {})]
		if not limited:
			return None
		live = [t for t in teams if not t.get("resting") and (t.get("session") or {}).get("count")]
		out = {"teams": sorted(t["name"] for t in limited),
			"all": bool(live) and all("usage_limited" in t["session"] for t in live)}
		untils = [t["session"]["usage_limited"]["until_ms"] for t in limited
			if "until_ms" in t["session"]["usage_limited"]]
		if untils:
			out["until_ms"] = min(untils)
		return out

	def _deaf_off_tree(self, names, now):
		"""YGG-82, not drawn yet: the deaf sessions on no team in the picture
		(a1's, holding nothing), oldest first, for the watchman disc."""
		out = []
		for s in (self.roster or {}).get("sessions", []) if self.marshal.get("up") else []:
			if not isinstance(s, dict) or str(s.get("nickname", "")) in names:
				continue
			deaf = self._deaf_s(s, now)
			if deaf is not None:
				machine = str((s.get("declared") or {}).get("machine", "")).split(".")[0]
				out.append({"nickname": str(s.get("nickname", "")), "machine": machine, "deaf_s": deaf})
		return sorted(out, key=lambda r: -r["deaf_s"])

	@staticmethod
	def _crew_idle(teams, need, now):
		"""YGG-82, not drawn yet: {"since_ms"} while every team in the
		picture that isn't resting has sessions, none of them working, no job
		running, no operator need open, and has been so CREW_IDLE_MS since the
		newest activity among them; None otherwise, or when it can't be told
		(no roster read, or no team at all). A Marshal wait counts as idle:
		every agent parks in one between turns."""
		live = [t for t in teams if not t.get("resting")]
		if not live or need:
			return None
		lasts = []
		for t in live:
			sess = t.get("session")
			if sess is None or not sess.get("count") or sess.get("working") or t.get("running"):
				return None
			last = (t.get("effort") or {}).get("last_activity_ms")
			if last:
				lasts.append(int(last))
		if not lasts:
			return None
		since = max(lasts)
		return {"since_ms": since} if now - since >= CREW_IDLE_MS else None

	def read_roster(self):
		why = []
		ran = None          # the first reader that ran and knew the command: its failure is Marshal's
		# YGG-80: the real config dir, whatever the cockpit was given.
		env = {k: v for k, v in os.environ.items() if k != "XDG_CONFIG_HOME"}
		for line in [c.strip() for c in self.opts["roster"].split(",") if c.strip()]:
			argv = shlex.split(line)
			cmd = argv[0]
			try:
				out = subprocess.run(argv, capture_output=True, text=True, timeout=20, env=env)
			except (FileNotFoundError, PermissionError):
				why.append("%s isn't installed" % cmd)
				continue
			except subprocess.TimeoutExpired:
				why.append("%s took too long" % cmd)
				ran = ran or why[-1]
				continue
			if out.returncode != 0:
				first = (out.stderr.strip().splitlines() or ["failed"])[0]
				first = first.removeprefix("Error: ").removeprefix("error: ")
				if UNKNOWN_COMMAND.search(first):
					why.append("%s has no roster command" % line)
				else:
					why.append("%s: %s" % (cmd, first[:80]))
					ran = ran or why[-1]
				continue
			try:
				d = json.loads(out.stdout)
			except ValueError:
				why.append("%s printed no JSON" % cmd)
				ran = ran or why[-1]
				continue
			if isinstance(d, dict) and isinstance(d.get("sessions"), list):
				return d
			why.append("%s printed no roster" % cmd)
			ran = ran or why[-1]
		if ran is None:
			raise NoReader("no roster reader: " + "; ".join(why) if why else "no roster command given")
		# YGG-80: the first reader that ran says why, not a fallback after it.
		raise Down("no roster: " + ran)

	def read_stalls(self):
		# Rally's stalls read the roster their own way (RAL-199).
		# YGG-80: and from the real config dir, as the roster's readers.
		env = {k: v for k, v in os.environ.items() if k != "XDG_CONFIG_HOME"}
		env["RALLY_CONFIG"] = self.opts["config"]
		window_ms, window_from = self.window()
		try:
			out = subprocess.run([self.opts["rally"], "stalls", "--quiet-after", "%ds" % (window_ms // 1000)],
				capture_output=True, text=True, timeout=90, env=env)
			d = json.loads(out.stdout)
		except (FileNotFoundError, subprocess.TimeoutExpired, ValueError):
			return None
		rows = [{"team": str(p.get("team", "")), "row": str(p.get("row", ""))}
			for p in d.get("prompts", []) if isinstance(p, dict)]
		return {"window_ms": window_ms, "window_from": window_from, "rows": rows}

	def read_roadmaps(self, projects):
		out = []
		for prefix in projects:
			done = total = 0
			after = prefix + "-"
			for _ in range(20):
				page = self.service.get("/v1/stories?after=%s" % q(after))
				stories = page.get("stories") or {}
				ids = list(stories.keys()) if isinstance(stories, dict) else []
				ours = [i for i in ids if i.startswith(prefix + "-")]
				for i in ours:
					if i == prefix + "-0":
						continue
					total += 1
					if stories[i].get("state") == "verified":
						done += 1
				if len(ours) < len(ids) or not page.get("next"):
					break
				after = page["next"]
			out.append({"prefix": prefix, "done": done, "total": total})
		return out

	def read_voyage(self, open_rally, projects):
		"""The open rally's own stories (YGG-65), counted from the ledger from
		its open-rally record on: each story with a lifecycle record since,
		in the rally's projects, by its latest. Done is verified; open is
		claimed, submitted or sent back; a story only reserved, or released,
		is neither. Read on from where the last read stopped."""
		seq = int(open_rally.get("seq", 0) or 0)
		if seq <= 0:
			return None
		if self.voyage is None or self.voyage["seq"] != seq:
			self.voyage = {"seq": seq, "after": seq, "stories": {}}
		v = self.voyage
		head = v["after"]
		for _ in range(VOYAGE_PAGES):
			page = self.service.get("/v1/export?after=%d" % v["after"])
			for row in page.get("records", []):
				v["after"] = int(row["seq"])
				try:
					body = json.loads(row["record"]).get("body") or {}
				except (ValueError, KeyError, TypeError, AttributeError):
					continue
				state = VOYAGE_STATE.get(str(body.get("change", "")))
				story = str(body.get("story", ""))
				if state and story:
					v["stories"][story] = state
			head = int(page["head"]["seq"])
			if v["after"] >= head or not page.get("records"):
				break
		ours = {k: st for k, st in v["stories"].items()
			if any(k.startswith(p + "-") for p in projects) and not k.endswith("-0")}
		done = sum(1 for st in ours.values() if st == "verified")
		still = sum(1 for st in ours.values() if st in VOYAGE_OPEN)
		# As it stands, floored (YGG-69): a new claim lowers it, as it should.
		pct = (100 * done) // (done + still) if done + still else 0
		return {"done": done, "open": still, "total": done + still, "pct": pct, "since_seq": seq,
			"complete": v["after"] >= head}

	@staticmethod
	def _last_rally(rallies):
		"""The newest closed rally, as {"name", "closed_at_ms"}, or None."""
		best = None
		for r in rallies.get("rallies") or []:
			c = r.get("closed") if isinstance(r, dict) else None
			if isinstance(c, dict) and (best is None or int(c.get("seq", 0)) > int(best["closed"].get("seq", 0))):
				best = r
		if best is None:
			return None
		return {"name": str(best.get("name", "")), "closed_at_ms": int(best["closed"].get("at_ms", 0))}

	def voyage_check(self):
		"""--voyage: the open rally's tally with each story's state beside the
		service's own (/v1/stories), so a probe can check one by the other."""
		open_rally = self.service.get("/v1/rallies").get("open") or None
		if not open_rally:
			return {"kind": "voyage", "open": False}
		projects = list(open_rally.get("projects", []))
		v = self.read_voyage(open_rally, projects)
		ours = {k: st for k, st in self.voyage["stories"].items()
			if any(k.startswith(p + "-") for p in projects) and not k.endswith("-0")}
		service = {}
		for prefix in projects:
			after = prefix + "-"
			for _ in range(20):
				page = self.service.get("/v1/stories?after=%s" % q(after))
				stories = page.get("stories") or {}
				for k in ours:
					if k in stories:
						service[k] = str(stories[k].get("state", ""))
				if not page.get("next"):
					break
				after = page["next"]
		return {"kind": "voyage", "open": True, "name": open_rally.get("name", ""), "voyage": v,
			"stories": {k: {"helper": st, "service": service.get(k, "")} for k, st in sorted(ours.items())}}

	def tick_side_sources(self, due):
		"""Roster and stalls on their own clocks; each fails alone."""
		if due.get("roster"):
			try:
				self.roster = self.read_roster()
				self._note_activity(self.roster)
				self.marshal = {"up": True, "sessions": len(self.roster.get("sessions", [])),
					"read_at_ms": int(self.roster.get("read_at", now_ms()))}
				self.marshal_down_since = None
			except Down as e:
				if self.marshal_down_since is None:
					self.marshal_down_since = now_ms()
				self.marshal = {"up": False, "reason": str(e), "since_ms": self.marshal_down_since}
				if isinstance(e, NoReader):
					self.marshal["no_reader"] = True
		if due.get("stalls"):
			s = self.read_stalls()
			if s is not None:
				self.stalls = s

	def state(self, due_roadmaps):
		line = {"t": time.time(), "kind": "state", "interval": self.opts["interval"]}
		try:
			if self.head is None or self.gap is not None:
				self.unsent += self.probe()
			whoami = self.service.get("/v1/whoami")
			rallies = self.service.get("/v1/rallies")
			brief = self.service.get("/v1/brief")
			waiting = self.service.get("/v1/waiting")
			inbox = self.service.get("/v1/inbox")
			open_rally = rallies.get("open") or None
			projects = list(open_rally.get("projects", [])) if open_rally else []
			self.projects = projects
			self.rally_name = str(open_rally.get("name", "")) if open_rally else self.rally_name
			# The operator is needed while an urgent item waits: open items
			# alone (old questions) aren't a call (issue 1.8; as the
			# watchman's sigil reads it).
			need = int(inbox.get("urgent", 0)) > 0
			if due_roadmaps or self.roadmaps is None:
				self.roadmaps = self.read_roadmaps(projects)
			voyage = self.read_voyage(open_rally, projects) if open_rally else None
			self.service_down_since = None
			line["service"] = {"up": True, "read_at_ms": now_ms()}
			if whoami.get("commit"):
				line["service"]["commit"] = str(whoami["commit"])[:12]
			line["rally"] = {"open": bool(open_rally)}
			if not open_rally:
				# In berth the last voyage has arrived: it reads 100% (YGG-69).
				last = self._last_rally(rallies)
				if last is not None:
					line["rally"]["last"] = last
			if open_rally:
				line["rally"].update({"name": open_rally.get("name", ""), "projects": projects,
					"opened_at_ms": int(open_rally.get("at_ms", 0))})
				if voyage is not None:
					line["rally"]["voyage"] = voyage
				legs = self._legs(open_rally)
				if legs:
					line["rally"]["legs"] = legs
			line["ledger"] = {"head": self.head}
			line["roadmaps"] = self.roadmaps
			line["waiting"] = self._waiting(waiting, projects)
			line["inbox"] = {"open": int(inbox.get("open", 0)), "urgent": int(inbox.get("urgent", 0))}
			urgent_items = self._urgent_items(inbox)
			if urgent_items:
				line["inbox"]["items"] = urgent_items
			if self.stalls is not None:
				line["stalls"] = self.stalls
			line["teams"] = self._teams(open_rally, projects, brief) if open_rally else []
			# YGG-82, not drawn yet: deaf sessions on no team, and the crew idle.
			now = now_ms()
			deaf = self._deaf_off_tree({t["name"] for t in line["teams"]}, now)
			if deaf:
				line["deaf"] = deaf
			idle = self._crew_idle(line["teams"], need, now)
			if idle:
				line["crew_idle"] = idle
			# MAR-165, not drawn yet: which teams are parked on their usage
			# limit, whether that's all of them, and the earliest reset.
			limited = self._usage_limited(line["teams"])
			if limited:
				line["usage_limited"] = limited
			self._need(need)
		except Down as e:
			self.lost()
			if self.service_down_since is None:
				self.service_down_since = now_ms()
			line["service"] = {"up": False, "reason": str(e), "since_ms": self.service_down_since}
		line["marshal"] = self.marshal
		lamp = self._lamplighter()
		if lamp is not None:
			line["lamplighter"] = lamp
		if line["service"].get("up"):
			line["caretakers"] = self._caretakers(open_rally, brief, lamp)
		return line

	def _watchmen(self):
		"""The designated watchmen's names in the order Rally gives them
		(`rally designation`, RAL-51), or None with why."""
		try:
			d = self.service.get("/v1/designation")
		except Down as e:
			return None, "the designation can't be read (%s)" % e
		names = [str(w["name"]) for w in (d.get("watchmen") or []) if isinstance(w, dict) and w.get("name")]
		return names, "" if names else "no watchman is designated"

	def _caretakers(self, open_rally, brief, lamp):
		"""YGG-87: the watchman and the lamplighter, each as its own session:
		{"name", "state", "why"?, "activity", "wake", "status"?,
		"status_at_ms"?, "story"?, "part"?}. The watchman is whoever Rally's
		designation names, followed through the open rally's `succeeds`
		records to a nickname on Marshal's roster, as `rally digest` and
		Rally's runner watchdog find it (RAL-259); `designated` keeps the
		name it started from. The lamplighter is its report's `on_watch`,
		followed the same way. One nobody resolves to is {"name": "",
		"state": "none", "why"}: no caretaker on watch, never a stale name."""
		_, _, heir = self._succession(open_rally)
		sessions = (self.roster or {}).get("sessions", []) if self.marshal.get("up") else None
		on_roster = {str(s.get("nickname", "")) for s in sessions or [] if isinstance(s, dict)}
		out = {}
		names, why = self._watchmen()
		lw = (lamp or {}).get("on_watch") or ""
		for role, starts, why in (("watchman", names, why),
				("lamplighter", [lw] if lw else None, "" if lw else "no lamplighter on watch")):
			if sessions is None:
				out[role] = {"name": "", "state": "none", "why": "Marshal isn't read"}
				continue
			if not starts:
				out[role] = {"name": "", "state": "none", "why": why}
				continue
			name = next((self._fold(heir, n) for n in starts if self._fold(heir, n) in on_roster), "")
			if not name:
				out[role] = {"name": "", "state": "none",
					"why": "the %s (%s) isn't on Marshal's roster" % (role, ", ".join(starts))}
				continue
			out[role] = self._caretaker(name, [s for s in sessions if isinstance(s, dict)
				and str(s.get("nickname", "")) == name], brief, heir)
			if role == "watchman":
				out[role]["designated"] = next(n for n in starts if self._fold(heir, n) == name)
		return out

	def _caretaker(self, name, mine, brief, heir):
		state = self._state(mine, now_ms())
		acts = [str((s.get("declared") or {}).get("activity") or "idle") for s in mine]
		c = {"name": name, "state": state[0], "activity": next((a for a in acts if a != "idle"), "idle"),
			"wake": str(mine[0].get("wake", ""))}
		if state[1]:
			c["why"] = state[1]
		status = self._newest_status(mine)
		if status:
			c["status"] = status[0]
			if status[1]:
				c["status_at_ms"] = status[1]
		# Its newest open claim, in any project: its own, or one held under
		# a name it succeeds.
		claims = [x for x in brief.get("claims", []) if isinstance(x, dict)
			and self._fold(heir, str(x.get("team", ""))) == name]
		if claims:
			x = max(claims, key=lambda x: int(x.get("at_ms", 0)))
			c["story"] = str(x.get("story", ""))
			if x.get("part"):
				c["part"] = int(x["part"])
		return c

	def _need(self, need):
		"""The inbox read: an event when it crosses 0, or the gap's close."""
		if self.gap is not None:
			g, self.gap = self.gap, None
			b = {"t": time.time(), "kind": "events", "backlog": True, "from": g["from"], "to": self.head,
				"counts": g["counts"], "latest": g["latest"], "need": {"was": g["need_was"], "now": need}}
			if g["truncated"]:
				b["truncated"] = True
			self.backlog = b
		elif self.need is not None and need != self.need:
			self.events.append({"kind": "need_set" if need else "need_cleared", "seq": self.head})
		self.need = need

	@staticmethod
	def _legs(open_rally):
		"""The open rally's legs (RAL-212), as [{"leg", "title"}], in its order."""
		out = []
		for g in open_rally.get("legs") or []:
			if isinstance(g, dict) and g.get("leg"):
				out.append({"leg": str(g["leg"]), "title": str(g.get("title", ""))})
		return out

	TITLE_PAGES = 5

	def _story_title(self, story):
		"""A story's title, from its new_story record (YGG-72): read once
		from /v1/stories/<id>, newest history first, and kept. A story only
		readied has none, and is kept as none; a read that fails isn't kept,
		and the team goes untitled this read rather than the read failing."""
		if story in self.titles:
			return self.titles[story]
		path = "/v1/stories/%s" % q(story)
		try:
			for _ in range(self.TITLE_PAGES):
				page = self.service.get(path)
				for h in (page.get("detail") or {}).get("history") or []:
					change = h.get("change") if isinstance(h, dict) else None
					if isinstance(change, dict) and change.get("change") == "new_story":
						self.titles[story] = str(change.get("title", ""))
						return self.titles[story]
				if not page.get("earlier"):
					self.titles[story] = ""
					return ""
				path = "/v1/stories/%s?before=%d" % (q(story), int(page["earlier"]))
		except Down:
			pass
		return ""

	@staticmethod
	def _in(projects, story):
		return any(str(story).startswith(p + "-") for p in projects)

	URGENT_KEPT = 5

	def _urgent_items(self, inbox):
		"""The urgent items, for the band's detail card (YGG-45): what each asks,
		what it holds up, when and by whom, its record. Agent-written text,
		passed through plain; at most URGENT_KEPT, in the inbox's order."""
		out = []
		for it in inbox.get("items") or []:
			if not isinstance(it, dict) or not it.get("urgent") or it.get("closed"):
				continue
			holds = it.get("holds_up")
			if isinstance(holds, dict):
				holds = " ".join("%s %s" % (k, v) for k, v in holds.items())
			by = it.get("raised_by") or {}
			out.append({
				"seq": int(it.get("seq", 0)),
				"ask": str(it.get("ask") or ""),
				"note": str(it.get("note") or ""),
				"holds_up": str(holds or ""),
				"at_ms": int(it.get("at_ms", 0)),
				"raised_by": str(by.get("name") or by.get("team") or ""),
				"item": str(it.get("item") or ""),
			})
			if len(out) >= self.URGENT_KEPT:
				break
		return out

	def _waiting(self, waiting, projects):
		rows = []
		now = now_ms()
		for w in waiting.get("waiting", []):
			if not self._in(projects, w.get("story", "")):
				continue
			row = {"story": w.get("story", ""), "team": w.get("team", ""),
				"age_ms": max(0, now - int(w.get("submitted_at_ms", now)))}
			if w.get("part"):
				row["part"] = int(w["part"])
			reads = [r.get("commit") for r in w.get("requested_reads", []) if isinstance(r, dict) and r.get("commit")]
			if reads:
				row["read_commit"] = str(reads[-1])[:7]
			rows.append(row)
		return {"count": len(rows), "rows": rows}

	@staticmethod
	def _succession(open_rally):
		"""(names, succeeds, heir) of the open rally: its teams with the
		sessions added since it opened, each successor's predecessor, and each
		predecessor's newest successor (RAL-110: `rally rally-session add <new>
		--succeeds <old>`). A removed session drops out of both."""
		names = [str(t) for t in (open_rally or {}).get("teams", [])]
		succeeds = {}
		for e in (open_rally or {}).get("sessions", []):
			if not isinstance(e, dict):
				continue
			who = str(e.get("session", ""))
			if e.get("remove"):
				if who in names:
					names.remove(who)
				succeeds.pop(who, None)
				continue
			if who and who not in names:
				names.append(who)
			if e.get("succeeds"):
				succeeds[who] = str(e["succeeds"])
		# A predecessor with a successor isn't a row of its own: what Rally
		# still records under its name (a restart's claims stay on the old
		# team) shows on its newest successor's row, through a chain of
		# restarts. A successor's own claim, stall and records come first.
		heir = {}
		for who, old in succeeds.items():
			heir[old] = who  # in order added, so the newest successor wins
		return names, succeeds, heir

	@staticmethod
	def _fold(heir, name):
		"""`name`'s newest successor through a chain of restarts, or itself."""
		seen = {name}
		while name in heir and heir[name] not in seen:
			name = heir[name]
			seen.add(name)
		return name

	def _teams(self, open_rally, projects, brief):
		names, succeeds, heir = self._succession(open_rally)
		fold = lambda name: self._fold(heir, name)
		names = [n for n in names if n not in heir]
		claims = {}
		for own in (True, False):
			for c in brief.get("claims", []):
				if isinstance(c, dict) and self._in(projects, c.get("story", "")):
					team = fold(str(c.get("team", "")))
					if (team == str(c.get("team", ""))) == own:
						claims.setdefault(team, c)
						if team not in names:
							names.append(team)
		declared = {str(t.get("name", t.get("team", ""))): t for t in brief.get("teams", []) if isinstance(t, dict)}
		stall = {}
		for own in (True, False):
			for r in (self.stalls or {}).get("rows", []):
				if (fold(r["team"]) == r["team"]) == own:
					stall.setdefault(fold(r["team"]), r["row"])
		first_record, last_record = {}, {}
		for team, at in self.first_record.items():
			first_record[fold(team)] = min(at, first_record.get(fold(team), at))
		for team, at in self.last_record.items():
			last_record[fold(team)] = max(at, last_record.get(fold(team), at))
		sessions = (self.roster or {}).get("sessions", []) if self.marshal.get("up") else None
		out = []
		for name in names:
			t = {"name": name,
				"resting": str(declared.get(name, {}).get("status", "")) == "resting",
				"stall": stall.get(name, "")}
			if name in first_record:
				t["first_record_ms"] = first_record[name]
			if name in last_record:
				t["last_record_ms"] = last_record[name]
			if name in succeeds:
				t["succeeds"] = succeeds[name]
			c = claims.get(name)
			if c:
				t["story"] = str(c.get("story", ""))
				if c.get("part"):
					t["part"] = int(c["part"])
				t["claim_since_ms"] = int(c.get("at_ms", 0))
				# What it's for (YGG-72): the story's title, for the hover
				# line, and the leg it serves (RAL-212), for the threads.
				title = self._story_title(t["story"])
				if title:
					t["story_title"] = title
				if c.get("leg"):
					t["leg"] = str(c["leg"])
			if sessions is not None:
				mine = [s for s in sessions if s.get("nickname") == name]
				acts = [str((s.get("declared") or {}).get("activity") or "idle") for s in mine]
				working = [a for a in acts if a != "idle"]
				t["session"] = {"count": len(mine), "working": len(working),
					"names": sorted({str(s.get("nickname", "")) for s in mine}),
					"wake": str(mine[0].get("wake", "")) if mine else "",
					"activity": working[0] if working else ("idle" if mine else "")}
				# Its newest Marshal status and when it was set, by the daemon's
				# clock (MAR-118, YGG-79), for the hover line and the stale mark.
				status = self._newest_status(mine)
				if status:
					t["session"]["status"] = status[0]
					if status[1]:
						t["session"]["status_at_ms"] = status[1]
				# A team is working while a session declares anything but idle
				# (docs/stalls.md, rally's own rule).
				t["running"] = bool(working)
				# MAR-165, not drawn yet: limited while every session of it is
				# parked on its usage limit; the earliest start and reset known.
				lims = [self._limited(s) for s in mine]
				limited = bool(mine) and all(l is not None for l in lims)
				if limited:
					u = {}
					for field in ("since_ms", "until_ms"):
						known = [l[field] for l in lims if field in l]
						if known:
							u[field] = min(known)
					t["session"]["usage_limited"] = u
				if mine:
					t["effort"] = self._effort(name, mine)
					# A session parked in a Marshal wait (recorded.waiting, wake
					# "waiting") is waiting on someone, not stuck (YGG-73). Nor is a
					# team parked on its usage limit (MAR-165): it can't run.
					waiting = limited or any(bool((s.get("recorded") or {}).get("waiting")) or s.get("wake") == "waiting"
						for s in mine)
					stuck = self._stuck(t["effort"], bool(c), t["resting"], now_ms(), waiting)
					if stuck is not None:
						t["effort"]["stuck_since_ms"] = stuck
					# YGG-82, not drawn yet: deaf while every session of it is.
					deafs = [self._deaf_s(s, now_ms()) for s in mine]
					if all(d is not None for d in deafs):
						t["session"]["deaf_s"] = min(deafs)
				state = self._state(mine, now_ms())
				t["state"] = state[0]
				if state[1]:
					t["state_why"] = state[1]
				if working:
					self.last_ran[name] = now_ms()
			# Without a roster read `running` is unknown, and left out: Rally
			# holds the team's last known value rather than read it as idle.
			if name in self.last_ran:
				t["last_ran_ms"] = self.last_ran[name]
			out.append(t)
		return out

	@staticmethod
	def _state(mine, now):
		"""(state, why) of a team's or caretaker's sessions (roster rows), one
		rule for the branch and the caretakers' discs (YGG-87): "working"
		while any session declares busy (in a turn); "job" while none does
		and one is in a shell command (Marshal's `shell`: its own job runs,
		as a CI wait does); "unreachable" when it can't be woken: no session
		on the roster ("no session"), every session parked on its usage
		limit ("limited", MAR-165) or deaf ("deaf", YGG-82); otherwise
		"idle", a Marshal wait included, since every agent parks in one
		between turns. Ahead of those, "needs input" (YGG-89) while a session
		is blocked on its operator: Claude Code's `waiting` status, which
		Marshal's shim passes on as "waiting: <what for>" (MAR-169), why being
		that what-for ("input needed"), or "" from a shim before MAR-169. It's
		never "unreachable" or "idle": the operator is the one it waits on."""
		if not mine:
			return "unreachable", "no session"
		acts = [str((s.get("declared") or {}).get("activity") or "idle") for s in mine]
		if "busy" in acts:
			return "working", ""
		if "shell" in acts:
			return "job", ""
		waits = [a for a in acts if Feed._waits_on_operator(a)]
		if waits:
			return "needs input", waits[0].partition(":")[2].strip()
		if all(Feed._limited(s) is not None for s in mine):
			return "unreachable", "limited"
		if all(Feed._deaf_s(s, now) is not None for s in mine):
			return "unreachable", "deaf"
		return "idle", ""

	@staticmethod
	def _newest_status(mine):
		"""(text, set_at_ms) of the newest status among a team's sessions, or
		None. A status is dated by the daemon's `recorded.current_task_at`
		(Marshal MAR-118); one without it (a daemon from before) has 0, never
		a guessed time, and loses to any dated one."""
		best = None
		for s in mine:
			text = str((s.get("declared") or {}).get("current_task") or "").strip()
			if not text:
				continue
			try:
				at = int((s.get("recorded") or {}).get("current_task_at") or 0)
			except (TypeError, ValueError):
				at = 0
			if best is None or at > best[1]:
				best = (text, at)
		return best

	def _lamplighter(self):
		"""The lamplighter's report (helper/lamplighter_health.py, YGG-16), as
		the state line's `lamplighter` section. A report older than three of
		its own intervals is down: the lamplighter has gone quiet."""
		path = self.opts.get("lamplighter") or LAMPLIGHTER
		try:
			with open(path) as f:
				d = json.load(f)
		except FileNotFoundError:
			return {"up": False, "reason": "no lamplighter report at %s" % path}
		except (OSError, ValueError):
			return {"up": False, "reason": "the lamplighter's report can't be read"}
		if not isinstance(d, dict):
			return {"up": False, "reason": "the lamplighter's report can't be read"}
		every = float(d.get("interval", 60))
		at = int(d.get("at", 0))
		out = {"up": True, "read_at_ms": at, "interval": every, "on_watch": str(d.get("on_watch", "")),
			"reporter": d.get("reporter", {})}
		lamps = []
		for u in d.get("units", []):
			if isinstance(u, dict):
				lamps.append(self._lamp(u.get("name", u.get("unit", "")), u))
		# YGG-81: the Marshal pin check's lamp, after the viewer; YGG-83: the backups' after it;
		# YGG-90: the ci-local watchdog's last.
		for name in ("digest", "viewer", "pin-check", "backups", "ci-watchdog"):
			if isinstance(d.get(name), dict):
				lamps.append(self._lamp(name, d[name]))
		out["daemons"] = lamps
		out["lit"] = sum(1 for l in lamps if l["up"])
		for name, key in (("tmp", "tmp"), ("root", "disk")):
			u = d.get(name)
			if isinstance(u, dict) and int(u.get("total", 0)) > 0:
				out[key] = {"used": int(u["used"]), "total": int(u["total"]),
					"used_frac": round(int(u["used"]) / int(u["total"]), 4)}
		age = (now_ms() - at) / 1000.0
		if age > 3 * every:
			out["up"] = False
			out["reason"] = "the lamplighter's report is %d min old" % int(age // 60)
		return out

	@staticmethod
	def _lamp(name, u):
		lamp = {"name": str(name), "up": bool(u.get("up", False))}
		if not lamp["up"] and u.get("reason"):
			lamp["reason"] = str(u["reason"])
		# YGG-85: a lit lamp with something to say, such as a proof left out on purpose.
		if lamp["up"] and u.get("note"):
			lamp["note"] = str(u["note"])
		return lamp


# --- Main --------------------------------------------------------------------

def emit(d):
	sys.stdout.write(json.dumps(d, separators=(",", ":")) + "\n")
	sys.stdout.flush()


def parse_args(argv):
	opts = {"interval": 30.0, "probe": 10.0, "roster_every": 30.0, "stalls_every": 60.0,
		"roadmaps_every": 300.0, "once": False, "lamplighter": None, "after": None,
		"config": os.path.expanduser("~/.config/rally/viewer.json"),
		"rally": "rally", "roster": "rally roster,marshal-shim roster"}
	i = 0
	while i < len(argv):
		a = argv[i]
		if a == "--once":
			opts["once"] = True
		elif a == "--voyage":
			opts["voyage"] = True
		elif a in ("--interval", "--probe", "--roster-every", "--stalls-every", "--roadmaps-every") and i + 1 < len(argv):
			opts[a[2:].replace("-", "_")] = float(argv[i + 1])
			i += 1
		elif a == "--after" and i + 1 < len(argv) and argv[i + 1].isdigit():
			opts["after"] = int(argv[i + 1])
			i += 1
		elif a in ("--config", "--rally", "--roster", "--lamplighter") and i + 1 < len(argv):
			opts[a[2:]] = argv[i + 1]
			i += 1
		else:
			log("unknown argument %s" % a)
			sys.exit(2)
		i += 1
	return opts


def main(argv):
	opts = parse_args(argv)
	feed = Feed(opts)
	parent = os.getppid()
	if opts.get("voyage"):
		emit(feed.voyage_check())
		return 0
	if opts["once"]:
		feed.tick_side_sources({"roster": True})
		emit(feed.state(True))
		return 0
	clock = time.monotonic
	due_at = {"probe": 0.0, "state": 0.0, "roster": 0.0, "stalls": 0.0, "roadmaps": 0.0}
	every = {"probe": opts["probe"], "state": opts["interval"], "roster": opts["roster_every"],
		"stalls": opts["stalls_every"], "roadmaps": opts["roadmaps_every"]}
	def orphaned():
		"""The parent is gone, or it closed our stdout (a pipe whose reader
		closed polls as an error on the writer's end), so nobody reads."""
		if os.getppid() != parent:
			return True
		try:
			p = select.poll()
			p.register(sys.stdout.fileno(), select.POLLERR | select.POLLHUP)
			return bool(p.poll(0))
		except (AttributeError, OSError, ValueError):
			return False

	while True:
		now = clock()
		due = {k: now >= due_at[k] for k in due_at}
		for k in due:
			if due[k]:
				due_at[k] = now + every[k]
		# The roster first; stalls last, as they are slowest, so a state line
		# never waits on them (they reach the next one). Orphaned between any
		# two steps, it leaves at once.
		feed.tick_side_sources({"roster": due["roster"]})
		if orphaned():
			return 0
		if (due["probe"] or due["state"]) and feed.head is not None:
			try:
				fresh = feed.probe()
				if fresh:
					emit({"t": time.time(), "kind": "records", "after": fresh[0]["seq"] - 1, "records": fresh})
				if fresh or feed.gap is not None:
					due["state"] = True
					due_at["state"] = now + every["state"]
			except Down:
				feed.lost()
				due["state"] = True   # say so now, not at the heartbeat
		if due["state"]:
			emit(feed.state(due["roadmaps"]))
		if feed.unsent:
			emit({"t": time.time(), "kind": "records", "after": feed.unsent[0]["seq"] - 1, "records": feed.unsent})
			feed.unsent = []
		ev = feed.take_events()
		if ev is not None:
			emit(ev)
		if orphaned():
			return 0
		feed.tick_side_sources({"stalls": due["stalls"]})
		while clock() < min(due_at.values()):
			if orphaned():
				return 0
			time.sleep(0.25)


if __name__ == "__main__":
	try:
		sys.exit(main(sys.argv[1:]))
	except (BrokenPipeError, KeyboardInterrupt):
		# The cockpit closed the pipe: leave quietly, stderr included.
		try:
			sys.stdout = None
		except Exception:
			pass
		os._exit(0)
