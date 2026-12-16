extends Node
## The band's detail card (YGG-45), against the synthetic rally: a click on
## the band opens the card on its item; the card shows the urgent item in
## full (ask, holds up, age, record), a team's claim and last record, or
## what and why; its action routes to `rally view --window --at`; Esc, any
## key or a click outside closes it; in desktop mode the band joins the
## click area only while it shows an item. Windowed, a shot goes to
## screenshots/band_card/. Exits 1 on any failure.
##   godot --headless --path game res://tools/band_card_probe.tscn

const CARD := preload("res://scenes/hull/detail_card.gd")

var _fails := 0
var _checks := 0


func _check(ok: bool, what: String) -> void:
	_checks += 1
	print("band_card_probe: %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _click(main: Node, p: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = p
	main._unhandled_input(ev)


func _key(main: Node, code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	main._unhandled_key_input(ev)


## A path in the system's temp dir: never user://, which is the live
## cockpit's own user data.
func _tmp(name: String) -> String:
	return OS.get_temp_dir().path_join("ygg-band-card-probe-%d-%s" % [OS.get_process_id(), name])


## A fake rally script in the temp dir, its body after the shebang.
func _fake(name: String, body: String) -> String:
	var path := _tmp("fake-rally-%s.sh" % name)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("#!/bin/sh\n" + body)
	f.close()
	OS.execute("chmod", ["+x", path])
	return path


## Until the card's launch has finished (or 10 s).
func _settled(card: Node2D) -> void:
	var t0 := Time.get_ticks_msec()
	while (card.launching() or card.outcome.begins_with("opening")) and Time.get_ticks_msec() - t0 < 10000:
		await _frames(1)


func _rows(d: Dictionary) -> Dictionary:
	var out := {}
	for r in d["rows"]:
		if not out.has(r[0]):
			out[r[0]] = str(r[1])
	return out


func _has_rect(poly: PackedVector2Array, r: Rect2, k: float) -> bool:
	return poly.has(r.position * k) and poly.has(r.end * k)


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await _frames(10)
	var headless := DisplayServer.get_name() == "headless"

	# The operator needed: voyage's need runs 30..40 s, with its item.
	Register.clear_all()
	var src := Rally.use_synthetic("voyage")
	src.seek(33.0)
	await _frames(6)
	var shown := Register.shown()
	_check(shown.get("key", "") == "rally:operator", "the need is on the band (%s)" % shown.get("key", ""))
	var d: Dictionary = CARD.detail("rally:operator", shown)
	var rows := _rows(d)
	_check(d["title"] == "OPERATOR NEEDED", "title: %s" % d["title"])
	_check(rows.get("ASK", "").begins_with("Approve the DSM-131"), "its full ask: %s" % rows.get("ASK", ""))
	_check(rows.get("NOTE", "").contains("drops a column"), "and its note")
	_check(rows.get("HOLDS UP", "") == "story DSM-131", "what it holds up: %s" % rows.get("HOLDS UP", ""))
	_check(rows.get("AGE", "").ends_with("S") or rows.get("AGE", "").ends_with("M"), "its age: %s" % rows.get("AGE", ""))
	_check(rows.get("RECORD", "") == "#4242 · raised by steely-ridge", "its record: %s" % rows.get("RECORD", ""))
	_check(d["route"] == "inbox/4242", "Open in Rally goes to inbox/4242 (%s)" % d["route"])
	_check(d["held"].contains("rally inbox done 4242") and d["held"].contains("only reads"), "it says where ticking it off is done")

	# A click on the band opens it; inside stays; outside closes.
	var card: Node2D = main._detail_card
	_check(main.band_clickable(), "the band takes clicks while it shows an item")
	_click(main, main.band_rect().get_center())
	await _frames(2)
	_check(card.shown and card.key == "rally:operator", "a click on the band opens the card on its item")
	if not headless:
		await RenderingServer.frame_post_draw
		var dir := ProjectSettings.globalize_path("res://../screenshots/band_card")
		DirAccess.make_dir_recursive_absolute(dir)
		get_viewport().get_texture().get_image().save_png(dir + "/operator.png")
	_click(main, card.rect().position + Vector2(card.rect().size.x - 30.0, 40.0))
	_check(card.shown, "a click inside it leaves it up")
	_click(main, card.rect().end + Vector2(40.0, 40.0))
	_check(not card.shown, "a click outside closes it")
	_click(main, main.band_rect().get_center())
	_key(main, KEY_ESCAPE)
	_check(not card.shown and not main._quitting, "Esc closes the card, not the cockpit")
	_click(main, main.band_rect().get_center())
	main._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not card.shown, "focus going elsewhere (a desktop click) closes it")

	# The action, always against fake rallies: the probe never opens a real
	# viewer window (on Josh's display, with RAL-208 installed).
	# systemd-run is faked too: it records its arguments and runs the command
	# after `--`, so nothing reaches the real user manager.
	var run_at := _tmp("fake-systemd-run.args")
	card.systemd_run_cmd = _fake("systemd-run", "echo \"$*\" > '%s'\nwhile [ \"$1\" != \"--\" ]; do shift; done\nshift\nexec \"$@\"\n" % run_at)
	# No --window: the card says so and launches nothing.
	card.rally_cmd = _fake("no-window", "case \"$*\" in *--help*) echo '  --browser'; exit 0;; esac\nexit 9\n")
	card._window = -1
	_click(main, main.band_rect().get_center())
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome.contains("not installed") and card.outcome.contains("inbox/4242"), "no --window: the card says so (%s)" % card.outcome)
	_key(main, KEY_ESCAPE)
	# --window there: it runs with --at inbox/4242 and reports it opened.
	var log_at := _tmp("fake-rally.args")
	card.rally_cmd = _fake("window", "case \"$*\" in *--help*) echo '  --window'; exit 0;; esac\necho \"$*\" > '%s'\necho '{\"window\": 1}'\n" % log_at)
	card._window = -1
	_click(main, main.band_rect().get_center())
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome == "opened in Rally: inbox/4242" and FileAccess.get_file_as_string(log_at).strip_edges() == "view --window --at inbox/4242",
		"--window: rally view --window --at inbox/4242 (%s)" % card.outcome)
	var run_args := FileAccess.get_file_as_string(run_at).strip_edges()
	_check(run_args.begins_with("--user --scope --collect --quiet --unit=rally-view-") and run_args.ends_with("-- %s view --window --at inbox/4242" % card.rally_cmd),
		"in a scope of its own, out of the cockpit's unit: systemd-run %s" % run_args)
	# Without systemd-run (the Mac): the plain launch.
	DirAccess.remove_absolute(run_at)
	DirAccess.remove_absolute(log_at)
	card.systemd_run_cmd = ""
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome == "opened in Rally: inbox/4242" and not FileAccess.file_exists(run_at) and FileAccess.file_exists(log_at),
		"no systemd-run: rally runs directly (%s)" % card.outcome)
	card.systemd_run_cmd = _fake("systemd-run", "echo \"$*\" > '%s'\nwhile [ \"$1\" != \"--\" ]; do shift; done\nshift\nexec \"$@\"\n" % run_at)
	# V (YGG-64): the viewer's home, no --at, in its own scope; the card stays down.
	_key(main, KEY_ESCAPE)
	DirAccess.remove_absolute(run_at)
	_key(main, KEY_V)
	await _settled(card)
	_check(not card.shown and card.outcome == "opened in Rally: the dashboard" and FileAccess.get_file_as_string(log_at).strip_edges() == "view --window",
		"V: rally view --window, no --at (%s)" % card.outcome)
	_check(FileAccess.get_file_as_string(run_at).contains("--scope") and FileAccess.get_file_as_string(run_at).contains("--unit=rally-view-"), "V: in a scope of its own")
	# V without --window: the key card comes up, its V row saying so.
	var window_fake: String = card.rally_cmd
	card.rally_cmd = _fake("no-window", "case \"$*\" in *--help*) echo '  --browser'; exit 0;; esac\nexit 9\n")
	card._window = -1
	_key(main, KEY_V)
	await _settled(card)
	_check(main._key_card.shown and main._key_card.viewer_note.contains("not installed"), "V, no --window: the key card says so (%s)" % main._key_card.viewer_note)
	_key(main, KEY_ESCAPE)
	main._key_card.viewer_note = ""
	card.rally_cmd = window_fake
	card._window = -1
	_click(main, main.band_rect().get_center())
	# A failure: the reason from stderr.
	card.rally_cmd = _fake("fail", "case \"$*\" in *--help*) echo '  --window'; exit 0;; esac\necho 'rally: the viewer did not answer' >&2\nexit 1\n")
	card._window = -1
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome.contains("couldn't open it (1)") and card.outcome.contains("did not answer"), "a failure says why: %s" % card.outcome)
	card.rally_cmd = "rally"
	card._window = -1
	_key(main, KEY_A)
	_check(not card.shown, "any key closes it")

	# A rally whose --window stays in the foreground: the cockpit never waits.
	var fake := _fake("foreground", "case \"$*\" in *--help*) echo '  --window  open it in a window'; exit 0;; esac\nexec sleep 30\n")
	var base := 0
	var b0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - b0 < 600:
		var g0 := Time.get_ticks_msec()
		await _frames(1)
		base = maxi(base, Time.get_ticks_msec() - g0)
	card.rally_cmd = fake
	card.launch_slow = 1.5
	card._window = -1
	_click(main, main.band_rect().get_center())
	_click(main, card.action_rect().get_center())
	var worst := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 600:
		var f0 := Time.get_ticks_msec()
		await _frames(1)
		worst = maxi(worst, Time.get_ticks_msec() - f0)
	_check(card.launching() and worst < base + 150, "a launch that stays in the foreground: frames keep coming (worst %d ms, idle %d ms)" % [worst, base])
	_click(main, card.action_rect().get_center())
	_check(card.outcome.contains("one at a time"), "a second click while it runs is refused: %s" % card.outcome)
	while Time.get_ticks_msec() - t0 < 2500:
		await _frames(1)
	_check(card.outcome.contains("its own now"), "past the wait, the card stops waiting: %s" % card.outcome)
	OS.kill(card._pid)
	card.rally_cmd = "rally"
	card._window = -1
	card._pid = -1
	_key(main, KEY_ESCAPE)

	# Desktop mode: the band joins the click area only while it shows an item.
	main.desktop = true
	main._update_passthrough()
	var k: float = get_viewport().get_final_transform().get_scale().y
	_check(_has_rect(get_window().mouse_passthrough_polygon, main.band_rect(), k), "desktop, an item on the band: its rect takes clicks")
	Rally.stop()
	Register.clear_all()
	await _frames(Register.HOLD * 60 + 4)
	_check(not main.band_clickable() and not _has_rect(get_window().mouse_passthrough_polygon, main.band_rect(), k),
		"desktop, the band calm: its rect passes clicks through")
	_click(main, main.band_rect().get_center())
	_check(not card.shown, "a click where a calm band would be opens nothing")
	main.desktop = false
	main._update_passthrough()

	# Dismissal (YGG-62), end to end: the watchman's operator item, tagged by
	# its urgent seqs, dismissed with the band's ×.
	src = Rally.use_synthetic("voyage")
	src.seek(33.0)
	await _frames(6)
	_check(Register.shown().get("key", "") == "rally:operator" and Register.shown().get("tag", "") == "4242",
		"the operator item carries its urgent seqs (%s)" % Register.shown().get("tag", ""))
	_click(main, main.band_close_rect().get_center())
	await _frames(4)
	_check(not card.shown and Register.is_dismissed("rally:operator") and not main.band_clickable(),
		"the band's × dismisses it, and opens no card")
	await _frames(12)
	_check(Register.is_dismissed("rally:operator") and Register.shown().is_empty(), "the watchman's next look leaves it dismissed")
	Rally.stop()
	await _frames(4)
	# DISMISS on the card: open it from the band, then dismiss.
	Register.propose("lamp:disk", Register.CAUTION, "disk 91%", "filling", "lamplighter")
	await _frames(4)
	_click(main, main.band_rect().get_center())
	await _frames(2)
	_check(card.shown and card.dismiss_rect().has_area() and not card.action_rect().has_area(), "the card has DISMISS where there's no route")
	_click(main, card.dismiss_rect().get_center())
	await _frames(2)
	_check(not card.shown and Register.is_dismissed("lamp:disk"), "DISMISS on the card dismisses it and closes the card")
	# A dismissed critical: off the band, the faint mark stands.
	Register.propose("rally:service", Register.CRITICAL, "rally unreachable", "6300 refused", "watchman")
	await _frames(4)
	_click(main, main.band_close_rect().get_center())
	await _frames(2)
	_check(Register.shown().is_empty() and Register.dismissed_critical() and Palette.mood == 0.0, "a dismissed critical: off the band, its mark stands")
	Register.clear_all()
	Register._dismissed = {}

	# Anything else: what and why, and who keeps it; no route.
	d = CARD.detail("lamp:disk", {"what": "disk filling", "why": "91% used", "owner": "lamplighter", "since": Time.get_unix_time_from_system() - 600.0})
	rows = _rows(d)
	_check(rows.get("WHY", "") == "91% used" and d["route"] == "" and d["held"].contains("lamplighter"), "a lamp caution: why, no route, the lamplighter's")
	# Agent-written names never reach a process unchecked.
	_check(CARD._route_ok("inbox/12") and not CARD._route_ok("team/x;rm -rf ~") and not CARD._route_ok(""), "a route with odd characters is refused")
	_check(CARD.age(30) == "30S" and CARD.age(300) == "5M" and CARD.age(3900) == "1H 05M", "ages read as the tree's (Rally.span)")

	print("band_card_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)
