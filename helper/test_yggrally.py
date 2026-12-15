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

	def roster_cmd(self, roster=None, fail=None):
		"""A fake `<cmd> roster` on disk: prints `roster`, or fails with `fail`."""
		path = os.path.join(self.tmp, "fake-roster")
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
		self.assertEqual(d["rally"], {"open": True, "name": "0xC", "projects": ["YGG"], "opened_at_ms": NOW - 3600000})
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

	def test_marshal_down_keeps_the_teams(self):
		svc = FakeService(routes())
		f = self.feed(svc, self.roster_cmd(fail="unknown argument: roster"))
		f.tick_side_sources({"roster": True})
		d = f.state(True)
		self.assertTrue(d["service"]["up"])
		self.assertFalse(d["marshal"]["up"])
		self.assertIn("unknown argument: roster", d["marshal"]["reason"])
		self.assertTrue(d["teams"])
		self.assertTrue(all("session" not in t for t in d["teams"]), "no session facts without a roster read")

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


class ProbeTests(Fixture):
	def test_seed_then_only_new_ticker_records(self):
		records = list(RECORDS)
		svc = FakeService(routes(records))
		f = self.feed(svc, self.roster_cmd(fail="x"))
		self.assertEqual(f.probe(), [], "the first read only seeds")
		self.assertEqual(f.head, 100)
		self.assertEqual(f.last_record["steely-ridge"], NOW - 0 * 1000)
		records.append(record(101, "merge", "deft-pelican", commit="fec64ee0123456789"))
		records.append(record(102, "annotate", "deft-pelican"))
		fresh = f.probe()
		self.assertEqual([r["seq"] for r in fresh], [101], "only the ticker's kinds")
		self.assertEqual(fresh[0], {"seq": 101, "at_ms": NOW + 1000, "change": "merge",
			"story": "YGG-1", "team": "deft-pelican", "commit": "fec64ee01234"})
		self.assertEqual(f.head, 102)
		self.assertEqual(f.probe(), [])


class LamplighterTests(Fixture):
	def test_report_passes_through_and_goes_stale(self):
		path = os.path.join(self.tmp, "lamp.json")
		f = yggrally.Feed(dict(yggrally.parse_args([]), lamplighter=path))
		self.assertEqual(f._lamplighter()["reason"], "no lamplighter report at %s" % path)
		_write(path, {"read_at_ms": NOW, "interval": 60, "daemons": [{"name": "rally", "up": True}]})
		d = f._lamplighter()
		self.assertTrue(d["up"])
		self.assertEqual(d["daemons"][0]["name"], "rally")
		_write(path, {"read_at_ms": NOW - 600000, "interval": 60})
		d = f._lamplighter()
		self.assertFalse(d["up"])
		self.assertEqual(d["reason"], "the lamplighter's report is 10 min old")
		self.assertIsNone(yggrally.Feed(yggrally.parse_args([]))._lamplighter(), "not asked, not reported")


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
		second = json.loads(p.stdout.readline())
		self.assertEqual((first["kind"], second["kind"]), ("state", "state"))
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
