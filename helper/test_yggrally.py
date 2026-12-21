#!/usr/bin/env python3
# Tests for yggrally against a fake Rally service: a real TLS server with a
# throwaway self-signed certificate (made by openssl), answering canned /v1
# replies. Nothing here reaches the real service or Marshal.
#   python3 -I helper/test_yggrally.py

import hashlib
import json
import os
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import yggrally  # noqa: E402

NOW = int(time.time() * 1000)


def _write(path, value):
	with open(path, "w") as f:
		json.dump(value, f)


def record(seq, change, team, story="YGG-1", **extra):
	body = dict({"change": change, "team": team, "story": story}, **extra)
	return {"seq": seq, "hash": "h", "record": json.dumps(
		{"version": 1, "kind": "declared", "source": {"declared_name": team}, "at_ms": NOW - (100 - seq) * 1000, "body": body})}


class FakeService:
	"""TLS on a loopback port; GET path -> canned JSON. Records each request."""

	def __init__(self, routes):
		self.routes = routes
		self.requests = []
		self.dir = tempfile.mkdtemp()
		self.cert = os.path.join(self.dir, "cert.pem")
		self.key = os.path.join(self.dir, "key.pem")
		subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256",
			"-nodes", "-keyout", self.key, "-out", self.cert, "-days", "1", "-subj", "/CN=rally"],
			check=True, capture_output=True)
		with open(self.cert) as f:
			der = ssl.PEM_cert_to_DER_cert(f.read())
		self.fingerprint = hashlib.sha256(der).hexdigest()
		self.sock = socket.socket()
		self.sock.bind(("127.0.0.1", 0))
		self.sock.listen(8)
		self.port = self.sock.getsockname()[1]
		self.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
		self.ctx.load_cert_chain(self.cert, self.key)
		threading.Thread(target=self._serve, daemon=True).start()

	def _serve(self):
		while True:
			try:
				conn, _ = self.sock.accept()
			except OSError:
				return
			threading.Thread(target=self._one, args=(conn,), daemon=True).start()

	def _one(self, conn):
		try:
			with self.ctx.wrap_socket(conn, server_side=True) as s:
				s.settimeout(5)
				data = b""
				while b"\r\n\r\n" not in data:
					piece = s.recv(4096)
					if not piece:
						break
					data += piece
				if not data:
					self.requests.append(None)   # handshake only: nothing sent
					return
				head = data.decode().split("\r\n")
				path = head[0].split()[1]
				self.requests.append({"path": path, "method": head[0].split()[0],
					"auth": [h for h in head if h.lower().startswith("authorization:")]})
				route = path.split("?")[0]
				if route == "/v1/export":
					after = int(path.split("after=")[1])
					reply = self.routes["export"](after)
				else:
					reply = self.routes.get(route)
					if callable(reply):
						reply = reply(path)
				if reply is None:
					body = json.dumps({"error": "no such route"}).encode()
					s.sendall(b"HTTP/1.1 404 Not Found\r\nContent-Length: %d\r\n\r\n%s" % (len(body), body))
					return
				body = json.dumps(reply).encode()
				# Chunked, as hyper may send it.
				s.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n"
					+ b"%x\r\n%s\r\n0\r\n\r\n" % (len(body), body))
		except (OSError, ssl.SSLError):
			self.requests.append(None)

	def pairing(self, fingerprint=None):
		path = os.path.join(self.dir, "viewer.json")
		with open(path, "w") as f:
			json.dump({"address": "127.0.0.1:%d" % self.port,
				"fingerprint": fingerprint or self.fingerprint, "token": "secret-token"}, f)
		return path


RECORDS = [record(i, k, t) for i, (k, t) in enumerate([
	("claim", "deft-pelican"), ("annotate", "deft-pelican"), ("submit", "steely-ridge"),
	("verify", "watchman"), ("team_state", "steely-ridge")], start=96)]


def routes(records=RECORDS):
	def export(after):
		fresh = [r for r in records if r["seq"] > after]
		return {"head": {"seq": max(r["seq"] for r in records)}, "records": fresh[:200]}
	return {
		"export": export,
		"/v1/whoami": {"credential": "viewer", "read_only": True, "commit": "07cd2233050e47431d"},
		"/v1/rallies": {"open": {"name": "0xC", "projects": ["YGG"], "teams": ["deft-pelican", "steely-ridge"],
			"at_ms": NOW - 3600000, "seq": 1}},
		"/v1/brief": {"claims": [
			{"story": "YGG-1", "team": "deft-pelican", "at_ms": NOW - 600000, "state": "claimed"},
			{"story": "YGG-7", "team": "balmy-earwig", "at_ms": NOW - 60000, "state": "claimed", "part": 2},
			{"story": "DSM-9", "team": "elsewhere", "at_ms": NOW, "state": "claimed"}],
			"teams": [{"name": "steely-ridge", "status": "resting"}]},
		"/v1/waiting": {"waiting": [
			{"story": "YGG-2", "team": "steely-ridge", "submitted_at_ms": NOW - 120000,
				"requested_reads": [{"commit": "c60f5ef0123"}]},
			{"story": "MAR-92", "team": "watchman", "submitted_at_ms": NOW - 9000000}]},
		"/v1/inbox": {"open": 3, "urgent": 1, "items": []},
		"/v1/stories": {"stories": {"YGG-0": {"state": "verified"}, "YGG-1": {"state": "claimed"},
			"YGG-2": {"state": "verified"}, "ZZZ-1": {"state": "ready"}}},
	}


class Fixture(unittest.TestCase):
	def setUp(self):
		self.tmp = tempfile.mkdtemp()

	def roster_cmd(self, roster=None, fail=None, name="fake-roster"):
		"""A fake `<cmd> roster` on disk: prints `roster`, or fails with `fail`."""
		path = os.path.join(self.tmp, name)
		with open(path, "w") as f:
			f.write("#!/bin/sh\n")
			if fail:
				f.write("echo 'Error: %s' >&2\nexit 2\n" % fail)
			else:
				f.write("cat <<'EOF'\n%s\nEOF\n" % json.dumps(roster))
		os.chmod(path, 0o755)
		return path

	def feed(self, service, roster_cmd, **opts):
		o = yggrally.parse_args([])
		o.update({"config": service.pairing(), "roster": roster_cmd, "rally": "/nonexistent/rally"}, **opts)
		return yggrally.Feed(o)


class StateTests(Fixture):
	def test_effort_from_the_roster_and_cpu(self):
		svc = FakeService(routes())
		host = __import__("socket").gethostname()
		def session(nick, sid, last, machine=host):
			return {"nickname": nick, "session_id": sid, "wake": "channel",
				"declared": {"activity": "busy", "last_activity_at": last, "machine": machine, "pid": 4242}}
		class Sampler:
			def __init__(self):
				self.roots = []
			def sample(self, roots):
				self.roots.append(dict(roots))
				return {"s1": {"cores": 0.5, "read_ms": NOW}, "s2": {"cores": 0.25, "read_ms": NOW + 5}}
		f = self.feed(svc, self.roster_cmd({"read_at": NOW, "sessions": []}))
		f.cpu_sampler = Sampler()
		# Six reads 30 s apart: deft-pelican's two sessions move on reads 2, 3 and 5;
		# steely-ridge never moves; elsewhere is on another machine.
		lasts = [100, 200, 300, 300, 400, 400]
		for i, last in enumerate(lasts):
			at = NOW + i * 30000
			self.roster_cmd({"read_at": at, "sessions": [
				session("deft-pelican", "s1", NOW + last), session("deft-pelican", "s2", NOW + 50),
				session("steely-ridge", "s3", NOW - 9000), session("steely-ridge", "s9", NOW - 9000, machine="a1")]})
			f.tick_side_sources({"roster": True})
		d = f.state(True)
		teams = {t["name"]: t for t in d["teams"]}
		e = teams["deft-pelican"]["effort"]
		self.assertEqual({k: v for k, v in e.items() if k != "cpu_at_ms"}, {"active_frac": 0.6,
			"last_activity_ms": NOW + 400, "cpu": 0.75}, "3 of 5 reads moved; cpu summed over its sessions")
		self.assertEqual(e["cpu_at_ms"], f.cpu_at, "cpu_at_ms is when it was read")
		self.assertLess(abs(e["cpu_at_ms"] - yggrally.now_ms()), 60000)
		self.assertEqual(teams["steely-ridge"]["effort"], {"active_frac": 0.0, "last_activity_ms": NOW - 9000},
			"never moved; no cpu read for it")
		self.assertNotIn("s9", f.cpu_sampler.roots[-1], "only this host's sessions are sampled")
		self.assertEqual(f.cpu_sampler.roots[-1].get("s1"), 4242)
		# Reads older than the window leave active_frac.
		for i in range(6, 18):
			self.roster_cmd({"read_at": NOW + i * 30000, "sessions": [session("deft-pelican", "s1", NOW + 400)]})
			f.tick_side_sources({"roster": True})
		self.assertEqual({t["name"]: t for t in f.state(False)["teams"]}["deft-pelican"]["effort"]["active_frac"], 0.0)
		# Roster unreadable: no effort at all, as with session.
		self.roster_cmd(fail="daemon not running")
		f.tick_side_sources({"roster": True})
		self.assertTrue(all("effort" not in t for t in f.state(False)["teams"]))

	def test_deaf_rule(self):
		"""YGG-82: deaf is not waiting and either idle with no wake path for
		10+ min, or a frozen busy for 30+ min."""
		now = yggrally.now_ms()
		deaf = yggrally.Feed._deaf_s
		def s(wake, activity, quiet_min, **rec):
			return {"wake": wake, "recorded": dict({"bound_to_connection": True, "waiting": False}, **rec),
				"declared": {"activity": activity, "last_activity_at": now - quiet_min * 60000}}
		self.assertEqual(deaf(s("none", "waiting", 500), now), 30000, "fervent-urchin: at its prompt, no wake path")
		self.assertEqual(deaf(s("unreachable", "idle", 11), now), 660, "its waiter can't reach the daemon (MAR-114)")
		self.assertIsNone(deaf(s("none", "idle", 9), now), "under 10 min: between a turn and the waiter re-arming")
		self.assertEqual(deaf(s("busy", "busy", 450), now), 27000, "trusty-ladybug: busy, but silent 7.5 h")
		self.assertIsNone(deaf(s("busy", "busy", 29), now), "mid-turn")
		self.assertIsNone(deaf(s("waiting", "idle", 600, waiting=True), now), "parked in a wait: wakeable")
		self.assertIsNone(deaf(s("none", "idle", 600, waiting=True), now), "recorded waiting wins")
		self.assertIsNone(deaf(s("none", "idle", 600, bound_to_connection=False), now), "not connected")
		self.assertIsNone(deaf(s("channel", "idle", 600), now), "a channel wakes it")
		self.assertIsNone(deaf({"wake": "none", "declared": {}}, now), "no activity time: unknown")

	def test_crew_idle_rule(self):
		"""YGG-82: every live team quiet 10+ min, no need; since its newest activity."""
		now = yggrally.now_ms()
		ci = yggrally.Feed._crew_idle
		def t(name, last_min, working=0, running=False, resting=False, count=1):
			return {"name": name, "resting": resting, "running": running,
				"session": {"count": count, "working": working}, "effort": {"last_activity_ms": now - last_min * 60000}}
		teams = [t("a", 40), t("b", 12), t("c", 3, resting=True)]
		self.assertEqual(ci(teams, False, now), {"since_ms": now - 12 * 60000}, "the resting team doesn't count")
		self.assertIsNone(ci(teams, True, now), "an operator need open")
		self.assertIsNone(ci([t("a", 40), t("b", 8)], False, now), "under 10 min")
		self.assertIsNone(ci([t("a", 40), t("b", 30, working=1)], False, now), "someone works")
		self.assertIsNone(ci([t("a", 40), t("b", 30, running=True)], False, now), "a job runs")
		self.assertIsNone(ci([t("a", 40), {"name": "b", "resting": False}], False, now), "no roster for one: can't tell")
		self.assertIsNone(ci([t("a", 40), t("b", 30, count=0)], False, now), "a team with no session")
		self.assertIsNone(ci([], False, now))

	def test_jobs_deaf_and_crew_idle_in_the_state(self):
		"""YGG-82: the fields reach the state line; nothing draws them yet."""
		svc = FakeService(routes())
		host = __import__("socket").gethostname()
		now = yggrally.now_ms()
		def session(nick, sid, wake, activity, quiet_min, machine=host):
			return {"nickname": nick, "session_id": sid, "wake": wake,
				"recorded": {"bound_to_connection": True, "waiting": wake == "waiting"},
				"declared": {"activity": activity, "last_activity_at": now - quiet_min * 60000,
					"machine": machine, "pid": 4242}}
		class Sampler:
			def sample(self, roots):
				return {}
			def jobs(self, roots):
				return {"s1": {"children": 2, "newest_child_ms": now - 60000, "oldest_child_ms": now - 900000,
					"bounded": {"limit_s": 560.0, "ends_ms": now + 200000, "inside": True, "what": "rally wait-green"}},
					"s3": {"children": 0}}
		f = self.feed(svc, self.roster_cmd({"read_at": NOW, "sessions": []}))
		f.cpu_sampler = Sampler()
		self.roster_cmd({"read_at": NOW, "sessions": [
			session("deft-pelican", "s1", "waiting", "idle", 20),
			session("steely-ridge", "s3", "none", "idle", 45),
			session("fervent-urchin", "s7", "none", "waiting", 500, machine="a1.local"),
			session("trusty-ladybug", "s8", "busy", "busy", 450, machine="a1.local"),
			session("calm-glowworm", "s9", "waiting", "idle", 500)]})
		f.tick_side_sources({"roster": True})
		d = f.state(True)
		teams = {t["name"]: t for t in d["teams"]}
		e = teams["deft-pelican"]["effort"]
		self.assertEqual((e["newest_child_ms"], e["oldest_child_ms"], e["bounded"]["what"]),
			(now - 60000, now - 900000, "rally wait-green"))
		self.assertNotIn("newest_child_ms", teams["steely-ridge"]["effort"], "nothing running under it")
		self.assertNotIn("deaf_s", teams["deft-pelican"]["session"], "parked in a wait")
		self.assertEqual(teams["steely-ridge"]["session"]["deaf_s"], 45 * 60)
		self.assertEqual(d["deaf"], [{"nickname": "fervent-urchin", "machine": "a1", "deaf_s": 30000},
			{"nickname": "trusty-ladybug", "machine": "a1", "deaf_s": 27000}], "off the tree, longest first")

	def test_usage_limited_rule(self):
		"""MAR-165: a row parked on its usage limit reads limited with what the
		daemon knows; an older daemon's row reads as before; limited isn't deaf."""
		now = yggrally.now_ms()
		lim = yggrally.Feed._limited
		def s(wake, usage=None, **extra):
			rec = {"bound_to_connection": True, "waiting": False}
			if usage is not None:
				rec["usage_limited"] = usage
			return dict({"wake": wake, "recorded": rec,
				"declared": {"activity": "waiting", "last_activity_at": now - 600 * 60000}}, **extra)
		self.assertEqual(lim(s("limited", {"since": now - 3600000, "until": now + 7200000})),
			{"since_ms": now - 3600000, "until_ms": now + 7200000})
		self.assertEqual(lim(s("limited", {"since": now - 3600000, "until": None})), {"since_ms": now - 3600000},
			"a reset the daemon doesn't know is left out, never guessed")
		self.assertEqual(lim(s("limited")), {}, "wake alone says limited, with no times")
		self.assertIsNone(lim(s("none")), "a daemon from before MAR-165: no field, no wake 'limited'")
		self.assertIsNone(lim(s("none", None)), "usage_limited null: not limited")
		self.assertIsNone(lim("not a row"))
		deaf = yggrally.Feed._deaf_s
		self.assertIsNone(deaf(s("limited", {"since": now - 3600000, "until": None}), now),
			"parked on its limit: known why it's quiet")
		self.assertEqual(deaf(s("none"), now), 36000, "the same row from an older daemon is deaf, as before")

	def test_usage_limited_in_the_state(self):
		"""MAR-165: each team's limit reaches the state line, and the summary says
		when every team is limited, with the earliest reset; nothing draws it."""
		svc = FakeService(routes())
		host = __import__("socket").gethostname()
		now = yggrally.now_ms()
		def session(nick, sid, wake, usage="absent", machine=host):
			rec = {"bound_to_connection": True, "waiting": False}
			if usage != "absent":
				rec["usage_limited"] = usage
			return {"nickname": nick, "session_id": sid, "wake": wake, "recorded": rec,
				"declared": {"activity": "waiting", "last_activity_at": now - 120 * 60000,
					"machine": machine, "pid": 4242}}
		f = self.feed(svc, self.roster_cmd({"read_at": NOW, "sessions": []}))
		def state(sessions):
			self.roster_cmd({"read_at": NOW, "sessions": sessions})
			f.tick_side_sources({"roster": True})
			d = f.state(True)
			return d, {t["name"]: t for t in d["teams"]}

		# Every live team limited: deft-pelican (claimed) and balmy-earwig (claimed);
		# steely-ridge is resting and doesn't count.
		d, teams = state([
			session("deft-pelican", "s1", "limited", {"since": now - 3600000, "until": now + 7200000}),
			session("balmy-earwig", "s2", "limited", {"since": now - 1800000, "until": now + 3600000}),
			session("steely-ridge", "s3", "none"),
			session("fervent-urchin", "s7", "limited", {"since": now - 3600000, "until": None}, machine="a1.local")])
		self.assertEqual(teams["deft-pelican"]["session"]["usage_limited"],
			{"since_ms": now - 3600000, "until_ms": now + 7200000})
		self.assertEqual(teams["deft-pelican"]["session"]["wake"], "limited")
		self.assertNotIn("stuck_since_ms", teams["deft-pelican"]["effort"], "a limited team can't run: not stuck")
		self.assertNotIn("deaf_s", teams["deft-pelican"]["session"])
		self.assertNotIn("usage_limited", teams["steely-ridge"]["session"])
		self.assertEqual(d["usage_limited"], {"teams": ["balmy-earwig", "deft-pelican"], "all": True,
			"until_ms": now + 3600000}, "the earliest reset among them")
		self.assertNotIn("deaf", d, "a1's limited session is off the tree and not deaf")

		# One live team still able to run: the summary names the limited one, not all.
		d, teams = state([
			session("deft-pelican", "s1", "limited", {"since": now - 3600000, "until": None}),
			session("balmy-earwig", "s2", "waiting")])
		self.assertEqual(d["usage_limited"], {"teams": ["deft-pelican"], "all": False},
			"no reset known: until_ms left out")
		self.assertEqual(teams["deft-pelican"]["session"]["usage_limited"], {"since_ms": now - 3600000})

		# A team with two sessions is limited only while both are.
		d, teams = state([
			session("deft-pelican", "s1", "limited", {"since": now - 3600000, "until": now + 7200000}),
			session("deft-pelican", "s1b", "waiting")])
		self.assertNotIn("usage_limited", teams["deft-pelican"]["session"])
		self.assertNotIn("usage_limited", d)

		# A daemon from before MAR-165: the same roster without the field reads as before.
		d, teams = state([session("deft-pelican", "s1", "none"), session("balmy-earwig", "s2", "waiting")])
		self.assertNotIn("usage_limited", d)
		for t in teams.values():
			self.assertNotIn("usage_limited", t.get("session", {}))

	def test_stuck_one_rule(self):
		now = yggrally.now_ms()
		st = yggrally.Feed._stuck
		quiet = {"last_activity_ms": now - 400000, "cpu": 0.05, "active_frac": 0.0}
		self.assertEqual(st(quiet, True, False, now), now - 400000, "a claim, quiet 6+ min, idle CPU: stuck since its last activity")
		self.assertIsNone(st(quiet, False, False, now), "no claim: not stuck")
		self.assertIsNone(st(quiet, True, True, now), "resting: not stuck")
		self.assertIsNone(st(dict(quiet, cpu=0.2), True, False, now), "0.2 cores is working: a long command")
		self.assertIsNone(st({"last_activity_ms": now - 400000}, True, False, now), "unknown CPU: can't tell, not stuck")
		self.assertIsNone(st(dict(quiet, last_activity_ms=now - 299000), True, False, now), "under 5 min: not yet")
		self.assertIsNone(st({"cpu": 0.0}, True, False, now), "no activity clock: not judged")
		self.assertIsNone(st(quiet, True, False, now, waiting=True), "parked in a Marshal wait: waiting on someone, not stuck")

	def test_stuck_on_the_state_line(self):
		now = yggrally.now_ms()
		r = routes()
		r["/v1/brief"]["claims"][0]["at_ms"] = now - 900000      # deft-pelican holds YGG-1
		f = self.feed(FakeService(r), self.roster_cmd({"read_at": now, "sessions": [
			{"nickname": "deft-pelican", "session_id": "s1", "declared": {"activity": "busy", "last_activity_at": now - 600000}},
			{"nickname": "steely-ridge", "session_id": "s2", "declared": {"activity": "idle", "last_activity_at": now - 600000}}]}))
		class Idle:
			def sample(self, roots):
				return {k: {"cores": 0.01, "read_ms": 1} for k in ("s1", "s2")}
		f.cpu_sampler = Idle()
		f.tick_side_sources({"roster": True})
		teams = {t["name"]: t for t in f.state(True)["teams"]}
		self.assertEqual(teams["deft-pelican"]["effort"].get("stuck_since_ms"), now - 600000)
		self.assertNotIn("stuck_since_ms", teams["steely-ridge"]["effort"], "no claim (and resting): not stuck")
		for parked in ({"recorded": {"waiting": True}}, {"wake": "waiting"}):
			self.roster_cmd({"read_at": now, "sessions": [dict({"nickname": "deft-pelican", "session_id": "s1",
				"declared": {"activity": "idle", "last_activity_at": now - 600000}}, **parked)]})
			f.tick_side_sources({"roster": True})
			teams = {t["name"]: t for t in f.state(True)["teams"]}
			self.assertNotIn("stuck_since_ms", teams["deft-pelican"]["effort"], "parked %s: not stuck" % parked)

	def test_effort_survives_a_failing_cpu_reader(self):
		f = self.feed(FakeService(routes()), self.roster_cmd({"read_at": NOW, "sessions": [
			{"nickname": "deft-pelican", "session_id": "s1", "declared": {"last_activity_at": NOW}}]}))
		class Broken:
			def sample(self, roots):
				raise OSError("no /proc")
		f.cpu_sampler = Broken()
		f.tick_side_sources({"roster": True})
		e = {t["name"]: t for t in f.state(True)["teams"]}["deft-pelican"]["effort"]
		self.assertEqual(e, {"active_frac": 0.0, "last_activity_ms": NOW})

	def test_voyage_counts_the_open_rallys_own_stories(self):
		recs = [record(s, c, "t", story=st) for s, c, st in [
			(10, "claim", "YGG-1"), (11, "submit", "YGG-1"),          # before the open: not this voyage
			(12, "claim", "YGG-9"),
			(20, "open_rally", ""),
			(21, "new_story", "YGG-2"), (22, "claim", "YGG-2"), (23, "submit", "YGG-2"), (24, "verify", "YGG-2"),
			(25, "merge", "YGG-2"), (26, "evidence_check", "YGG-2"),     # done stays done
			(27, "verify", "YGG-1"),                                     # submitted before, verified now: done
			(28, "claim", "YGG-3"), (29, "submit", "YGG-3"), (30, "send_back", "YGG-3"),   # open
			(31, "new_story", "YGG-4"),                                  # only reserved: neither
			(32, "claim", "YGG-5"), (33, "release", "YGG-5"),            # released: neither
			(34, "claim", "YGG-6"),                                      # open
			(35, "submit", "YGG-0"), (36, "claim", "RAL-7"),             # roadmap, another project: no
			(37, "evidence_check", "YGG-9")]]                            # no lifecycle since: no
		r = routes(recs)
		r["/v1/rallies"]["open"]["seq"] = 20
		f = self.feed(FakeService(r), self.roster_cmd({"read_at": NOW, "sessions": []}))
		v = f.state(True)["rally"]["voyage"]
		self.assertEqual(v, {"done": 2, "open": 2, "total": 4, "pct": 50, "since_seq": 20, "complete": True})
		recs.append(record(38, "verify", "t", story="YGG-6"))
		v = f.state(False)["rally"]["voyage"]
		self.assertEqual((v["done"], v["open"], v["total"]), (3, 1, 4), "read on from where it stopped")
		r["/v1/rallies"]["open"]["seq"] = 36
		v = f.state(False)["rally"]["voyage"]
		self.assertEqual(v["total"], 1, "a new rally starts its own count")

	def test_voyage_pct_fresh_as_it_stands_and_berth(self):
		recs = [record(20, "open_rally", "t", story="")]
		r = routes(recs)
		r["/v1/rallies"] = {"open": {"name": "0xE Why", "projects": ["YGG"], "seq": 20, "at_ms": NOW},
			"rallies": [{"name": "0xE Why", "seq": 20},
				{"name": "0xD Roster", "seq": 5, "closed": {"seq": 19, "at_ms": NOW - 5}},
				{"name": "0xC Bridge", "seq": 1, "closed": {"seq": 4, "at_ms": NOW - 9}}]}
		f = self.feed(FakeService(r), self.roster_cmd({"read_at": NOW, "sessions": []}))
		def voyage():
			return f.state(False)["rally"]["voyage"]
		v = voyage()
		self.assertEqual((v["total"], v["pct"]), (0, 0), "fresh: no stories, 0%")
		recs += [record(21, "claim", "t", story="YGG-1"), record(22, "claim", "t", story="YGG-2"),
			record(23, "verify", "t", story="YGG-1")]
		self.assertEqual(voyage()["pct"], 50)
		recs += [record(24, "claim", "t", story="YGG-3"), record(25, "claim", "t", story="YGG-4")]
		v = voyage()
		self.assertEqual((v["done"], v["total"], v["pct"]), (1, 4, 25), "as it stands: a new claim lowers it")
		recs += [record(26, "verify", "t", story="YGG-2")]
		self.assertEqual(voyage()["pct"], 50)
		recs += [record(27, "verify", "t", story="YGG-3")]
		self.assertEqual(voyage()["pct"], 75)
		recs += [record(28, "submit", "t", story="YGG-4"), record(29, "send_back", "t", story="YGG-3")]
		self.assertEqual(voyage()["pct"], 50, "a send-back takes it down: 2 / 4")
		r["/v1/rallies"]["open"] = None
		r["/v1/rallies"]["rallies"][0]["closed"] = {"seq": 30, "at_ms": NOW}
		d = f.state(False)["rally"]
		self.assertEqual(d, {"open": False, "last": {"name": "0xE Why", "closed_at_ms": NOW}}, "berth: the last rally")
		r["/v1/rallies"]["open"] = {"name": "0xF Next", "projects": ["YGG"], "seq": 31, "at_ms": NOW}
		recs += [record(31, "open_rally", "t", story="")]
		v = voyage()
		self.assertEqual((v["total"], v["pct"], v["since_seq"]), (0, 0, 31), "reopened: fresh again")


	def test_urgent_items_for_the_card(self):
		r = routes()
		r["/v1/inbox"] = {"open": 3, "urgent": 1, "items": [
			{"seq": 5543, "urgent": True, "closed": None, "ask": "Replace the token", "note": "401 from GitHub",
				"holds_up": "service", "at_ms": NOW - 5000, "raised_by": {"name": None, "team": "rally"}, "item": "action"},
			{"seq": 129, "urgent": False, "closed": None, "ask": None, "note": "Choose a mailer",
				"holds_up": {"story": "CAT-9"}, "at_ms": NOW - 9000, "raised_by": {"name": "peppy-atoll"}, "item": "action"},
			{"seq": 7, "urgent": True, "closed": NOW, "ask": "done already", "holds_up": None}]}
		f = self.feed(FakeService(r), self.roster_cmd({"read_at": NOW, "sessions": []}))
		d = f.state(True)
		self.assertEqual(d["inbox"]["items"], [{"seq": 5543, "ask": "Replace the token", "note": "401 from GitHub",
			"holds_up": "service", "at_ms": NOW - 5000, "raised_by": "rally", "item": "action"}],
			"only open urgent items, plain")

	def test_state_line(self):
		svc = FakeService(routes())
		roster = {"read_at": NOW, "sessions": [
			{"nickname": "deft-pelican", "wake": "channel", "declared": {"activity": "busy"}},
			{"nickname": "deft-pelican", "wake": "none", "declared": {"activity": "idle"}},
			{"nickname": "steely-ridge", "wake": "waiting", "declared": {"activity": "idle"}}]}
		f = self.feed(svc, self.roster_cmd(roster))
		f.tick_side_sources({"roster": True})
		d = f.state(True)
		self.assertEqual(d["kind"], "state")
		self.assertTrue(d["service"]["up"])
		self.assertEqual(d["service"]["commit"], "07cd2233050e")
		self.assertEqual({k: v for k, v in d["rally"].items() if k != "voyage"},
			{"open": True, "name": "0xC", "projects": ["YGG"], "opened_at_ms": NOW - 3600000})
		self.assertEqual(d["ledger"], {"head": 100})
		self.assertEqual(d["roadmaps"], [{"prefix": "YGG", "done": 1, "total": 2}], "YGG-0 isn't counted; other prefixes aren't")
		self.assertEqual(d["waiting"]["count"], 1, "only the rally's projects")
		self.assertEqual(d["waiting"]["rows"][0]["read_commit"], "c60f5ef")
		self.assertEqual(d["inbox"], {"open": 3, "urgent": 1})
		self.assertEqual(d["marshal"]["up"], True)
		self.assertEqual(d["marshal"]["sessions"], 3)
		teams = {t["name"]: t for t in d["teams"]}
		self.assertEqual(sorted(teams), ["balmy-earwig", "deft-pelican", "steely-ridge"],
			"the rally's named teams and those holding its stories, not others")
		pel = teams["deft-pelican"]
		self.assertEqual((pel["story"], pel["claim_since_ms"]), ("YGG-1", NOW - 600000))
		self.assertEqual(pel["session"], {"count": 2, "working": 1, "names": ["deft-pelican"], "wake": "channel", "activity": "busy"})
		self.assertTrue(pel["running"], "a session declaring anything but idle is working")
		self.assertIn("last_record_ms", pel)
		self.assertTrue(teams["steely-ridge"]["resting"])
		self.assertFalse(teams["steely-ridge"]["running"])
		self.assertEqual(teams["balmy-earwig"]["part"], 2)
		self.assertEqual(teams["balmy-earwig"]["session"]["count"], 0)
		# GET only, every request carries the token, nothing else was asked.
		self.assertTrue(all(r and r["method"] == "GET" and r["auth"] == ["Authorization: Bearer secret-token"]
			for r in svc.requests))
		self.assertFalse(any(r["path"].startswith("/api/") for r in svc.requests))

	def test_each_teams_newest_status_and_when_the_daemon_set_it(self):
		"""YGG-79: a team's newest status, dated by the daemon's
		recorded.current_task_at (Marshal MAR-118); an undated one has no
		time, and a dated one wins over it."""
		roster = {"read_at": NOW, "sessions": [
			{"nickname": "deft-pelican", "declared": {"activity": "busy", "current_task": "older"},
				"recorded": {"current_task_at": NOW - 7200000}},
			{"nickname": "deft-pelican", "declared": {"activity": "idle", "current_task": "YGG-1: newest"},
				"recorded": {"current_task_at": NOW - 60000}},
			{"nickname": "deft-pelican", "declared": {"activity": "idle", "current_task": "undated"}},
			{"nickname": "steely-ridge", "declared": {"activity": "idle", "current_task": "from an old daemon"}}]}
		f = self.feed(FakeService(routes()), self.roster_cmd(roster))
		f.tick_side_sources({"roster": True})
		teams = {t["name"]: t for t in f.state(True)["teams"]}
		pel = teams["deft-pelican"]["session"]
		self.assertEqual((pel["status"], pel["status_at_ms"]), ("YGG-1: newest", NOW - 60000))
		ridge = teams["steely-ridge"]["session"]
		self.assertEqual(ridge["status"], "from an old daemon")
		self.assertNotIn("status_at_ms", ridge, "no daemon stamp, no time")
		self.assertNotIn("status", teams["balmy-earwig"]["session"], "no sessions, no status")

	def test_legs_and_each_teams_story_title(self):
		"""YGG-72: the open rally's legs, and each claimed story's title and
		leg; the title is read once, through `earlier`, and kept."""
		r = routes()
		r["/v1/rallies"]["open"]["legs"] = [{"leg": "1", "title": "How hard", "seq": 2},
			{"leg": "2", "title": "Why", "seq": 3}, {"title": "no id"}]
		r["/v1/brief"]["claims"][0]["leg"] = "2"
		first = {"detail": {"history": [{"seq": 9, "change": {"change": "claim", "story": "YGG-1"}}]},
			"earlier": 9}
		older = {"detail": {"history": [{"seq": 4, "change": {"change": "new_story", "story": "YGG-1",
			"title": "Threads to the legs"}}]}}
		pages = []
		def story(path):
			pages.append(path)
			return older if "before=9" in path else first
		r["/v1/stories/YGG-1"] = story
		r["/v1/stories/YGG-7"] = {"detail": {"history": [{"seq": 5, "change": {"change": "ready", "story": "YGG-7"}}]}}
		svc = FakeService(r)
		f = self.feed(svc, self.roster_cmd({"read_at": NOW, "sessions": []}))
		d = f.state(True)
		self.assertEqual(d["rally"]["legs"], [{"leg": "1", "title": "How hard"}, {"leg": "2", "title": "Why"}])
		teams = {t["name"]: t for t in d["teams"]}
		self.assertEqual(teams["deft-pelican"]["story_title"], "Threads to the legs")
		self.assertEqual(teams["deft-pelican"]["leg"], "2")
		self.assertNotIn("story_title", teams["balmy-earwig"], "readied, never titled")
		self.assertNotIn("leg", teams["balmy-earwig"])
		self.assertNotIn("story_title", teams["steely-ridge"], "no claim")
		self.assertEqual(pages, ["/v1/stories/YGG-1", "/v1/stories/YGG-1?before=9"])
		f.state(True)
		self.assertEqual(len(pages), 2, "kept, not read again")
		# A rally with no legs says none; an older service's claims carry none.
		del r["/v1/rallies"]["open"]["legs"]
		self.assertNotIn("legs", f.state(True)["rally"])

	def test_marshal_down_keeps_the_teams(self):
		svc = FakeService(routes())
		f = self.feed(svc, self.roster_cmd(fail="unknown argument: roster"))
		f.tick_side_sources({"roster": True})
		d = f.state(True)
		self.assertTrue(d["service"]["up"])
		self.assertFalse(d["marshal"]["up"])
		self.assertIn("has no roster command", d["marshal"]["reason"])
		self.assertTrue(d["marshal"].get("no_reader"), "a reader without the command is no reader, not Marshal down")
		self.assertTrue(d["teams"])
		self.assertTrue(all("session" not in t for t in d["teams"]), "no session facts without a roster read")
		self.assertTrue(all("running" not in t for t in d["teams"]), "running is unknown, not false, without a roster")

	def test_no_reader_is_not_marshal_unreachable(self):
		"""Missing readers and readers without the command: a caution, not
		Marshal down (YGG-42). Only a reader that runs and fails is that."""
		svc = FakeService(routes())
		unknown = self.roster_cmd(fail="unrecognized subcommand 'roster'")
		f = self.feed(svc, "/nonexistent/roster-reader,%s" % unknown)
		f.tick_side_sources({"roster": True})
		m = f.state(True)["marshal"]
		self.assertFalse(m["up"])
		self.assertTrue(m.get("no_reader"), m)
		self.assertIn("no roster reader", m["reason"])
		self.assertIn("roster-reader isn't installed", m["reason"])
		self.assertIn("has no roster command", m["reason"])
		f.opts["roster"] = "/nonexistent/roster-reader,%s" % self.roster_cmd(fail="could not reach the daemon at ws://localhost:6155 within 10s")
		f.tick_side_sources({"roster": True})
		m = f.state(True)["marshal"]
		self.assertFalse(m["up"])
		self.assertNotIn("no_reader", m, "a reader ran and couldn't reach the daemon: unreachable")
		self.assertIn("could not reach the daemon", m["reason"])

	def test_the_first_reader_that_runs(self):
		svc = FakeService(routes())
		roster = {"read_at": NOW, "sessions": [{"nickname": "deft-pelican", "wake": "channel", "declared": {"activity": "busy"}}]}
		f = self.feed(svc, "/nonexistent/roster-reader, %s" % self.roster_cmd(roster))
		f.tick_side_sources({"roster": True})
		self.assertTrue(f.state(True)["marshal"]["up"])
		self.assertEqual(yggrally.parse_args([])["roster"].split(","), ["rally roster", "marshal-shim roster"],
			"rally roster first, no extra binary (YGG-58); marshal-shim the fallback, marshal-roster retired (YGG-80)")

	def test_the_first_reader_that_ran_gives_the_reason(self):
		"""YGG-80: rally roster fails, then the fallback can't connect: Marshal
		is down with rally roster's reason, not the fallback's."""
		svc = FakeService(routes())
		first = self.roster_cmd(fail="no source gives a roster: tls pin mismatch", name="first")
		second = self.roster_cmd(fail="could not reach the daemon at ws://localhost:6155 within 10s", name="second")
		f = self.feed(svc, "/nonexistent/roster-reader,%s,%s" % (first, second))
		f.tick_side_sources({"roster": True})
		m = f.state(True)["marshal"]
		self.assertFalse(m["up"])
		self.assertNotIn("no_reader", m)
		self.assertEqual(m["reason"], "no roster: %s: no source gives a roster: tls pin mismatch" % first)

	def test_readers_run_with_the_real_config_dir(self):
		"""YGG-80: a cockpit given a scratch XDG_CONFIG_HOME still has its
		readers find ~/.config/marshal (the daemon's pin and token under TLS)."""
		svc = FakeService(routes())
		path = os.path.join(self.tmp, "env-roster")
		with open(path, "w") as out:
			out.write("#!/bin/sh\n")
			out.write('printf \'{"read_at": 1, "sessions": [], "xdg": "%s"}\' "${XDG_CONFIG_HOME-unset}"\n')
		os.chmod(path, 0o755)
		old = os.environ.get("XDG_CONFIG_HOME")
		os.environ["XDG_CONFIG_HOME"] = os.path.join(self.tmp, "scratch-config")
		try:
			f = self.feed(svc, path)
			self.assertEqual(f.read_roster()["xdg"], "unset")
		finally:
			if old is None:
				del os.environ["XDG_CONFIG_HOME"]
			else:
				os.environ["XDG_CONFIG_HOME"] = old

	def test_last_ran_holds_through_idle_and_marshal_down(self):
		svc = FakeService(routes())
		busy = {"read_at": NOW, "sessions": [{"nickname": "deft-pelican", "wake": "channel", "declared": {"activity": "busy"}}]}
		f = self.feed(svc, self.roster_cmd(busy))
		f.tick_side_sources({"roster": True})
		teams = {t["name"]: t for t in f.state(True)["teams"]}
		pel = teams["deft-pelican"]
		ran = pel["last_ran_ms"]
		self.assertTrue(pel["running"])
		self.assertLessEqual(abs(ran - yggrally.now_ms()), 5000)
		self.assertNotIn("last_ran_ms", teams["steely-ridge"], "never seen running")
		idle = {"read_at": NOW, "sessions": [{"nickname": "deft-pelican", "wake": "waiting", "declared": {"activity": "idle"}}]}
		f.opts["roster"] = self.roster_cmd(idle)
		f.tick_side_sources({"roster": True})
		pel = {t["name"]: t for t in f.state(True)["teams"]}["deft-pelican"]
		self.assertFalse(pel["running"])
		self.assertEqual(pel["last_ran_ms"], ran, "idle keeps the time it last ran")
		f.opts["roster"] = self.roster_cmd(fail="unknown argument: roster")
		f.tick_side_sources({"roster": True})
		pel = {t["name"]: t for t in f.state(True)["teams"]}["deft-pelican"]
		self.assertNotIn("running", pel)
		self.assertEqual(pel["last_ran_ms"], ran)

	def test_wrong_certificate_sends_nothing(self):
		svc = FakeService(routes())
		o = yggrally.parse_args([])
		o.update({"config": svc.pairing(fingerprint="00" * 32), "roster": self.roster_cmd(fail="x")})
		d = yggrally.Feed(o).state(True)
		self.assertFalse(d["service"]["up"])
		self.assertEqual(d["service"]["reason"], "the service's certificate doesn't match the pairing")
		self.assertNotIn("teams", d)
		self.assertIn("marshal", d, "Marshal is still reported")
		for _ in range(50):   # the server notes the bare handshake on its own thread
			if svc.requests:
				break
			time.sleep(0.05)
		self.assertTrue(svc.requests and all(r is None for r in svc.requests), "no request, so no token, went out")

	def test_unreachable_and_unpaired(self):
		o = yggrally.parse_args([])
		o.update({"config": os.path.join(self.tmp, "none.json"), "roster": self.roster_cmd(fail="x")})
		d = yggrally.Feed(o).state(True)
		self.assertEqual(d["service"]["reason"], "no pairing at %s" % o["config"])
		with socket.socket() as s:
			s.bind(("127.0.0.1", 0))
			port = s.getsockname()[1]
		path = os.path.join(self.tmp, "p.json")
		with open(path, "w") as fp:
			json.dump({"address": "127.0.0.1:%d" % port, "fingerprint": "ab", "token": "t"}, fp)
		o["config"] = path
		f = yggrally.Feed(o)
		d = f.state(True)
		self.assertTrue(d["service"]["reason"].startswith("the service can't be reached"))
		since = d["service"]["since_ms"]
		self.assertEqual(f.state(True)["service"]["since_ms"], since, "since is the outage's start")

	def test_older_service(self):
		r = routes()
		del r["/v1/inbox"]
		f = self.feed(FakeService(r), self.roster_cmd(fail="x"))
		d = f.state(True)
		self.assertFalse(d["service"]["up"])
		self.assertIn("older than this route: /v1/inbox", d["service"]["reason"])


class SuccessionTests(Fixture):
	def test_a_restart_names_its_predecessor(self):
		r = routes()
		r["/v1/rallies"] = {"open": dict(r["/v1/rallies"]["open"], sessions=[
			{"session": "keen-ridge", "remove": False, "succeeds": "steely-ridge"},
			{"session": "steely-ridge", "remove": True},
			{"session": "late-joiner", "remove": False}])}
		roster = {"read_at": NOW, "sessions": [{"nickname": "keen-ridge", "wake": "channel", "declared": {"activity": "busy"}}]}
		f = self.feed(FakeService(r), self.roster_cmd(roster))
		f.tick_side_sources({"roster": True})
		teams = {t["name"]: t for t in f.state(True)["teams"]}
		self.assertNotIn("steely-ridge", teams, "a removed session isn't a team")
		self.assertEqual(teams["keen-ridge"]["succeeds"], "steely-ridge")
		self.assertEqual(teams["keen-ridge"]["session"]["names"], ["keen-ridge"])
		self.assertIn("late-joiner", teams)
		self.assertNotIn("succeeds", teams["late-joiner"])

	def test_a_predecessor_folds_into_its_newest_successor(self):
		"""12-21's shape: restarted sessions' teams are still in the rally with
		no session, and their successors' claims are recorded under the old
		team. The old team isn't a row; its claim, title, leg, records and
		stall show on its newest successor's, through a chain. A dead team
		with no successor stays."""
		r = routes()
		r["/v1/rallies"] = {"open": dict(r["/v1/rallies"]["open"],
			teams=["rugged-gull", "jade-blenny", "sparkling-pronghorn", "lucid-stag", "lone-heron"],
			sessions=[
				{"session": "seafaring-springbok", "remove": False, "succeeds": "lucid-stag"},
				{"session": "alpine-polecat", "remove": False, "succeeds": "jade-blenny"},
				{"session": "petite-alder", "remove": False, "succeeds": "rugged-gull"},
				{"session": "sapphire-cove", "remove": False, "succeeds": "sparkling-pronghorn"},
				# a chain: sapphire-cove restarted again
				{"session": "misty-crane", "remove": False, "succeeds": "sapphire-cove"},
				{"session": "glacial-serval", "remove": False}])}
		r["/v1/brief"] = {"claims": [
			{"story": "YGG-168", "team": "jade-blenny", "at_ms": NOW - 60000, "state": "claimed", "leg": "2"},
			{"story": "YGG-120", "team": "sparkling-pronghorn", "at_ms": NOW - 90000, "state": "claimed"},
			# a successor's own claim comes before its predecessor's
			{"story": "YGG-200", "team": "rugged-gull", "at_ms": NOW - 70000, "state": "claimed"},
			{"story": "YGG-201", "team": "petite-alder", "at_ms": NOW - 50000, "state": "claimed"},
			{"story": "YGG-9", "team": "lone-heron", "at_ms": NOW - 80000, "state": "claimed"}],
			"teams": []}
		r["/v1/stories/YGG-168"] = {"detail": {"history": [{"seq": 7192, "change": {
			"change": "new_story", "story": "YGG-168", "title": "Reap the fake terminal"}}]}}
		for s in ("YGG-120", "YGG-200", "YGG-201", "YGG-9"):
			r["/v1/stories/" + s] = {"detail": {"history": []}}
		live = ["seafaring-springbok", "alpine-polecat", "petite-alder", "misty-crane", "glacial-serval"]
		roster = {"read_at": NOW, "sessions": [{"nickname": n, "wake": "channel", "declared": {"activity": "busy"}}
			for n in live]}
		f = self.feed(FakeService(r), self.roster_cmd(roster))
		f.tick_side_sources({"roster": True})
		f.stalls = {"rows": [{"team": "jade-blenny", "row": "claim-quiet"}]}
		f.first_record.update({"jade-blenny": NOW - 9000000, "alpine-polecat": NOW - 100000})
		f.last_record.update({"jade-blenny": NOW - 8000000, "alpine-polecat": NOW - 50000})
		teams = {t["name"]: t for t in f.state(True)["teams"]}
		for gone in ("rugged-gull", "jade-blenny", "sparkling-pronghorn", "lucid-stag", "sapphire-cove"):
			self.assertNotIn(gone, teams, "%s has a successor" % gone)
		mine = teams["alpine-polecat"]
		self.assertEqual(mine["succeeds"], "jade-blenny")
		self.assertEqual(mine["story"], "YGG-168")
		self.assertEqual(mine["story_title"], "Reap the fake terminal")
		self.assertEqual(mine["leg"], "2")
		self.assertEqual(mine["stall"], "claim-quiet")
		self.assertEqual(mine["first_record_ms"], NOW - 9000000, "the chain's oldest")
		self.assertEqual(mine["last_record_ms"], f.last_record["alpine-polecat"], "the chain's newest")
		self.assertEqual(mine["session"]["count"], 1)
		self.assertEqual(teams["misty-crane"]["story"], "YGG-120", "through the chain")
		self.assertEqual(teams["petite-alder"]["story"], "YGG-201", "its own claim first")
		self.assertNotIn("story", teams["seafaring-springbok"])
		self.assertEqual(teams["lone-heron"]["story"], "YGG-9", "no successor: it stays")
		self.assertEqual(teams["lone-heron"]["session"]["count"], 0)
		self.assertIn("glacial-serval", teams)
		self.assertEqual(sorted(teams), sorted(live + ["lone-heron"]))


class CaretakerTests(Fixture):
	"""YGG-87: each team's state word, and the watchman and lamplighter as
	their own sessions, on 12-21's live shapes."""

	def live(self, designation=None, sessions=None, on_watch="sapphire-cove", marshal_fail=None):
		r = routes()
		r["/v1/rallies"] = {"open": dict(r["/v1/rallies"]["open"], projects=["YGG", "MAR"],
			teams=["lucid-stag", "rugged-gull", "sparkling-pronghorn", "trusty-ladybug"],
			sessions=[
				{"session": "seafaring-springbok", "remove": False, "succeeds": "lucid-stag"},
				{"session": "petite-alder", "remove": False, "succeeds": "rugged-gull"},
				{"session": "glacial-serval", "remove": False},
				{"session": "sapphire-cove", "remove": False, "succeeds": "sparkling-pronghorn"}])}
		r["/v1/designation"] = designation if designation is not None else {
			"ended": False, "watchman": {"name": "lucid-stag", "seq": 5756, "scope": "all"},
			"watchmen": [{"name": "lucid-stag", "seq": 5756, "scope": "all", "credential": "watchman"}]}
		r["/v1/brief"] = {"claims": [
			{"story": "YGG-87", "team": "glacial-serval", "at_ms": NOW - 60000, "state": "claimed"},
			{"story": "RAL-260", "team": "rugged-gull", "at_ms": NOW - 90000, "state": "claimed"},
			# the watchman's own claim, under its predecessor, in another project
			{"story": "MAR-170", "team": "lucid-stag", "at_ms": NOW - 30000, "state": "claimed", "part": 2}],
			"teams": []}
		for s in ("YGG-87", "RAL-260", "MAR-170"):
			r["/v1/stories/" + s] = {"detail": {"history": []}}
		def row(nick, wake, act, task="", waiting=False, **rec):
			return {"nickname": nick, "session_id": nick + "-id", "wake": wake,
				"declared": {"activity": act, "current_task": task, "last_activity_at": NOW - 1000},
				"recorded": dict({"waiting": waiting, "bound_to_connection": True,
					"current_task_at": NOW - 5000 if task else 0}, **rec)}
		roster = {"read_at": NOW, "sessions": sessions if sessions is not None else [
			row("seafaring-springbok", "waiting", "idle", "Watchman: reading heads, clearing merges", True),
			row("petite-alder", "busy", "busy", "RAL-260 #349: adding drop check"),
			row("glacial-serval", "waiting", "shell", "YGG-87: caretakers in the feed", True),
			row("sapphire-cove", "waiting", "shell", "Lamplighter: ci-local slots now 4", True),
			dict(row("trusty-ladybug", "none", "idle"),
				declared={"activity": "idle", "last_activity_at": NOW - 3600000})]}
		lamp = os.path.join(self.tmp, "health.json")
		_write(lamp, {"at": NOW, "interval": 60, "on_watch": on_watch, "units": []})
		cmd = self.roster_cmd(fail=marshal_fail) if marshal_fail else self.roster_cmd(roster)
		f = self.feed(FakeService(r), cmd, lamplighter=lamp)
		f.tick_side_sources({"roster": True})
		return f.state(True)

	def test_each_team_says_its_state(self):
		teams = {t["name"]: t for t in self.live()["teams"]}
		self.assertEqual(teams["petite-alder"]["state"], "working")
		self.assertEqual(teams["glacial-serval"]["state"], "job")
		# parked in a Marshal wait between turns: idle, not stuck
		self.assertEqual(teams["seafaring-springbok"]["state"], "idle")
		# no wake path, quiet an hour: can't be woken
		self.assertEqual((teams["trusty-ladybug"]["state"], teams["trusty-ladybug"]["state_why"]),
			("unreachable", "deaf"))
		self.assertNotIn("state_why", teams["petite-alder"])

	def test_a_session_waiting_on_its_operator_needs_input(self):
		"""YGG-89: Claude Code's `waiting` (a prompt only the operator can
		answer), as Marshal's shim passes it on since MAR-169, or bare before,
		is "needs input" for a team and a caretaker alike: never unreachable,
		though it has no wake path and has been quiet an hour (YGG-82 still
		lists it deaf, which it is: mail can't wake it), and never idle."""
		def blocked(nick, act):
			return {"nickname": nick, "session_id": nick + "-id", "wake": "none",
				"declared": {"activity": act, "last_activity_at": NOW - 3600000},
				"recorded": {"waiting": False, "bound_to_connection": True}}
		s = [blocked("glacial-serval", "waiting: input needed"), blocked("petite-alder", "waiting"),
			blocked("seafaring-springbok", "waiting: input needed"),
			{"nickname": "sapphire-cove", "wake": "busy", "declared": {"activity": "busy"}}]
		d = self.live(sessions=s)
		teams = {t["name"]: t for t in d["teams"]}
		self.assertEqual((teams["glacial-serval"]["state"], teams["glacial-serval"]["state_why"]),
			("needs input", "input needed"))
		self.assertEqual(teams["petite-alder"]["state"], "needs input", "a shim from before MAR-169")
		self.assertNotIn("state_why", teams["petite-alder"], "a bare waiting says no what-for")
		# The rule itself: by prefix, bare, and nothing that only looks like it.
		st = lambda act: yggrally.Feed._state([{"declared": {"activity": act}}], NOW)
		self.assertEqual(st("waiting: input needed"), ("needs input", "input needed"))
		self.assertEqual(st("waiting: permission"), ("needs input", "permission"))
		self.assertEqual(st("waiting"), ("needs input", ""))
		self.assertEqual(st("waitingroom"), ("idle", ""))
		self.assertEqual(d["caretakers"]["watchman"]["state"], "needs input")
		# a busy session on the same team still reads working
		s[0] = dict(s[0], nickname="sapphire-cove")
		teams = {t["name"]: t for t in self.live(sessions=s)["teams"]}
		self.assertEqual(teams["sapphire-cove"]["state"], "working")

	def test_no_session_and_limited_are_unreachable(self):
		s = [{"nickname": "petite-alder", "wake": "limited", "declared": {"activity": "idle"},
			"recorded": {"usage_limited": {"since": NOW - 60000}}}]
		teams = {t["name"]: t for t in self.live(sessions=s)["teams"]}
		self.assertEqual((teams["petite-alder"]["state"], teams["petite-alder"]["state_why"]),
			("unreachable", "limited"))
		self.assertEqual((teams["glacial-serval"]["state"], teams["glacial-serval"]["state_why"]),
			("unreachable", "no session"))

	def test_the_watchman_is_the_designation_followed_to_the_roster(self):
		w = self.live()["caretakers"]["watchman"]
		self.assertEqual(w["name"], "seafaring-springbok")
		self.assertEqual(w["designated"], "lucid-stag")
		self.assertEqual(w["state"], "idle")
		self.assertEqual(w["status"], "Watchman: reading heads, clearing merges")
		self.assertEqual(w["status_at_ms"], NOW - 5000)
		# its claim, held under the name it succeeds, in any project
		self.assertEqual((w["story"], w["part"]), ("MAR-170", 2))

	def test_the_lamplighter_is_on_watch_followed_to_the_roster(self):
		lamp = self.live(on_watch="sparkling-pronghorn")["caretakers"]["lamplighter"]
		self.assertEqual(lamp["name"], "sapphire-cove")
		self.assertEqual((lamp["state"], lamp["activity"]), ("job", "shell"))
		self.assertEqual(lamp["status"], "Lamplighter: ci-local slots now 4")
		self.assertNotIn("story", lamp)

	def test_nobody_on_watch_is_said_plainly_never_a_stale_name(self):
		gone = [s for s in [{"nickname": "petite-alder", "wake": "busy", "declared": {"activity": "busy"}}]]
		c = self.live(sessions=gone)["caretakers"]
		self.assertEqual((c["watchman"]["name"], c["watchman"]["state"]), ("", "none"))
		self.assertIn("lucid-stag", c["watchman"]["why"])
		self.assertEqual((c["lamplighter"]["name"], c["lamplighter"]["state"]), ("", "none"))
		c = self.live(designation={"watchmen": []}, on_watch="")["caretakers"]
		self.assertEqual(c["watchman"], {"name": "", "state": "none", "why": "no watchman is designated"})
		self.assertEqual(c["lamplighter"]["why"], "no lamplighter on watch")

	def test_marshal_down_or_no_designation_route(self):
		c = self.live(marshal_fail="connection refused")["caretakers"]
		self.assertEqual(c["watchman"]["state"], "none")
		self.assertEqual(c["lamplighter"]["why"], "Marshal isn't read")
		# a service without the designation route: the rest of the line stands
		r = self.live(designation={})
		self.assertEqual(r["caretakers"]["watchman"]["why"], "no watchman is designated")
		self.assertTrue(r["service"]["up"])


class ProbeTests(Fixture):
	def test_seed_then_only_new_ticker_records(self):
		records = list(RECORDS)
		svc = FakeService(routes(records))
		f = self.feed(svc, self.roster_cmd(fail="x"))
		self.assertEqual(f.probe(), [], "the first read only seeds")
		self.assertEqual(f.head, 100)
		seeded = [r for r in RECORDS if json.loads(r["record"])["body"]["change"] in yggrally.TICKER][-yggrally.SEED_TICKER:]
		self.assertEqual([r["seq"] for r in f.unsent], [r["seq"] for r in seeded],
			"the newest ticker records go out at start, so the ticker isn't blank (YGG-49)")
		self.assertEqual(f.events, [], "and raise no events")
		f.unsent = []
		self.assertEqual(f.last_record["steely-ridge"], NOW - 0 * 1000)
		records.append(record(101, "merge", "deft-pelican", commit="fec64ee0123456789"))
		records.append(record(102, "annotate", "deft-pelican"))
		fresh = f.probe()
		self.assertEqual([r["seq"] for r in fresh], [101], "only the ticker's kinds")
		self.assertEqual(fresh[0], {"seq": 101, "at_ms": NOW + 1000, "change": "merge",
			"story": "YGG-1", "team": "deft-pelican", "commit": "fec64ee01234"})
		self.assertEqual(f.head, 102)
		self.assertEqual(f.probe(), [])


class EventTests(Fixture):
	def setUp(self):
		super().setUp()
		self.records = list(RECORDS)
		self.routes = routes(self.records)
		self.svc = FakeService(self.routes)

	def test_events_from_records_and_the_inbox(self):
		f = self.feed(self.svc, self.roster_cmd(fail="x"))
		f.state(True)
		self.assertIsNone(f.take_events(), "the first read is a baseline, not news")
		self.records.append(record(101, "merge", "deft-pelican", commit="fec64ee0123456789"))
		self.records.append(record(102, "close_rally", "watchman", story=""))
		self.routes["/v1/inbox"] = {"open": 22, "urgent": 0}   # old questions only
		self.assertEqual(len(f.probe()), 2)
		f.state(False)
		ev = f.take_events()
		self.assertEqual([e["kind"] for e in ev["events"]], ["landed", "rally_closed", "need_cleared"])
		self.assertEqual(ev["events"][0], {"kind": "landed", "seq": 101, "story": "YGG-1",
			"commit": "fec64ee01234", "team": "deft-pelican"})
		self.assertEqual(ev["events"][1]["rally"], "0xC")
		self.assertIsNone(f.take_events())
		self.routes["/v1/inbox"] = {"open": 22, "urgent": 0}
		f.state(False)
		self.assertIsNone(f.take_events(), "open items alone don't call the operator")
		self.routes["/v1/inbox"] = {"open": 23, "urgent": 1}
		f.state(False)
		self.assertEqual([e["kind"] for e in f.take_events()["events"]], ["need_set"])

	def test_an_outage_is_one_backlog_line(self):
		f = self.feed(self.svc, self.roster_cmd(fail="x"))
		f.state(True)                      # inbox has 3: need was true
		good = f.service.pairing
		f.service.pairing = ("127.0.0.1:1", good[1], good[2])   # down
		d = f.state(False)
		self.assertFalse(d["service"]["up"])
		self.assertIsNotNone(f.gap)
		for seq, change in [(101, "merge"), (102, "merge"), (103, "open_rally"), (104, "claim")]:
			self.records.append(record(seq, change, "deft-pelican", commit="c%d" % seq))
		self.routes["/v1/inbox"] = {"open": 0, "urgent": 0}
		f.service.pairing = good           # back
		self.assertEqual([r["seq"] for r in f.probe()], [101, 102, 103, 104], "the missed records reach the ticker")
		self.assertIsNone(f.take_events(), "nothing one by one while the gap is open")
		f.state(False)
		b = f.take_events()
		self.assertEqual(b["kind"], "events")
		self.assertTrue(b["backlog"])
		self.assertEqual((b["from"], b["to"]), (100, 104))
		self.assertEqual(b["counts"], {"landed": 2, "rally_opened": 1, "rally_closed": 0})
		self.assertEqual(b["latest"]["landed"]["commit"], "c102")
		self.assertEqual(b["need"], {"was": True, "now": False})
		self.assertNotIn("events", b)
		self.assertIsNone(f.take_events(), "one line, once")
		self.records.append(record(105, "merge", "deft-pelican", commit="c105"))
		f.probe()
		self.assertEqual([e["kind"] for e in f.take_events()["events"]], ["landed"], "events again after")

	def test_after_n_on_respawn(self):
		f = self.feed(self.svc, self.roster_cmd(fail="x"), after=97)
		f.gap = f._open_gap(97, None)
		f.state(True)
		self.assertEqual([r["seq"] for r in f.unsent], [98, 99], "the ticker's kinds after 97")
		b = f.take_events()
		self.assertTrue(b["backlog"])
		self.assertEqual((b["from"], b["to"]), (97, 100))
		self.assertEqual(b["need"], {"was": None, "now": True})

	def test_loop_sends_the_backlog_for_after(self):
		self.records.append(record(101, "merge", "deft-pelican", commit="c101"))
		p = subprocess.Popen([sys.executable, "-I", os.path.join(HERE, "yggrally.py"), "--after", "99",
			"--config", self.svc.pairing(), "--roster", self.roster_cmd(fail="x"), "--rally", "/nonexistent"],
			stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
		lines = [json.loads(p.stdout.readline()) for _ in range(3)]
		p.stdout.close()
		p.wait(timeout=10)
		self.assertEqual([l["kind"] for l in lines], ["state", "records", "events"])
		self.assertEqual([r["seq"] for r in lines[1]["records"]], [101])
		self.assertEqual(lines[2]["counts"]["landed"], 1)


class WindowTests(Fixture):
	def feed_with(self, gaps_min, story="YGG-1"):
		f = yggrally.Feed(yggrally.parse_args([]))
		f.projects = ["YGG"]
		at = 0
		f.trail.append((at, "t", story))
		for g in gaps_min:
			at += g * 60000
			f.trail.append((at, "t", story))
		return f

	def test_default_until_five_gaps(self):
		self.assertEqual(self.feed_with([20, 20, 20, 20]).window(), (30 * 60000, "default"))

	def test_mean_clamped(self):
		self.assertEqual(self.feed_with([20, 30, 40, 50, 60]).window(), (40 * 60000, "mean of 5 gaps"))
		self.assertEqual(self.feed_with([1] * 8).window(), (15 * 60000, "mean of 8 gaps"))
		self.assertEqual(self.feed_with([300] * 6).window(), (60 * 60000, "mean of 6 gaps"))

	def test_last_twenty_gaps_only_in_the_rally(self):
		f = self.feed_with([60] * 10 + [20] * 20)
		self.assertEqual(f.window(), (20 * 60000, "mean of 20 gaps"))
		self.assertEqual(self.feed_with([20] * 6, story="DSM-1").window(), (30 * 60000, "default"),
			"other projects' records don't count")

	def test_gaps_are_per_team_and_story(self):
		f = yggrally.Feed(yggrally.parse_args([]))
		f.projects = ["YGG"]
		for i in range(6):   # two teams interleaved: no gap between them counts
			f.trail.append((i * 60000, "a", "YGG-1"))
			f.trail.append((i * 60000 + 1000, "b", "YGG-2"))
		self.assertEqual(f.window(), (15 * 60000, "mean of 10 gaps"))


class LamplighterTests(Fixture):
	def report(self, **over):
		d = {"at": NOW, "interval": 60, "on_watch": "sparkling-pronghorn", "reporter": {"sha256": "abc"},
			"units": [{"name": "rally", "unit": "rally.service", "scope": "system", "up": True, "state": "active/running"},
				{"name": "ci-local", "unit": "ci-local.service", "scope": "user", "up": False,
					"state": "failed/failed", "reason": "ci-local.service is failed/failed (exit-code)"}],
			"digest": {"up": True, "pid": 1}, "viewer": {"up": True, "address": "127.0.0.1:7300"},
			"tmp": {"used": 4, "total": 16}, "root": {"used": 1, "total": 2}}
		d.update(over)
		return d

	def test_report_passes_through_and_goes_stale(self):
		path = os.path.join(self.tmp, "lamp.json")
		f = yggrally.Feed(dict(yggrally.parse_args([]), lamplighter=path))
		self.assertEqual(f._lamplighter()["reason"], "no lamplighter report at %s" % path)
		_write(path, self.report())
		d = f._lamplighter()
		self.assertTrue(d["up"])
		self.assertEqual((d["read_at_ms"], d["interval"], d["on_watch"]), (NOW, 60.0, "sparkling-pronghorn"))
		self.assertEqual([l["name"] for l in d["daemons"]], ["rally", "ci-local", "digest", "viewer"])
		self.assertEqual(d["daemons"][1], {"name": "ci-local", "up": False,
			"reason": "ci-local.service is failed/failed (exit-code)"})
		self.assertEqual(d["lit"], 3)
		self.assertEqual(d["tmp"], {"used": 4, "total": 16, "used_frac": 0.25})
		self.assertEqual(d["disk"]["used_frac"], 0.5)
		_write(path, self.report(at=NOW - 600000))
		d = f._lamplighter()
		self.assertFalse(d["up"])
		self.assertEqual(d["reason"], "the lamplighter's report is 10 min old")
		_write(path, self.report(at=NOW - 170000))
		self.assertTrue(f._lamplighter()["up"], "under three intervals is fresh")
		_write(path, "[1, 2]")
		self.assertEqual(f._lamplighter()["reason"], "the lamplighter's report can't be read")

	def test_default_path(self):
		path = os.path.join(self.tmp, "health.json")
		old, yggrally.LAMPLIGHTER = yggrally.LAMPLIGHTER, path
		self.addCleanup(setattr, yggrally, "LAMPLIGHTER", old)
		f = yggrally.Feed(yggrally.parse_args([]))
		self.assertEqual(f._lamplighter()["reason"], "no lamplighter report at %s" % path)
		_write(path, self.report())
		self.assertTrue(f._lamplighter()["up"], "read without --lamplighter")


class ReporterTests(Fixture):
	def setUp(self):
		super().setUp()
		import lamplighter_health
		self.lh = lamplighter_health

	def fake_systemctl(self, body):
		d = os.path.join(self.tmp, "bin")
		os.makedirs(d, exist_ok=True)
		p = os.path.join(d, "systemctl")
		with open(p, "w") as f:
			f.write("#!/bin/sh\n" + body + "\n")
		os.chmod(p, 0o755)
		old = os.environ["PATH"]
		os.environ["PATH"] = d + os.pathsep + old
		self.addCleanup(os.environ.__setitem__, "PATH", old)

	def test_units_up_down_missing(self):
		self.fake_systemctl("""case "$*" in
*good*) printf 'LoadState=loaded\\nActiveState=active\\nSubState=running\\nResult=success\\nActiveEnterTimestamp=@1700000000\\n';;
*bad*) printf 'LoadState=loaded\\nActiveState=failed\\nSubState=failed\\nResult=exit-code\\nActiveEnterTimestamp=\\n';;
*) printf 'LoadState=not-found\\nActiveState=inactive\\n';;
esac""")
		up = self.lh.unit("g", "good.service", "user")
		self.assertEqual(up, {"name": "g", "unit": "good.service", "scope": "user", "up": True,
			"state": "active/running", "since_ms": 1700000000000})
		bad = self.lh.unit("b", "bad.service", "system")
		self.assertFalse(bad["up"])
		self.assertEqual(bad["reason"], "bad.service is failed/failed (exit-code)")
		gone = self.lh.unit("n", "none.service", "user")
		self.assertEqual((gone["up"], gone["state"]), (False, "not-found"), "reported, not dropped")

	def test_digest_and_viewer(self):
		pidfile = os.path.join(self.tmp, "digest.pid")
		self.assertEqual(self.lh.digest(pidfile)["reason"], "no digest pidfile")
		_write(pidfile, {"pid": os.getpid()})
		self.assertEqual(self.lh.digest(pidfile), {"up": True, "pid": os.getpid()})
		_write(pidfile, {"pid": 2 ** 22 + 7})
		self.assertFalse(self.lh.digest(pidfile)["up"])
		s = socket.socket()
		s.bind(("127.0.0.1", 0)); s.listen(1)
		port = s.getsockname()[1]
		self.assertTrue(self.lh.viewer(("127.0.0.1", port))["up"])
		s.close()
		self.assertFalse(self.lh.viewer(("127.0.0.1", port))["up"])

	def test_pin_check_lamp(self):
		"""YGG-81: lit fresh and with no problem, behind or not; dark with the
		first problem; dark and stale when missing or past 30 minutes."""
		path = os.path.join(self.tmp, "pin.json")
		now = 1_797_589_633_201
		def status(**d):
			with open(path, "w") as f:
				json.dump(dict({"at_ms": now - 60_000, "ok": True, "problems": [], "behind": []}, **d), f)
			return self.lh.pin(path, now_ms=now)
		self.assertEqual(status(), {"up": True, "at_ms": now - 60_000})
		behind = status(ok=False, behind=["calm-glowworm@Murph (shim unknown unknown)"], behind_overdue=True,
			notes=["couldn't fetch castor/main; judged against the last fetch"])
		self.assertTrue(behind["up"], "sessions behind don't darken it, though the check's ok is false")
		self.assertEqual(behind["behind"], ["calm-glowworm@Murph (shim unknown unknown)"])
		self.assertTrue(behind["behind_overdue"], "overdue still doesn't darken it")
		self.assertEqual(behind["notes"], ["couldn't fetch castor/main; judged against the last fetch"])
		bad = status(ok=False, problems=["the running daemon isn't the deployed build", "the shim isn't either"])
		self.assertEqual((bad["up"], bad["reason"]), (False, "the running daemon isn't the deployed build"))
		old = status(at_ms=now - 31 * 60_000)
		self.assertEqual((old["up"], old["stale"], old["reason"]), (False, "old", "stale: last ran 31 min ago"))
		self.assertTrue(status(at_ms=now - 29 * 60_000)["up"], "within two runs")
		os.remove(path)
		gone = self.lh.pin(path, now_ms=now)
		self.assertEqual((gone["up"], gone["stale"]), (False, "missing"))
		self.assertEqual((gone["reason"], gone["path"]), ("stale: no status file", path))
		with open(path, "w") as f:
			f.write("{not json")
		self.assertEqual(self.lh.pin(path, now_ms=now), {"up": False, "reason": "the pin check's status can't be read"})
		# Through yggrally: a lamp named pin-check, its reason, no behind list.
		lamp = yggrally.Feed._lamp("pin-check", bad)
		self.assertEqual(lamp, {"name": "pin-check", "up": False, "reason": "the running daemon isn't the deployed build"})

	def test_ci_watchdog_lamp(self):
		"""YGG-90: the ci-local watchdog's status (Rally RAL-259), read as the
		pin check's is: lit fresh and with no problem; dark with the first
		problem; dark and stale when missing or past three 5-minute runs."""
		path = os.path.join(self.tmp, "watchdog.json")
		now = 1_797_893_038_727
		def status(**d):
			with open(path, "w") as f:
				json.dump(dict({"at_ms": now - 60_000, "ok": True, "problems": [], "alarms": {"stuck": None},
					"heartbeat": {"queued": 0}}, **d), f)
			return self.lh.watchdog(path, now_ms=now)
		self.assertEqual(status(), {"up": True, "at_ms": now - 60_000})
		bad = status(ok=False, problems=["ci-local.service isn't running (failed)", "no heartbeat it can read"],
			alarms={"stuck": 7290})
		self.assertEqual((bad["up"], bad["reason"], bad["alarm"]), (False, "ci-local.service isn't running (failed)", 7290))
		self.assertEqual(status(ok=False)["reason"], "the ci-local watchdog says it isn't ok", "not ok with no problem named is still dark")
		old = status(at_ms=now - 16 * 60_000)
		self.assertEqual((old["up"], old["stale"], old["reason"]), (False, "old", "stale: last ran 16 min ago"))
		self.assertTrue(status(at_ms=now - 14 * 60_000)["up"], "within three runs")
		self.assertEqual(status(problems=None)["reason"], "the ci-local watchdog's status can't be read")
		os.remove(path)
		gone = self.lh.watchdog(path, now_ms=now)
		self.assertEqual((gone["up"], gone["stale"], gone["reason"], gone["path"]), (False, "missing", "stale: no status file", path))
		with open(path, "w") as f:
			f.write("{not json")
		self.assertEqual(self.lh.watchdog(path, now_ms=now), {"up": False, "reason": "the ci-local watchdog's status can't be read"})
		# Through yggrally: a lamp named ci-watchdog, with its reason and nothing else.
		self.assertEqual(yggrally.Feed._lamp("ci-watchdog", bad),
			{"name": "ci-watchdog", "up": False, "reason": "ci-local.service isn't running (failed)"})

	def test_backups_lamp(self):
		"""YGG-83: lit while the dump is under 26 h old and the restore check under
		7 days 6 h and ok, neither unit failed; dark with the first problem, a
		missing status included; a check from before RAL-257 lit, as tables only."""
		d = os.path.join(self.tmp, "db-backups")
		os.makedirs(d)
		now = 1_797_758_260_126
		hour = 3600 * 1000
		fine = lambda unit: None
		def lamp(backup=None, restore=None, result=fine):
			for name, v in (("status.json", backup), ("restore-status.json", restore)):
				p = os.path.join(d, name)
				if v is None:
					if os.path.exists(p):
						os.remove(p)
				else:
					_write(p, v)
			return self.lh.backups(d, now_ms=now, result=result)
		dump = {"last_ok": "20261220T081937Z", "at_ms": now - 1 * hour, "rally_expect": "7073:84c7"}
		proved = {"ok": True, "run": "20261220T081937Z", "checked_at_ms": now - 2 * hour,
			"rows_match_the_dump": True, "rally": {"replayed_to": {"seq": 7073}}, "marshal": {"daemon_started": True}}
		lit = lamp(dump, proved)
		self.assertTrue(lit["up"], lit)
		self.assertEqual(lit["restore"]["proven"], ["rows_match_the_dump", "rally", "marshal"])
		self.assertEqual(lit["backup"]["rally_expect"], "7073:84c7")
		old_kind = lamp(dump, {"run": "20261220T081937Z", "checked_at_ms": now - 2 * hour, "rows": {"rally.rally_events": 7073}})
		self.assertTrue(old_kind["up"], "a check from before RAL-257 still lights it")
		self.assertEqual(old_kind["restore"]["proven"], ["tables only"])
		stale = lamp(dict(dump, at_ms=now - 27 * hour), proved)
		self.assertEqual((stale["up"], stale["reason"]), (False, "stale: the last backup is 27 h old"))
		self.assertTrue(lamp(dict(dump, at_ms=now - 25 * hour), proved)["up"], "within a day and two hours")
		failed = lamp(dump, {"ok": False, "run": "20261220T081937Z", "checked_at_ms": now - hour,
			"failed": "rally: rally check failed on the restored ledger", "last_ok": proved})
		self.assertEqual((failed["up"], failed["reason"]),
			(False, "the restore check failed: rally: rally check failed on the restored ledger"))
		weekly = lamp(dump, dict(proved, checked_at_ms=now - (7 * 24 + 7) * hour))
		self.assertEqual(weekly["reason"], "stale: the last restore check is 7 days old")
		self.assertTrue(lamp(dump, dict(proved, checked_at_ms=now - (7 * 24 + 5) * hour))["up"], "within a week and six hours")
		unit = lamp(dump, proved, result=lambda u: "%s's last run failed (exit-code)" % u if u == "db-backup.service" else None)
		self.assertEqual(unit["reason"], "db-backup.service's last run failed (exit-code)",
			"a failed dump keeps its last good status, so the unit says it at once")
		none = lamp(None, None)
		self.assertEqual((none["up"], none["reason"]), (False, "stale: no backup has run"))
		self.assertEqual(none["problems"], ["stale: no backup has run", "stale: no restore check has run"])
		with open(os.path.join(d, "status.json"), "w") as f:
			f.write("{not json")
		self.assertEqual(self.lh.backups(d, now_ms=now, result=fine)["reason"], "no backup status (unreadable)")
		# Through yggrally: a lamp named backups, with its reason.
		self.assertEqual(yggrally.Feed._lamp("backups", stale),
			{"name": "backups", "up": False, "reason": "stale: the last backup is 27 h old"})
		# YGG-85: a proof left out on purpose keeps it lit, with a note and each one's why.
		left_out = dict(proved, marshal=None, proven=["rows", "rally"], skipped=[
			{"what": "marshal", "why": "MARSHAL_DB=none"},
			{"what": "rally.second_copy", "why": "RALLY_BACKUP_DIR is empty: nothing ties the dump to the live ledger"}])
		noted = lamp(dump, left_out)
		self.assertTrue(noted["up"], noted)
		self.assertEqual(noted["note"], "partial")
		self.assertEqual(noted["restore"]["skipped"], ["marshal: MARSHAL_DB=none",
			"rally.second_copy: RALLY_BACKUP_DIR is empty: nothing ties the dump to the live ledger"])
		self.assertEqual(yggrally.Feed._lamp("backups", noted),
			{"name": "backups", "up": True, "note": "partial"})
		self.assertNotIn("note", lit, "nothing left out, no note")
		# Left out but failing for another reason: dark, and the note gives way to the reason.
		dark = lamp(dict(dump, at_ms=now - 27 * hour), left_out)
		self.assertEqual((dark["up"], "note" in dark), (False, False))
		self.assertEqual(yggrally.Feed._lamp("backups", dark)["reason"], "stale: the last backup is 27 h old")
		# A proof left out unasked fails the check (RAL-257): dark, as any failure.
		unasked = lamp(dump, {"ok": False, "run": "x", "checked_at_ms": now - hour,
			"failed": "20261220T081937Z: no dump is named marshal_061 (dumps: rally marshal_060), so Marshal's proof didn't run"})
		self.assertFalse(unasked["up"])

	def test_last_result_reads_the_user_unit(self):
		self.fake_systemctl("""case "$*" in
*db-backup*) printf 'LoadState=loaded\\nResult=exit-code\\n';;
*restore-check*) printf 'LoadState=loaded\\nResult=success\\n';;
*) printf 'LoadState=not-found\\n';;
esac""")
		self.assertEqual(self.lh._last_result("db-backup.service"), "db-backup.service's last run failed (exit-code)")
		self.assertIsNone(self.lh._last_result("restore-check.service"))
		self.assertEqual(self.lh._last_result("nope.service"), "nope.service isn't installed")

	def test_once_writes_atomically_and_yggrally_reads_it(self):
		self.fake_systemctl("printf 'LoadState=loaded\\nActiveState=active\\nSubState=running\\n'")
		out = os.path.join(self.tmp, "state", "health.json")
		pin = os.path.join(self.tmp, "pin-status.json")
		with open(pin, "w") as f:
			json.dump({"at_ms": int(time.time() * 1000), "ok": True, "problems": [], "behind": []}, f)
		backups = os.path.join(self.tmp, "db-backups")
		os.makedirs(backups)
		_write(os.path.join(backups, "status.json"), {"last_ok": "x", "at_ms": int(time.time() * 1000)})
		_write(os.path.join(backups, "restore-status.json"), {"ok": True, "run": "x", "checked_at_ms": int(time.time() * 1000)})
		watchdog = os.path.join(self.tmp, "ci-local-watchdog.json")
		_write(watchdog, {"at_ms": int(time.time() * 1000), "ok": True, "problems": [], "alarms": {"stuck": None}})
		self.assertEqual(self.lh.main(["--once", "--out", out, "--on-watch", "lamp", "--every", "45",
			"--pin-status", pin, "--backups", backups, "--watchdog-status", watchdog]), 0)
		self.assertEqual(os.listdir(os.path.dirname(out)), ["health.json"], "no temporary left behind")
		with open(out) as f:
			d = json.load(f)
		self.assertEqual((d["on_watch"], d["interval"]), ("lamp", 45.0))
		self.assertIn("sha256", d["reporter"])
		self.assertEqual([u["name"] for u in d["units"]], [u[0] for u in self.lh.UNITS])
		f = yggrally.Feed(dict(yggrally.parse_args([]), lamplighter=out))
		lamp = f._lamplighter()
		self.assertTrue(lamp["up"])
		self.assertEqual(len(lamp["daemons"]), len(self.lh.UNITS) + 5, "the units, digest, viewer, pin-check, backups and ci-watchdog")
		self.assertEqual(lamp["daemons"][-3:], [{"name": "pin-check", "up": True}, {"name": "backups", "up": True},
			{"name": "ci-watchdog", "up": True}])
		self.assertEqual(self.lh.main(["--bogus"]), 2)


class ProcessTests(Fixture):
	def test_once_prints_one_line(self):
		svc = FakeService(routes())
		out = subprocess.run([sys.executable, "-I", os.path.join(HERE, "yggrally.py"), "--once",
			"--config", svc.pairing(), "--roster", self.roster_cmd(fail="x"), "--rally", "/nonexistent"],
			capture_output=True, text=True, timeout=60)
		self.assertEqual(out.returncode, 0, out.stderr)
		lines = out.stdout.splitlines()
		self.assertEqual(len(lines), 1)
		self.assertTrue(json.loads(lines[0])["service"]["up"])

	def test_loop_runs_and_exits_when_the_pipe_closes(self):
		svc = FakeService(routes())
		p = subprocess.Popen([sys.executable, "-I", os.path.join(HERE, "yggrally.py"), "--interval", "1", "--probe", "0.5",
			"--config", svc.pairing(), "--roster", self.roster_cmd(fail="x"), "--rally", "/nonexistent"],
			stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
		first = json.loads(p.stdout.readline())
		seed = json.loads(p.stdout.readline())
		second = json.loads(p.stdout.readline())
		# The first state, then the ticker's seed (YGG-49), then the next state.
		self.assertEqual((first["kind"], seed["kind"], second["kind"]), ("state", "records", "state"))
		self.assertTrue(0 < len(seed["records"]) <= yggrally.SEED_TICKER)
		p.stdout.close()
		try:
			p.wait(timeout=10)
		except subprocess.TimeoutExpired:
			p.kill()
			self.fail("the helper outlived its closed pipe")
		err = p.stderr.read()
		p.stderr.close()
		self.assertNotIn("Traceback", err)

	def test_unknown_argument(self):
		out = subprocess.run([sys.executable, "-I", os.path.join(HERE, "yggrally.py"), "--bogus"],
			capture_output=True, text=True, timeout=10)
		self.assertEqual(out.returncode, 2)


if __name__ == "__main__":
	unittest.main(verbosity=1)
