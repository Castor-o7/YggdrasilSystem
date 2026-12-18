#!/usr/bin/env python3
# lamplighter_health — the lamplighter's health report for the cockpit (YGG-16).
#
# The lamplighter keeps the machine fit for a rally: the services up, /tmp
# and the disk not clogged. This writes what it watches as one small JSON
# file, which yggrally passes through to the cockpit's Lamplighter disc; a
# report older than three of its intervals counts there as a stall of its
# own, since a lamplighter gone quiet is how a rally stalls unseen.
#
# Read-only and rootless: `systemctl show` (system and user units), the
# digest's pidfile, a TCP connect to the rally viewer, statvfs. It changes
# nothing it reads. Linux (systemd). The units and the viewer are the
# lamplighter's list (sparkling-pronghorn, 2026-12-15).
#
#   lamplighter_health.py [--once | --every 60] [--out PATH] [--on-watch NAME]
#                         [--pin-status PATH]
#
# The report, written atomically (a sibling file, then a rename):
#   {"at": ms, "interval": s, "host", "on_watch", "reporter": {"commit"?, "sha256"},
#    "units": [{"name", "unit", "scope", "up", "state", "result"?, "since_ms"?, "reason"?}],
#    "digest": {"up", "pid"?, "reason"?},
#    "viewer": {"up", "address", "reason"?},
#    "pin-check": {"up", "at_ms"?, "stale"?, "path"?, "reason"?, "behind"?, "behind_overdue"?, "notes"?},
#    "tmp": {"used", "total"}, "root": {"used", "total"}}
# A unit is up while its ActiveState is active; anything else, a unit that
# can't be read included, is reported down with its state as the reason,
# never left out. The viewer is up while 127.0.0.1:7300 takes a connection
# (it answers 401 until sign-in, and that is still up). `reporter` says
# which script wrote it, so a stale reporter shows.
#
# `pin-check` (YGG-81) is jade-blenny's Marshal pin check (Rally RAL-241,
# scripts/murph/marshal-pin-check.sh): whether the running Marshal is the
# deployed build. Its status file is read, never written. Lit while it's
# fresh and names no problem; dark with its first problem as the reason;
# dark and "stale" when the file is missing or older than two of the check's
# 15-minute runs, the reason saying which. Sessions on an older shim
# ("behind") don't darken it: the check's own `ok` is false for them, so this
# goes by `problems`, and passes `behind`, `behind_overdue` and `notes` here
# for the lamplighter alone.

import hashlib
import json
import os
import signal
import socket
import subprocess
import sys
import time

OUT = os.path.expanduser("~/.local/state/lamplighter/health.json")
DIGEST_PID = os.path.expanduser("~/.config/rally/digest.pid")
# name, unit, scope: what a rally needs running (the watchman's D16 list).
UNITS = [
	("rally", "rally.service", "system"),
	("marshal", "marshal-daemon.service", "user"),
	("marshal-postgres", "marshal-postgres.service", "user"),
	("ci-local", "ci-local.service", "user"),
	("nerviewer", "edu.pdx.josh.nerviewer.service", "user"),
]
VIEWER = ("127.0.0.1", 7300)
PIN_STATUS = os.path.expanduser("~/.local/state/marshal-pin-check/status.json")
PIN_STALE_MS = 30 * 60 * 1000   # two of the check's 15-minute runs


def unit(name, unit_name, scope):
	cmd = ["systemctl"] + (["--user"] if scope == "user" else []) + [
		"show", unit_name, "-p", "LoadState,ActiveState,SubState,Result,ActiveEnterTimestamp", "--timestamp=unix"]
	row = {"name": name, "unit": unit_name, "scope": scope, "up": False}
	try:
		out = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
	except (FileNotFoundError, subprocess.TimeoutExpired) as e:
		row.update({"state": "unknown", "reason": "systemctl couldn't be asked (%s)" % e.__class__.__name__})
		return row
	props = dict(line.split("=", 1) for line in out.stdout.splitlines() if "=" in line)
	if props.get("LoadState") == "not-found":
		row.update({"state": "not-found", "reason": "no such unit"})
		return row
	active, sub = props.get("ActiveState", "unknown"), props.get("SubState", "")
	row["state"] = "%s/%s" % (active, sub) if sub else active
	row["up"] = active == "active"
	if props.get("Result") and props["Result"] != "success":
		row["result"] = props["Result"]
	since = props.get("ActiveEnterTimestamp", "")
	if since.startswith("@") and since[1:].isdigit():
		row["since_ms"] = int(since[1:]) * 1000
	if not row["up"]:
		row["reason"] = "%s is %s" % (unit_name, row["state"])
		if row.get("result"):
			row["reason"] += " (%s)" % row["result"]
	return row


def viewer(address=VIEWER):
	where = "%s:%d" % address
	try:
		with socket.create_connection(address, timeout=3):
			return {"up": True, "address": where}
	except OSError as e:
		return {"up": False, "address": where, "reason": "nothing answers at %s (%s)" % (where, e.strerror or e)}


def pin(path=PIN_STATUS, now_ms=None):
	"""The Marshal pin check's last run (YGG-81), as a lamp."""
	now_ms = int(time.time() * 1000) if now_ms is None else now_ms
	try:
		with open(path) as f:
			d = json.load(f)
	except FileNotFoundError:
		return {"up": False, "stale": "missing", "path": path, "reason": "stale: no status file"}
	except (OSError, ValueError):
		return {"up": False, "reason": "the pin check's status can't be read"}
	if not isinstance(d, dict) or not isinstance(d.get("at_ms"), int):
		return {"up": False, "reason": "the pin check's status can't be read"}
	out = {"up": True, "at_ms": d["at_ms"]}
	# For the lamplighter's report alone (lucid-stag): never the lamp's state.
	for key in ("behind", "notes"):
		if isinstance(d.get(key), list) and d[key]:
			out[key] = [str(b) for b in d[key]]
	if d.get("behind_overdue") is True:
		out["behind_overdue"] = True
	age = now_ms - d["at_ms"]
	if age > PIN_STALE_MS:
		out.update({"up": False, "stale": "old",
			"reason": "stale: last ran %d min ago" % (age // 60000)})
		return out
	problems = d.get("problems")
	if not isinstance(problems, list):
		return dict(out, up=False, reason="the pin check's status can't be read")
	if problems:
		out.update({"up": False, "reason": str(problems[0])})
	return out


def reporter():
	"""Which script this is: its commit when run from a checkout, and its hash."""
	here = os.path.abspath(__file__)
	with open(here, "rb") as f:
		out = {"sha256": hashlib.sha256(f.read()).hexdigest()[:12]}
	try:
		git = subprocess.run(["git", "-C", os.path.dirname(here), "log", "-1", "--format=%h", "--", here],
			capture_output=True, text=True, timeout=5)
		if git.returncode == 0 and git.stdout.strip():
			out["commit"] = git.stdout.strip()
	except (FileNotFoundError, subprocess.TimeoutExpired):
		pass
	return out


def digest(path=DIGEST_PID):
	try:
		with open(path) as f:
			pid = int(json.load(f)["pid"])
	except FileNotFoundError:
		return {"up": False, "reason": "no digest pidfile"}
	except (ValueError, KeyError, TypeError):
		return {"up": False, "reason": "the digest pidfile can't be read"}
	try:
		os.kill(pid, 0)
	except ProcessLookupError:
		return {"up": False, "pid": pid, "reason": "the digest's pid %d is gone" % pid}
	except PermissionError:
		pass   # alive, someone else's
	return {"up": True, "pid": pid}


def usage(path):
	s = os.statvfs(path)
	total = s.f_blocks * s.f_frsize
	return {"used": total - s.f_bfree * s.f_frsize, "total": total}


def report(interval, on_watch, digest_pid=DIGEST_PID, units=UNITS, viewer_at=VIEWER, me=None,
		pin_status=PIN_STATUS):
	return {
		"at": int(time.time() * 1000), "interval": interval,
		"host": socket.gethostname(), "on_watch": on_watch,
		"reporter": me or reporter(),
		"units": [unit(*u) for u in units],
		"digest": digest(digest_pid),
		"viewer": viewer(viewer_at),
		"pin-check": pin(pin_status),
		"tmp": usage("/tmp"), "root": usage("/"),
	}


def write(path, value):
	os.makedirs(os.path.dirname(path), exist_ok=True)
	tmp = "%s.%d.tmp" % (path, os.getpid())
	with open(tmp, "w") as f:
		json.dump(value, f, separators=(",", ":"))
		f.write("\n")
	os.replace(tmp, path)


def main(argv):
	every, once, out, on_watch = 60.0, False, OUT, os.environ.get("LAMPLIGHTER_NAME", "")
	pin_status = PIN_STATUS
	i = 0
	while i < len(argv):
		a = argv[i]
		if a == "--once":
			once = True
		elif a == "--every" and i + 1 < len(argv):
			every = float(argv[i + 1]); i += 1
		elif a == "--out" and i + 1 < len(argv):
			out = argv[i + 1]; i += 1
		elif a == "--on-watch" and i + 1 < len(argv):
			on_watch = argv[i + 1]; i += 1
		elif a == "--pin-status" and i + 1 < len(argv):
			pin_status = argv[i + 1]; i += 1
		else:
			sys.stderr.write("lamplighter_health: unknown argument %s\n" % a)
			return 2
		i += 1
	signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
	me = reporter()
	while True:
		write(out, report(every, on_watch, me=me, pin_status=pin_status))
		if once:
			return 0
		time.sleep(every)


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
