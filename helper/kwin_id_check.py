#!/usr/bin/env python3
# KWin's script-ID collision (YGG-41), reproduced and its fix checked with
# throwaway scripts. KWin 6.8 numbers a loaded script by its place in the
# count, so after an unload out of order the next loadScript can return
# the id of a script still loaded: /Scripting/Script<id> is then that
# other script's, run() on it starts the wrong one, and the new script
# never starts.
#
# Each probe script unloads itself when it runs, so "still loaded" means
# "never ran". The check:
#   1. loads probes a and b, unloads a (out of order), loads c: c's id is
#      already a path (the collision);
#   2. the old way, run() on c's id: only when that path is b's, a probe
#      of ours. b runs (unloads itself) and c never does;
#   3. the fix, yggapps.run_ours, on a probe d set up the same way: d runs,
#      and the probe whose path d's first id pointed at does not.
#
# Safe on a live desk: it loads only scripts named ygg_idcheck_*, calls
# run() only on a path that is one of its own probes', and never calls
# Scripting.start() (which would start every stuck script on the desk).
# Exit 0 when the fix ran only ours; 1 otherwise.
#
#   python3 helper/kwin_id_check.py

import importlib.util
import os
import sys
import tempfile
import time

import dbus

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("yggapps", os.path.join(HERE, "yggapps.py"))
yggapps = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(yggapps)  # defines only; main() never runs

PREFIX = "ygg_idcheck_%d_" % os.getpid()
SELF_UNLOAD = 'callDBus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "%s");\n'


def main() -> int:
	bus = dbus.SessionBus()
	k = bus.get_object("org.kde.KWin", "/Scripting")
	load = k.get_dbus_method("loadScript", "org.kde.kwin.Scripting")
	unload = k.get_dbus_method("unloadScript", "org.kde.kwin.Scripting")
	is_loaded = k.get_dbus_method("isScriptLoaded", "org.kde.kwin.Scripting")
	tmp = tempfile.mkdtemp(prefix="ygg_idcheck_")
	names = []

	def probe(tag: str) -> tuple:
		name = PREFIX + tag
		path = os.path.join(tmp, tag + ".js")
		with open(path, "w") as f:
			f.write(SELF_UNLOAD % name)
		names.append(name)
		return name, path

	def ran(name: str) -> bool:
		for _ in range(20):
			if not bool(is_loaded(name)):
				return True
			time.sleep(0.05)
		return False

	ok = True
	try:
		# 1. The collision.
		a, a_js = probe("a")
		b, b_js = probe("b")
		c, c_js = probe("c")
		ida = int(load(a_js, a, signature="ss"))
		idb = int(load(b_js, b, signature="ss"))
		unload(a)
		taken = yggapps.kwin_paths(bus)
		idc = int(load(c_js, c, signature="ss"))
		print("a=%d b=%d, a unloaded; c=%d, paths before c: %s" % (ida, idb, idc, sorted(taken)))
		if idc not in taken:
			print("no collision this time: KWin gave c a fresh id")
		else:
			print("collision: c's id %d was already a path" % idc)
			# 2. The old way, only on a path that is b's.
			if idc == idb:
				bus.get_object("org.kde.KWin", "/Scripting/Script%d" % idc).get_dbus_method("run", "org.kde.kwin.Script")()
				print("old run() on Script%d: b ran %s, c ran %s" % (idc, ran(b), ran(c)))
			else:
				print("old run() skipped: Script%d is not a probe of ours" % idc)
		unload(c)
		unload(b)

		# 3. The fix, set up the same way.
		e, e_js = probe("e")
		f, f_js = probe("f")
		d, d_js = probe("d")
		load(e_js, e, signature="ss")
		idf = int(load(f_js, f, signature="ss"))
		unload(e)
		filler = os.path.join(tmp, "filler.js")
		with open(filler, "w") as fh:
			fh.write("// never run\n")
		idd = yggapps.run_ours(bus, d_js, d, filler, lambda m: print("  run_ours: " + m))
		d_ran, f_ran = ran(d), ran(f)
		print("fix: d is Script%d; d ran %s, f (Script%d) ran %s" % (idd, d_ran, idf, f_ran))
		ok = d_ran and not f_ran
	finally:
		for name in names:
			unload(name)
			for n in range(yggapps.KWIN_TRIES):
				unload(yggapps.filler_name(name, n))
		for fn in os.listdir(tmp):
			os.unlink(os.path.join(tmp, fn))
		os.rmdir(tmp)
	print("PASS: the fix ran only ours" if ok else "FAIL")
	return 0 if ok else 1


if __name__ == "__main__":
	sys.exit(main())
