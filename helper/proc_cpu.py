# proc_cpu: how hard each Marshal session on this machine is working, as the
# CPU of its process tree, in cores (1.0 = one core busy). The lamplighter's
# read for the sap (rally 0xE, Leg 1, docs/rally-bridge/06-why-and-how-hard.md).
#
#   cpu = Sampler()                    # held for the helper's life: the baselines
#   got = cpu.sample({session_id: pid, ...})
#   -> {session_id: {"cores": float, "read_ms": int}}
#
# The pid is the roster's declared.pid: the session's marshal-shim, a leaf. The
# work (bash, cargo, godot) hangs under the shim's parent, the claude (or codex,
# node) process, so that parent is the root when its name says so.
#
# Two reads, both read-only, stdlib, no subprocess, nothing printed:
# - The root's cgroup, when it is a scope of its own (a Konsole tab is one):
#   cpu.stat usage_usec, exact, and it keeps children that daemonize or
#   reparent as long as they stay in the cgroup. One small file per session.
# - Otherwise one /proc scan per sample, shared by every such session: the
#   subtree under the root, utime+stime+cutime+cstime, so short-lived children
#   reaped inside the tree still count.
# jobs (YGG-82), for the quiet-job and waiting-on-CI states the cockpit doesn't
# draw yet: per session, when the newest and the oldest process under its
# agent started, leaving out its marshal-shim and what runs under that, and
# whether a `timeout N ...` among them is still inside its limit, with what it
# bounds when that's `rally wait-green` or `gh pr checks`:
#
#   jobs = cpu.jobs({session_id: pid, ...})
#   -> {session_id: {"children": n, "newest_child_ms"?, "oldest_child_ms"?,
#                    "bounded"?: {"limit_s", "ends_ms", "inside", "what"?}}}
#
# Start times are epoch ms, from starttime (ticks since boot) and btime in
# /proc/stat. One more /proc scan, read-only, with each `timeout`'s cmdline.
# A session is absent from the result on its first sample (no baseline yet),
# when its root changed (another pid, a reused pid's new starttime, or the
# other read), or when a read failed. Never 0 for "unknown".

import os
import time

ROOT_NAMES = ("claude", "codex", "node")
SHIM = "marshal-shim"
# What a `timeout` bounds that the cockpit names (YGG-82): argv prefixes.
WAITS = ((("rally", "wait-green"), "rally wait-green"), (("gh", "pr", "checks"), "gh pr checks"))
_UNITS = {"": 1, "s": 1, "m": 60, "h": 3600, "d": 86400}


def bounded(argv, started_ms, now_ms):
	"""A `timeout [opts] DURATION CMD...` started at started_ms: its limit,
	when it ends, whether now is inside it, and what it bounds when that's a
	wait the cockpit names. None when argv isn't one."""
	if not argv or os.path.basename(argv[0]) != "timeout":
		return None
	i = 1
	while i < len(argv) and argv[i].startswith("-") and argv[i] != "--":
		if argv[i] in ("-k", "-s", "--kill-after", "--signal"):
			i += 1   # takes a value
		i += 1
	if i < len(argv) and argv[i] == "--":
		i += 1
	if i >= len(argv):
		return None
	dur = argv[i]
	unit = dur[-1] if dur and dur[-1] in "smhd" else ""
	try:
		limit = float(dur[:-1] if unit else dur) * _UNITS[unit]
	except ValueError:
		return None
	if limit <= 0:
		return None   # timeout 0: no limit
	ends = started_ms + int(limit * 1000)
	out = {"limit_s": round(limit, 3), "ends_ms": ends, "inside": now_ms < ends}
	cmd = [os.path.basename(argv[i + 1])] + argv[i + 2:] if i + 1 < len(argv) else []
	for prefix, name in WAITS:
		if tuple(cmd[:len(prefix)]) == prefix:
			out["what"] = name
	return out


class Sampler:
	def __init__(self, proc="/proc", cgroup="/sys/fs/cgroup", clock=time.monotonic, hz=None):
		self.proc = proc
		self.cgroup = cgroup
		self.clock = clock
		self.hz = hz or os.sysconf("SC_CLK_TCK")
		self._base = {}  # session_id -> (key, seconds of CPU, at)

	def sample(self, roots):
		now = self.clock()
		found = {}  # session_id -> (root, starttime)
		for sid, pid in roots.items():
			got = self._root(pid)
			if got:
				found[sid] = got
		# A cgroup is the session's own only when no other session's root is in it.
		paths = {sid: self._cgroup_of(root) for sid, (root, _) in found.items()}
		count = {}
		for p in paths.values():
			if p:
				count[p] = count.get(p, 0) + 1
		scan = None
		out = {}
		for sid, (root, start) in found.items():
			path = paths[sid]
			t0 = time.perf_counter()
			used = None
			if path and path.endswith(".scope") and count[path] == 1:
				key = (root, start, "cgroup", path)
				used = self._usage_usec(path)
			if used is None:
				key = (root, start, "proc", None)
				if scan is None:
					s0 = time.perf_counter()
					scan = self._scan()
					scan_ms = (time.perf_counter() - s0) * 1000
				used = self._tree(scan, root)
				read_ms = scan_ms
			else:
				read_ms = (time.perf_counter() - t0) * 1000
			if used is None:
				self._base.pop(sid, None)
				continue
			base = self._base.get(sid)
			self._base[sid] = (key, used, now)
			if base and base[0] == key and now > base[2]:
				out[sid] = {"cores": round(max(0.0, used - base[1]) / (now - base[2]), 3), "read_ms": max(1, round(read_ms))}
		for sid in list(self._base):
			if sid not in roots:
				del self._base[sid]
		return out

	def jobs(self, roots, now_ms=None):
		now_ms = int(time.time() * 1000) if now_ms is None else now_ms
		btime = self._btime()
		if btime is None:
			return {}
		procs = self._scan()
		kids = {}
		for p, row in procs.items():
			kids.setdefault(row[0], []).append(p)
		out = {}
		for sid, pid in roots.items():
			got = self._root(pid)
			if not got or got[0] not in procs:
				continue
			root = got[0]
			under, stack = [], list(kids.get(root, ()))
			seen = set()
			while stack:
				p = stack.pop()
				if p in seen or p == pid or self._comm(p) == SHIM:
					continue   # the session's own shim, and anything under it
				seen.add(p)
				under.append(p)
				stack.extend(kids.get(p, ()))
			row = {"children": len(under)}
			if under:
				starts = [btime * 1000 + procs[p][2] * 1000 // self.hz for p in under]
				row["newest_child_ms"] = max(starts)
				row["oldest_child_ms"] = min(starts)
				best = None
				for p, at in zip(under, starts):
					if self._comm(p) != "timeout":
						continue
					b = bounded(self._cmdline(p), at, now_ms)
					if b and (best is None or (b["inside"], -b["ends_ms"]) > (best["inside"], -best["ends_ms"])):
						best = b
				if best:
					row["bounded"] = best
			out[sid] = row
		return out

	def _btime(self):
		try:
			with open(os.path.join(self.proc, "stat")) as f:
				for line in f:
					if line.startswith("btime "):
						return int(line.split()[1])
		except (OSError, ValueError, IndexError):
			pass
		return None

	def _cmdline(self, pid):
		try:
			with open(os.path.join(self.proc, str(pid), "cmdline"), "rb") as f:
				return [a.decode("utf-8", "replace") for a in f.read().split(b"\0") if a]
		except OSError:
			return []

	# (pid, starttime) of the session's root: the shim's parent when that is the
	# agent itself, else the pid as given. None when either can't be read.
	def _root(self, pid):
		st = self._stat(pid)
		if not st:
			return None
		parent = st[1]
		if self._comm(parent) in ROOT_NAMES:
			pst = self._stat(parent)
			if pst:
				return (parent, pst[19])
		return (pid, st[19])

	# The fields after "(comm) ", as ints where they are numbers: [0] state,
	# [1] ppid, [11..14] utime stime cutime cstime, [19] starttime.
	def _stat(self, pid):
		try:
			with open(os.path.join(self.proc, str(pid), "stat")) as f:
				s = f.read()
			rest = s[s.rindex(")") + 2:].split()
			return [rest[0]] + [int(x) for x in rest[1:20]]
		except (OSError, ValueError, IndexError):
			return None

	def _comm(self, pid):
		try:
			with open(os.path.join(self.proc, str(pid), "comm")) as f:
				return f.read().strip()
		except OSError:
			return None

	def _cgroup_of(self, pid):
		try:
			with open(os.path.join(self.proc, str(pid), "cgroup")) as f:
				for line in f:
					if line.startswith("0::"):
						return line[3:].strip()
		except OSError:
			pass
		return None

	# CPU seconds the cgroup has used, from cpu.stat usage_usec.
	def _usage_usec(self, path):
		try:
			with open(os.path.join(self.cgroup, path.lstrip("/"), "cpu.stat")) as f:
				for line in f:
					k, _, v = line.partition(" ")
					if k == "usage_usec":
						return int(v) / 1e6
		except (OSError, ValueError):
			pass
		return None

	# Every process: pid -> (ppid, CPU ticks including reaped children's, starttime).
	def _scan(self):
		procs = {}
		try:
			names = os.listdir(self.proc)
		except OSError:
			return procs
		for d in names:
			if d.isdigit():
				st = self._stat(d)
				if st:
					procs[int(d)] = (st[1], st[11] + st[12] + st[13] + st[14], st[19])
		return procs

	# CPU seconds of root and everything under it, or None when root is gone.
	def _tree(self, procs, root):
		if root not in procs:
			return None
		kids = {}
		for p, (pp, *_) in procs.items():
			kids.setdefault(pp, []).append(p)
		total, stack, seen = 0, [root], set()
		while stack:
			p = stack.pop()
			if p in seen:
				continue
			seen.add(p)
			total += procs[p][1]
			stack.extend(kids.get(p, ()))
		return total / self.hz
