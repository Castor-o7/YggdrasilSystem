#!/bin/sh
# Build yggapps into game/bin and smoke-test it with a single sample.
# macOS compiles the Swift helper; Linux installs the Python one (it talks
# to KWin, so the smoke test runs only where a KDE Plasma session answers;
# over SSH or in CI the helper is installed untested and the build goes on).
set -e
cd "$(dirname "$0")"
mkdir -p ../game/bin
if [ "$(uname)" = "Darwin" ]; then
	swiftc -O -o ../game/bin/yggapps main.swift
else
	cp yggapps.py ../game/bin/yggapps
	chmod +x ../game/bin/yggapps
fi
# The rally feed (YGG-6) is one Python script on both OSes. Its smoke test
# needs no service: without a pairing or a reachable service it still prints
# one state line, saying so.
cp yggrally.py ../game/bin/yggrally
cp proc_cpu.py ../game/bin/proc_cpu.py   # the sessions' CPU (YGG-70), imported from beside yggrally
chmod +x ../game/bin/yggrally
../game/bin/yggrally --once | python3 -c 'import json,sys; d=json.loads(sys.stdin.readline()); s=d["service"]; print("yggrally ok: service", "up" if s["up"] else "down (%s)" % s["reason"])'
if [ "$(uname)" != "Darwin" ] && { [ -z "$WAYLAND_DISPLAY$DISPLAY" ] || ! line=$(../game/bin/yggapps --once 2>/dev/null); }; then
	echo "yggapps: installed (no KWin here; smoke test skipped)"
	exit 0
fi
[ -n "$line" ] || line=$(../game/bin/yggapps --once)
echo "$line" | python3 -c 'import json,sys; d=json.load(sys.stdin); a=d["apps"]; assert a; print("yggapps ok:", len(a), "apps;", ", ".join("%s(%d w, %.2f cpu%s)" % (x["name"], x["windows"], x["cpu"], ", front" if x["active"] else "") for x in a))'
