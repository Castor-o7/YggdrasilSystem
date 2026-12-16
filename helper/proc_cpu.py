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
# A session is absent from the result on its first sample (no baseline yet),
# when its root changed (another pid, a reused pid's new starttime, or the
# other read), or when a read failed. Never 0 for "unknown".

import os
import time

ROOT_NAMES = ("claude", "codex", "node")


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

	# Every process: pid -> (ppid, CPU ticks including reaped children's).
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
					procs[int(d)] = (st[1], st[11] + st[12] + st[13] + st[14])
		return procs

	# CPU seconds of root and everything under it, or None when root is gone.
	def _tree(self, procs, root):
		if root not in procs:
			return None
		kids = {}
		for p, (pp, _) in procs.items():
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
