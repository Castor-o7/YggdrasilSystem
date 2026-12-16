# yggapps' files in the runtime dir (YGG-57): the KWin filler lives only as
# long as run_ours, and files of dead pids are swept at start.
#   python3 -m unittest test_yggapps_files
import importlib.util
import os
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("yggapps", os.path.join(HERE, "yggapps.py"))
yggapps = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(yggapps)  # defines only; main() never runs


def dead_pid() -> int:
	"""A pid that was a process and no longer is."""
	p = subprocess.Popen(["true"])
	p.wait()
	return p.pid


class FilesTests(unittest.TestCase):
	def setUp(self):
		self.dir = tempfile.mkdtemp()

	def touch(self, name):
		open(os.path.join(self.dir, name), "w").close()

	def test_sweep_removes_only_dead_pids_files(self):
		dead = dead_pid()
		me = os.getpid()
		alive = os.getppid()
		for n in ["yggapps_%d_filler_ab12.js" % dead, "yggapps_%d_x9.js" % dead,
				"yggapps_%d_filler_cd34.js" % me, "yggapps_%d_y7.js" % alive,
				"yggapps_notapid.js", "other_%d_filler.js" % dead, "yggapps_%d_keep.txt" % dead]:
			self.touch(n)
		gone = yggapps.sweep_stale(self.dir, me)
		self.assertEqual(sorted(gone), sorted(["yggapps_%d_filler_ab12.js" % dead, "yggapps_%d_x9.js" % dead]))
		left = sorted(os.listdir(self.dir))
		self.assertIn("yggapps_%d_filler_cd34.js" % me, left, "our own files stay")
		self.assertIn("yggapps_%d_y7.js" % alive, left, "a live pid's files stay")
		self.assertIn("yggapps_notapid.js", left)
		self.assertIn("other_%d_filler.js" % dead, left, "not ours")
		self.assertIn("yggapps_%d_keep.txt" % dead, left, "only .js")

	def test_sweep_of_a_missing_dir_is_quiet(self):
		self.assertEqual(yggapps.sweep_stale(os.path.join(self.dir, "nope"), os.getpid()), [])

	def test_filler_written_and_removed(self):
		path = yggapps.write_filler(self.dir)
		self.assertTrue(os.path.basename(path).startswith(yggapps.PLUGIN + "_filler_"))
		self.assertIn("never run", open(path).read())
		yggapps.remove_files([path, "", os.path.join(self.dir, "gone.js")])
		self.assertEqual(os.listdir(self.dir), [], "removed; empty and missing paths are fine")

	def test_pid_alive(self):
		self.assertTrue(yggapps.pid_alive(os.getpid()))
		self.assertFalse(yggapps.pid_alive(dead_pid()))


if __name__ == "__main__":
	unittest.main()
