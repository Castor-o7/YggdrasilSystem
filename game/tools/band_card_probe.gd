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


## A fake rally script in user://, its body after the shebang.
func _fake(name: String, body: String) -> String:
	var path := ProjectSettings.globalize_path("user://fake-rally-%s.sh" % name)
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
	# No --window: the card says so and launches nothing.
	card.rally_cmd = _fake("no-window", "case \"$*\" in *--help*) echo '  --browser'; exit 0;; esac\nexit 9\n")
	card._window = -1
	_click(main, main.band_rect().get_center())
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome.contains("not installed") and card.outcome.contains("inbox/4242"), "no --window: the card says so (%s)" % card.outcome)
	_key(main, KEY_ESCAPE)
	# --window there: it runs with --at inbox/4242 and reports it opened.
	var log_at := ProjectSettings.globalize_path("user://fake-rally.args")
	card.rally_cmd = _fake("window", "case \"$*\" in *--help*) echo '  --window'; exit 0;; esac\necho \"$*\" > '%s'\necho '{\"window\": 1}'\n" % log_at)
	card._window = -1
	_click(main, main.band_rect().get_center())
	_click(main, card.action_rect().get_center())
	await _settled(card)
	_check(card.outcome == "opened in Rally: inbox/4242" and FileAccess.get_file_as_string(log_at).strip_edges() == "view --window --at inbox/4242",
		"--window: rally view --window --at inbox/4242 (%s)" % card.outcome)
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
	var fake := ProjectSettings.globalize_path("user://fake-rally.sh")
	var f := FileAccess.open(fake, FileAccess.WRITE)
	f.store_string("#!/bin/sh\ncase \"$*\" in *--help*) echo '  --window  open it in a window'; exit 0;; esac\nexec sleep 30\n")
	f.close()
	OS.execute("chmod", ["+x", fake])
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

	# A team's caution: caution's vibrant-gull misses its check-in from 15 s.
	src = Rally.use_synthetic("caution")
	src.seek(20.0)
	await _frames(6)
	var stall_key := "rally:stall:vibrant-gull:missed_check_in"
	d = CARD.detail(stall_key, {"what": "vibrant-gull", "why": "no record in the stall window", "owner": "watchman", "since": Time.get_unix_time_from_system() - 120.0})
	rows = _rows(d)
	_check(d["title"].begins_with("VIBRANT-GULL"), "a team's caution: %s" % d["title"])
	_check(rows.has("CLAIM") and rows.has("LAST RECORD"), "its claim (%s) and last record (%s)" % [rows.get("CLAIM", "?"), rows.get("LAST RECORD", "?")])
	_check(d["route"] == "team/vibrant-gull" and d["held"].contains("rally wake"), "Open in Rally at the team; waking is done elsewhere")
	Rally.stop()

	# Anything else: what and why, and who keeps it; no route.
	d = CARD.detail("lamp:disk", {"what": "disk filling", "why": "91% used", "owner": "lamplighter", "since": Time.get_unix_time_from_system() - 600.0})
	rows = _rows(d)
	_check(rows.get("WHY", "") == "91% used" and d["route"] == "" and d["held"].contains("lamplighter"), "a lamp caution: why, no route, the lamplighter's")
	# Agent-written names never reach a process unchecked.
	d = CARD.detail("rally:stall:x;rm -rf ~:row", {"what": "x", "why": "y"})
	_check(d["route"] == "", "a route with odd characters is dropped")
	_check(CARD.age(30) == "30S" and CARD.age(300) == "5M" and CARD.age(3900) == "1H 05M", "ages read as the tree's (Rally.span)")

	print("band_card_probe: %d checks, %d failed" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)
