#!/usr/bin/env python3
# proc_cpu's reads on a fake /proc and /sys/fs/cgroup: the root found from the
# shim, the cgroup read and the /proc fallback, and every case that must leave
# a session out rather than report 0.
#
#   python3 helper/test_proc_cpu.py -v

import contextlib
import importlib.util
import io
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("proc_cpu", os.path.join(HERE, "proc_cpu.py"))
proc_cpu = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(proc_cpu)

TAB = "/user.slice/user-1000.slice/user@1000.service/app.slice/app-org.kde.konsole-1.scope/tab(10).scope"
TMUX = "/user.slice/user-1000.slice/user@1000.service/app.slice/tmux-spawn-1.scope"


class Clock:
	def __init__(self):
		self.t = 1000.0

	def __call__(self):
		return self.t


class Fake:
	"""A /proc and /sys/fs/cgroup under a temp dir."""

	def __init__(self):
		self.dir = tempfile.TemporaryDirectory()
		self.proc = os.path.join(self.dir.name, "proc")
		self.cg = os.path.join(self.dir.name, "cgroup")
		os.makedirs(self.proc)
		os.makedirs(self.cg)

	def process(self, pid, ppid, comm, ticks=0, child_ticks=0, start=500, cgroup=TAB):
		d = os.path.join(self.proc, str(pid))
		os.makedirs(d, exist_ok=True)
		# pid (comm) state ppid pgrp session tty tpgid flags minflt cminflt majflt cmajflt
		# utime stime cutime cstime priority nice threads itrealvalue starttime ...
		fields = ["S", ppid, 1, 1, 0, -1, 0, 0, 0, 0, 0, ticks, 0, child_ticks, 0, 20, 0, 1, 0, start, 0, 0]
		with open(os.path.join(d, "stat"), "w") as f:
			# A comm with spaces and parentheses, as real ones can have.
			f.write("%d (%s) %s\n" % (pid, comm, " ".join(str(x) for x in fields)))
		with open(os.path.join(d, "comm"), "w") as f:
			f.write(comm.split(" ")[0] + "\n")
		with open(os.path.join(d, "cgroup"), "w") as f:
			f.write("0::%s\n" % cgroup)

	def cmdline(self, pid, *argv):
		with open(os.path.join(self.proc, str(pid), "cmdline"), "wb") as f:
			f.write(b"".join(a.encode() + b"\0" for a in argv))

	def boot(self, btime):
		with open(os.path.join(self.proc, "stat"), "w") as f:
			f.write("cpu  1 2 3 4\nbtime %d\nprocesses 9\n" % btime)

	def gone(self, pid):
		d = os.path.join(self.proc, str(pid))
		for n in os.listdir(d):
			os.remove(os.path.join(d, n))
		os.rmdir(d)

	def usage(self, path, usec):
		d = os.path.join(self.cg, path.lstrip("/"))
		os.makedirs(d, exist_ok=True)
		with open(os.path.join(d, "cpu.stat"), "w") as f:
			f.write("usage_usec %d\nuser_usec 0\nsystem_usec 0\n" % usec)


class SamplerTest(unittest.TestCase):
	def setUp(self):
		self.fake = Fake()
		self.addCleanup(self.fake.dir.cleanup)
		self.clock = Clock()
		self.s = proc_cpu.Sampler(proc=self.fake.proc, cgroup=self.fake.cg, clock=self.clock, hz=100)

	def session(self, claude, shim, cgroup=TAB, start=500):
		self.fake.process(claude, 1, "claude", start=start, cgroup=cgroup)
		self.fake.process(shim, claude, "marshal-shim", cgroup=cgroup)

	def test_first_sample_has_no_baseline(self):
		self.session(100, 101)
		self.fake.usage(TAB, 5_000_000)
		self.assertEqual(self.s.sample({"a": 101}), {})

	def test_cgroup_usage_in_cores(self):
		self.session(100, 101)
		self.fake.usage(TAB, 5_000_000)
		self.s.sample({"a": 101})
		self.clock.t += 30
		self.fake.usage(TAB, 5_000_000 + 15_000_000)  # 15 s of CPU in 30 s
		got = self.s.sample({"a": 101})
		self.assertEqual(got["a"]["cores"], 0.5)
		self.assertGreaterEqual(got["a"]["read_ms"], 1)

	def test_shared_cgroup_falls_back_to_the_process_tree(self):
		# Two sessions in one tmux scope: the cgroup can't tell them apart.
		self.session(100, 101, cgroup=TMUX)
		self.session(200, 201, cgroup=TMUX)
		self.fake.usage(TMUX, 0)
		self.fake.process(110, 100, "cargo", ticks=100, cgroup=TMUX)
		self.s.sample({"a": 101, "b": 201})
		self.clock.t += 10
		self.fake.usage(TMUX, 999_000_000)  # would be wildly wrong if used
		self.fake.process(110, 100, "cargo", ticks=100 + 1000, cgroup=TMUX)  # 10 s of CPU
		got = self.s.sample({"a": 101, "b": 201})
		self.assertEqual(got["a"]["cores"], 1.0)
		self.assertEqual(got["b"]["cores"], 0.0)

	def test_tree_counts_grandchildren_and_reaped_children(self):
		self.session(100, 101, cgroup=TMUX)
		self.fake.process(110, 100, "bash", ticks=0, cgroup=TMUX)
		self.fake.process(120, 110, "cargo", ticks=0, cgroup=TMUX)
		self.s.sample({"a": 101})
		self.clock.t += 10
		# rustc ran under cargo and was reaped: its ticks moved to cargo's cutime.
		self.fake.process(120, 110, "cargo", ticks=200, child_ticks=300, cgroup=TMUX)
		got = self.s.sample({"a": 101})
		self.assertEqual(got["a"]["cores"], 0.5)

	def test_root_is_the_shims_agent_parent(self):
		self.session(100, 101, cgroup=TMUX)
		self.s.sample({"a": 101})
		self.clock.t += 10
		# Work under claude, beside the shim, not under the shim.
		self.fake.process(130, 100, "godot", ticks=500, cgroup=TMUX)
		self.assertEqual(self.s.sample({"a": 101})["a"]["cores"], 0.5)

	def test_unknown_parent_keeps_the_pid_given(self):
		self.fake.process(300, 1, "zsh", cgroup=TMUX)
		self.fake.process(301, 300, "some-agent", ticks=0, cgroup=TMUX)
		self.s.sample({"a": 301})
		self.clock.t += 10
		self.fake.process(301, 300, "some-agent", ticks=100, cgroup=TMUX)
		self.fake.process(300, 1, "zsh", ticks=900, cgroup=TMUX)  # the shell isn't the session's
		self.assertEqual(self.s.sample({"a": 301})["a"]["cores"], 0.1)

	def test_reused_pid_is_left_out_and_rebased(self):
		self.session(100, 101, start=500)
		self.fake.usage(TAB, 0)
		self.s.sample({"a": 101})
		self.clock.t += 10
		self.session(100, 101, start=777)  # a new claude got the old pid
		self.fake.usage(TAB, 1_000_000)
		self.assertEqual(self.s.sample({"a": 101}), {})
		self.clock.t += 10
		self.fake.usage(TAB, 3_000_000)
		self.assertEqual(self.s.sample({"a": 101})["a"]["cores"], 0.2)

	def test_gone_session_is_left_out_without_error(self):
		self.session(100, 101)
		self.fake.usage(TAB, 0)
		self.s.sample({"a": 101})
		self.clock.t += 10
		self.fake.gone(101)
		self.fake.gone(100)
		self.assertEqual(self.s.sample({"a": 101}), {})

	def test_a_shrinking_total_is_clamped_to_zero(self):
		self.session(100, 101, cgroup=TMUX)
		self.fake.process(110, 100, "cargo", ticks=900, cgroup=TMUX)
		self.s.sample({"a": 101})
		self.clock.t += 10
		self.fake.gone(110)  # orphaned and reaped elsewhere: its ticks leave the tree
		self.assertEqual(self.s.sample({"a": 101})["a"]["cores"], 0.0)

	def test_switching_reads_starts_a_new_baseline(self):
		# Alone in its tab (cgroup), then a second session joins the same scope
		# (process tree): seconds from two reads must never be subtracted.
		self.session(100, 101, cgroup=TMUX)
		self.fake.usage(TMUX, 50_000_000)
		self.s.sample({"a": 101})
		self.clock.t += 10
		self.session(200, 201, cgroup=TMUX)
		self.assertNotIn("a", self.s.sample({"a": 101, "b": 201}))

	def test_dropped_sessions_lose_their_baseline(self):
		self.session(100, 101)
		self.fake.usage(TAB, 0)
		self.s.sample({"a": 101})
		self.s.sample({})
		self.clock.t += 10
		self.fake.usage(TAB, 1_000_000)
		self.assertEqual(self.s.sample({"a": 101}), {})

	def test_prints_nothing(self):
		self.session(100, 101)
		self.fake.usage(TAB, 0)
		out = io.StringIO()
		with contextlib.redirect_stdout(out):
			self.s.sample({"a": 101, "missing": 999})
			self.clock.t += 10
			self.s.sample({"a": 101, "missing": 999})
		self.assertEqual(out.getvalue(), "")

	def test_comm_with_spaces_and_parens(self):
		self.fake.process(100, 1, "claude", cgroup=TMUX)
		self.fake.process(101, 100, "marshal-shim", cgroup=TMUX)
		self.fake.process(110, 100, "Web Content (x)", ticks=0, cgroup=TMUX)
		self.s.sample({"a": 101})
		self.clock.t += 10
		self.fake.process(110, 100, "Web Content (x)", ticks=250, cgroup=TMUX)
		self.assertEqual(self.s.sample({"a": 101})["a"]["cores"], 0.25)


class JobsTest(unittest.TestCase):
	"""YGG-82: when the newest and oldest process under a session's agent
	started, and whether a `timeout` among them is inside its limit."""

	BOOT = 1_797_000_000   # btime, epoch seconds

	def setUp(self):
		self.fake = Fake()
		self.addCleanup(self.fake.dir.cleanup)
		self.fake.boot(self.BOOT)
		self.s = proc_cpu.Sampler(proc=self.fake.proc, cgroup=self.fake.cg, clock=Clock(), hz=100)
		# claude 100 started 50 s after boot; its shim 101, with a waiter under it.
		self.fake.process(100, 1, "claude", start=5_000)
		self.fake.process(101, 100, "marshal-shim", start=5_100)
		self.fake.process(102, 101, "marshal-shim", start=90_000)

	def ms(self, ticks):
		return self.BOOT * 1000 + ticks * 10

	def test_newest_and_oldest_leave_out_the_shim(self):
		self.fake.process(110, 100, "bash", start=20_000)
		self.fake.process(111, 110, "cargo", start=20_050)
		self.fake.process(112, 111, "test-bin", start=60_000)
		got = self.s.jobs({"a": 101}, now_ms=self.ms(70_000))["a"]
		self.assertEqual(got, {"children": 3, "newest_child_ms": self.ms(60_000), "oldest_child_ms": self.ms(20_000)})

	def test_nothing_running(self):
		self.assertEqual(self.s.jobs({"a": 101}), {"a": {"children": 0}})

	def test_a_timeout_bounding_wait_green(self):
		self.fake.process(110, 100, "bash", start=20_000)
		self.fake.process(111, 110, "timeout", start=20_010)
		self.fake.cmdline(111, "timeout", "560", "rally", "wait-green", "156")
		self.fake.process(112, 111, "rally", start=20_011)
		inside = self.s.jobs({"a": 101}, now_ms=self.ms(20_010) + 300_000)["a"]["bounded"]
		self.assertEqual(inside, {"limit_s": 560.0, "ends_ms": self.ms(20_010) + 560_000, "inside": True,
			"what": "rally wait-green"})
		past = self.s.jobs({"a": 101}, now_ms=self.ms(20_010) + 600_000)["a"]["bounded"]
		self.assertFalse(past["inside"], "a timeout that itself hangs past its limit is outside it")

	def test_no_btime_reads_nothing(self):
		os.remove(os.path.join(self.fake.proc, "stat"))
		self.assertEqual(self.s.jobs({"a": 101}), {})

	def test_bounded_parses_timeouts(self):
		b = proc_cpu.bounded
		self.assertEqual(b(["/usr/bin/timeout", "-k", "5", "--foreground", "2m", "gh", "pr", "checks", "9", "--watch"], 0, 1000),
			{"limit_s": 120.0, "ends_ms": 120_000, "inside": True, "what": "gh pr checks"})
		self.assertEqual(b(["timeout", "--signal=KILL", "1.5h", "cargo", "test"], 0, 0),
			{"limit_s": 5400.0, "ends_ms": 5_400_000, "inside": True})
		self.assertEqual(b(["timeout", "60", "/home/x/.local/bin/rally", "wait-green", "1"], 0, 0)["what"], "rally wait-green")
		self.assertIsNone(b(["timeout", "0", "sleep", "9"], 0, 0), "timeout 0 bounds nothing")
		self.assertIsNone(b(["timeout", "soon", "sleep"], 0, 0))
		self.assertIsNone(b(["sleep", "60"], 0, 0))
		self.assertIsNone(b([], 0, 0))


if __name__ == "__main__":
	unittest.main()
