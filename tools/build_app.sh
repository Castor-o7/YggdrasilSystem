#!/bin/sh
# Build the Yggdrasil System for this machine, helper included.
#
# macOS: dist/YggdrasilSystem.app, a self-contained app with the yggapps
# helper inside it. Needs Godot 4.7.2 export templates (Editor > Manage
# Export Templates) and the command line tools for swiftc and codesign.
# Zen drives System Events and Terminal through osascript, so the bundle
# carries an Apple Events usage description (export preset) and the
# automation entitlement (tools/entitlements.plist); macOS asks once.
#
# Linux: dist/linux/YggdrasilSystem.x86_64 (the pck embedded, one file)
# with the yggapps helper (a python3 script, which writes its own KWin
# script at run time) beside it, where Workspace.helper_path() looks
# first. Needs the 4.7.2 Linux export templates in
# ~/.local/share/godot/export_templates, and our patched release template:
# stock 4.7.2 crashes after 2^31 RIDs (godotengine/godot#124509), which
# NERViewer reached every ~21 h. tools/godot-template/build.sh builds it
# (the same kit as NERViewer's); the build stops if it's missing or isn't
# the pinned sha256, rather than export with the stock one.
set -e
cd "$(dirname "$0")/.."

if [ "$(uname)" = "Linux" ]; then
  GODOT=${GODOT:-godot}
  OUT=dist/linux
  BIN=$OUT/YggdrasilSystem.x86_64
  # The editor finds its templates here; say so plainly rather than let
  # the export die with a terse "template not found".
  TPL="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates"
  VER=$("$GODOT" --version | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?)\.([a-z0-9]+)\..*/\1.\3/')
  if [ ! -f "$TPL/$VER/linux_release.x86_64" ]; then
    echo "no Linux export template at $TPL/$VER/linux_release.x86_64"
    echo "install the $VER templates (Godot: Editor > Manage Export Templates)"
    exit 1
  fi

  # The Linux preset reads the release template from res://.template.
  tools/godot-template/link.sh game

  echo "-- helper"
  helper/build.sh

  # Built beside $OUT and swapped in by rename, never deleted under a
  # running copy: Godot chdirs into its executable's folder, and once a
  # flying cockpit's dist/linux was gone every DirAccess call it made
  # logged a getcwd error (2026-09-30). A rename keeps its cwd and exe
  # valid; the old copy waits in $OUT.prev.<pid> and is removed by a
  # later build once nothing runs from it.
  NEW=$OUT.new
  ROOT=$(pwd -P)   # /proc's links are physical; $PWD may hold a symlink
  reap() {
    for d in "$OUT".prev.*; do
      [ -d "$d" ] || continue
      if for p in /proc/[0-9]*; do readlink "$p/cwd" "$p/exe" 2>/dev/null; done \
          | sed 's|$|/|' | grep -qF "$ROOT/$d/"; then
        echo "-- kept $d: a copy still runs from it (quit it; the next build clears it)"
      else
        rm -rf "$d"
      fi
    done
  }
  reap

  echo "-- export"
  rm -rf "$NEW"
  mkdir -p "$NEW"
  # A failed export can still leave the bare template behind; the swap
  # never happens then, so launch_agent.sh never installs a binary with
  # no game in it and the last good build stays in place.
  if ! "$GODOT" --path game --headless --export-release "Linux" "../$NEW/${BIN##*/}" || [ ! -x "$NEW/${BIN##*/}" ]; then
    rm -rf "$NEW"
    echo "export failed: $BIN left as it was"
    exit 1
  fi

  echo "-- helpers beside the binary"
  cp game/bin/yggapps "$NEW/yggapps"
  # The rally feed (YGG-6): RallyHelper.helper_path() looks beside the
  # executable first; an export has no res://bin to fall back on (YGG-36).
  cp game/bin/yggrally "$NEW/yggrally"
  cp game/bin/proc_cpu.py "$NEW/proc_cpu.py"   # yggrally imports it from beside itself (YGG-70)
  chmod +x "$NEW/yggapps" "$NEW/yggrally"

  if [ -d "$OUT" ]; then
    mv "$OUT" "$OUT.prev.$$"
  else
    rm -f "$OUT"   # a stray file or dead link: nothing can be running from it
  fi
  mv "$NEW" "$OUT"
  reap

  echo "-- done: $BIN"
  exit 0
fi

# An explicit GODOT=... wins; else godot on PATH, else the app.
[ -n "$GODOT" ] || { command -v godot >/dev/null 2>&1 && GODOT=godot || GODOT=/Applications/Godot.app/Contents/MacOS/Godot; }
APP=dist/YggdrasilSystem.app
TPL="$HOME/Library/Application Support/Godot/export_templates"
VER=$("$GODOT" --version | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?)\.([a-z0-9]+)\..*/\1.\3/')
if [ ! -f "$TPL/$VER/macos.zip" ]; then
  echo "no macOS export template at $TPL/$VER/macos.zip"
  echo "install the $VER templates (Godot: Editor > Manage Export Templates)"
  exit 1
fi

echo "-- helper"
helper/build.sh

echo "-- export"
rm -rf "$APP"
mkdir -p dist
"$GODOT" --path game --headless --export-release "macOS" "../$APP"

echo "-- bundle helper"
cp game/bin/yggapps "$APP/Contents/MacOS/yggapps"
cp game/bin/yggrally "$APP/Contents/MacOS/yggrally"
cp game/bin/proc_cpu.py "$APP/Contents/MacOS/proc_cpu.py"
# Adding a binary invalidates the ad-hoc signature; sign again, keeping
# the automation entitlement.
codesign --force --deep --sign - --entitlements tools/entitlements.plist "$APP"

echo "-- done: $APP"
