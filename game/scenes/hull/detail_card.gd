extends Node2D
## The band's detail card (YGG-45; Josh 12-16: "if I click on the
## prominently displayed banner I should be able to address the
## notification"). A click on the register's band opens it over the hull:
## the shown item in full, from Rally's state, and what can be done about
## it.
##   the operator needed   each urgent inbox item: its ask, what it holds
##                         up, its age and record number, who raised it
##   anything else         what, why and since, and who keeps it
## Its one action, "Open in Rally", runs `rally view --window --at <route>`
## (RAL-208, jade-blenny), which opens the viewer there or brings its window
## forward; it runs as a polled child process, never waited on. The cockpit stays read-only (viewer.json): it never ticks an
## item off or wakes a team. Where that's done somewhere else, the card
## says so and where (the held-actions rule). When the installed rally has
## no --window, the card says that and launches nothing.
##
## Esc, any key, or a click outside it closes it (main.gd); a click on the
## action runs it. Drawn as the key card is: ground, hairline, gold corners.

const FADE := 0.2
const W := 620.0
const PAD := 24.0
const ROW := 19.0
const TITLE_SIZE := 13
const TEXT_SIZE := 11
const LABEL_W := 92.0
const CORNER := 16.0
const ACTION_H := 26.0
const TOP := 80.0               # design px from the top: under the band
const MAX_ITEMS := 3            # urgent items drawn; the rest a count

## What the cockpit can't do, and where it's done (the held-actions rule).
const HELD := {
	"operator": "Ticking it off is the operator's, in Rally: `rally inbox done %s`, or the viewer. The cockpit only reads.",
	"rally": "The rally service and Marshal are kept by the lamplighter on Murph. The cockpit only reads.",
	"lamp": "Units and disks are the lamplighter's, on Murph. The cockpit only reads.",
	"other": "Nothing here to do from the cockpit: it only reads.",
}

## A launch ended (or was refused), with what the card says: main.gd shows
## it for V, which has no card up (YGG-64).
signal finished(what: String)

var shown := false
## The Register key and item the card was opened on.
var key := ""
var item := {}
## What the card says: see detail().
var content := {}
## The action's outcome, for the card: "" until run.
var outcome := ""
var _alpha := 0.0
var _font: Font
## Whether the installed rally has --window: -1 unknown, 0 no, 1 yes.
var _window := -1
## The launch in flight: its pid (-1 none), pipes, stage ("help", "open"),
## route and start (s).
var _pid := -1
var _pipe := {}
var _stage := ""
var _route := ""
var _launched_at := 0.0
var _said_slow := false


func _ready() -> void:
	_font = Palette.FONT
	z_index = 11
	visible = false


## Open on the band's item (Register.shown(), with its key).
func open(shown_item: Dictionary) -> void:
	item = shown_item.duplicate()
	key = str(item.get("key", ""))
	outcome = ""
	content = detail(key, item)
	shown = true
	Pace.stir(FADE + 0.1)
	queue_redraw()


func close() -> void:
	shown = false
	Pace.stir(FADE + 0.1)


## The card's content for a Register key and its item, from Rally's state:
## {title, rows: [[label, text]], route (for --at, "" for none), held}.
static func detail(k: String, it: Dictionary) -> Dictionary:
	var rows: Array = []
	var route := ""
	var held: String = HELD["other"]
	var title := str(it.get("what", "")).to_upper()
	var now := Time.get_unix_time_from_system()
	if k == "rally:operator":
		title = "OPERATOR NEEDED"
		var inbox: Dictionary = Rally.state.get("inbox", {})
		var items: Array = inbox.get("items", [])
		var n := 0
		for u in items:
			if not u is Dictionary:
				continue
			n += 1
			if n > MAX_ITEMS:
				continue
			if n > 1:
				rows.append(["", ""])
			var ask := str(u.get("ask", ""))
			var note := str(u.get("note", ""))
			rows.append(["ASK", ask if ask != "" else note])
			if ask != "" and note != "":
				rows.append(["NOTE", note])
			if str(u.get("holds_up", "")) != "":
				rows.append(["HOLDS UP", str(u["holds_up"])])
			var at := float(u.get("at_ms", 0)) / 1000.0
			rows.append(["AGE", age(now - at) if at > 0.0 else "unknown"])
			rows.append(["RECORD", "#%d%s" % [int(u.get("seq", 0)),
				(" · raised by %s" % u["raised_by"]) if str(u.get("raised_by", "")) != "" else ""]])
			if route == "":
				route = "inbox/%d" % int(u.get("seq", 0))
				held = HELD["operator"] % int(u.get("seq", 0))
		if n > MAX_ITEMS:
			rows.append(["", "and %d more urgent, in Rally" % (n - MAX_ITEMS)])
		if n == 0:
			rows.append(["WHY", str(it.get("why", ""))])
			rows.append(["", "The feed carries no items yet (an older helper): open Rally's inbox."])
			route = "inbox"
			held = HELD["operator"] % "<seq>"
	else:
		rows.append(["WHY", str(it.get("why", ""))])
		if k.begins_with("rally:"):
			held = HELD["rally"]
		elif k.begins_with("lamp:"):
			held = HELD["lamp"]
	# How long it has been on the band, unless an item's own AGE says it
	# already (the operator's band is dated from its oldest item, YGG-50).
	if float(it.get("since", 0.0)) > 0.0 and not (k == "rally:operator" and route.begins_with("inbox/")):
		rows.append(["ON THE BAND", "%s AGO" % age(now - float(it["since"]))])
	if str(it.get("owner", "")) != "":
		rows.append(["INSTRUMENT", str(it["owner"])])
	# Routes are checked as the viewer checks them: nothing else goes to a process.
	if not _route_ok(route):
		route = ""
	return {"title": title, "rows": rows, "route": route, "held": held}


static func _route_ok(r: String) -> bool:
	if r.is_empty():
		return false
	var re := RegEx.create_from_string("^[A-Za-z0-9/._-]+$")
	return re.search(r) != null


## A short age, as the tree and the watchman disc write it (Rally.span,
## YGG-47): 45S, 7M, 2H 05M, 28D 22H.
static func age(s: float) -> String:
	return Rally.span(s)


## The card in canvas coordinates, centred, under the band.
func rect() -> Rect2:
	var h := _height()
	var vw := get_viewport_rect().size.x
	return Rect2(Vector2((vw - W) * 0.5, TOP), Vector2(W, h))


## The action's button, in canvas coordinates; empty with no route.
func action_rect() -> Rect2:
	if str(content.get("route", "")) == "":
		return Rect2()
	var r := rect()
	return Rect2(r.position.x + PAD, r.end.y - PAD - ACTION_H, 170.0, ACTION_H)


## DISMISS, beside Open in Rally (or in its place): hides the item on the
## band until it changes (YGG-62).
func dismiss_rect() -> Rect2:
	var r := rect()
	var a := action_rect()
	var x := a.end.x + 12.0 if a.has_area() else r.position.x + PAD
	return Rect2(x, r.end.y - PAD - ACTION_H, 110.0, ACTION_H)


## What a click at `p` (canvas) means: "action", "dismiss", "inside" or "outside".
func hit(p: Vector2) -> String:
	if action_rect().has_point(p):
		return "action"
	if dismiss_rect().has_point(p):
		return "dismiss"
	return "inside" if rect().has_point(p) else "outside"


func _wrapped(text: String) -> int:
	var w := W - PAD * 2.0 - LABEL_W
	return maxi(1, ceili(_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x / w))


func _height() -> float:
	if _font == null:
		_font = Palette.FONT
	var lines := 0
	for row in content.get("rows", []):
		lines += _wrapped(str(row[1]))
	var held_lines := _wrapped(str(content.get("held", ""))) + (1 if outcome != "" else 0)
	return PAD * 2.0 + 28.0 + ROW * (lines + held_lines + 0.5) + 14.0 + ACTION_H


# --- The action ------------------------------------------------------------------

## Open in Rally: `rally view --window --at <route>`, as a child process
## polled from _process. Nothing here ever waits on it: the main thread
## never blocks, whatever rally does (RAL-208 detaches and returns in about
## 2 s, but a rally that stayed in the foreground must not freeze the
## cockpit). One launch at a time: another click while one runs is refused,
## and the card says so. Past LAUNCH_SLOW the card stops waiting and says
## the window is Rally's now; the process is left to itself. The first open
## after a rally update restarts the viewer and takes up to ~21 s (jade-
## blenny, RAL-208); later ones 1.5 s, a reuse 0.04 s.
const LAUNCH_SLOW := 25.0

## The rally command and how long to wait on it (a probe uses a fake).
var rally_cmd := "rally"
var launch_slow := LAUNCH_SLOW
## systemd-run, found on PATH at first use ("" where there is none: the
## Mac). The cockpit runs as a systemd unit, and a plain child lands in its
## cgroup: every cockpit stop or redeploy then killed Josh's viewer and its
## window (the 17:19 outage). So `rally view --window` runs in a transient
## scope of its own, rally-view-<pid>-<ms>.scope: systemd-run --scope runs it
## in the foreground, so its exit code and stderr still reach _poll, and the
## scope outlives it while the window and `rally web` run, then is collected
## (YGG-64, as NERViewer gets its own unit). A probe sets a fake.
var systemd_run_cmd := "?"

func act() -> void:
	var route := str(content.get("route", ""))
	if route == "":
		return
	_launch(route)


## V (Josh, 12-16): the viewer's home, `rally view --window` with no --at; it
## opens the dashboard or brings its window forward. The same launcher as
## the card's action: its own scope, polled, one at a time.
func open_home() -> void:
	_launch("")


func _launch(route: String) -> void:
	if launching():
		_done("already opening Rally: one at a time")
		return
	_route = route
	outcome = "opening Rally… (the first open can take 20 s)"
	queue_redraw()
	if _window < 0:
		_spawn("help", [rally_cmd, "view", "--help"])
	else:
		_open()


## Whether a launch is still in flight.
func launching() -> bool:
	return _pid >= 0 and OS.is_process_running(_pid)


func _open() -> void:
	if _window == 0:
		if _route == "":
			_done("needs `rally view --window` (RAL-208), not installed yet")
		else:
			_done("needs `rally view --window` (RAL-208), not installed yet: open Rally's viewer at %s" % _route)
		return
	var argv := [rally_cmd, "view", "--window"]
	if _route != "":
		argv += ["--at", _route]
	var run := _systemd_run()
	if run.is_empty():
		_spawn("open", argv)
	else:
		_spawn("open", [run] + scope_args("rally-view-%d-%d" % [OS.get_process_id(), Time.get_ticks_msec()]) + argv)


## systemd-run's arguments for a scope of its own named `unit`, before the
## command: the scope keeps the caller's environment (display, PATH).
static func scope_args(unit: String) -> Array:
	return ["--user", "--scope", "--collect", "--quiet", "--unit=" + unit, "--"]


func _systemd_run() -> String:
	if systemd_run_cmd == "?":
		systemd_run_cmd = ""
		for dir in OS.get_environment("PATH").split(":", false):
			if FileAccess.file_exists(dir.path_join("systemd-run")):
				systemd_run_cmd = dir.path_join("systemd-run")
				break
	return systemd_run_cmd


func _spawn(stage: String, argv: Array) -> void:
	var p := OS.execute_with_pipe(str(argv[0]), PackedStringArray(argv.slice(1)), false)
	if p.is_empty():
		_done("couldn't run rally (is it on PATH?)")
		return
	_stage = stage
	_pipe = p
	_pid = int(p["pid"])
	_said_slow = false
	_launched_at = Time.get_ticks_msec() / 1000.0


## Poll the child without waiting on it; read its pipes only once it ended.
func _poll() -> void:
	if _pid < 0:
		return
	if OS.is_process_running(_pid):
		if _stage == "open" and not _said_slow and Time.get_ticks_msec() / 1000.0 - _launched_at > launch_slow:
			_said_slow = true
			_done("Rally's window is its own now (the command is still running)")
		return
	var code := OS.get_process_exit_code(_pid)
	var out := _drain(_pipe.get("stdio"))
	var err := _drain(_pipe.get("stderr"))
	_pid = -1
	_pipe = {}
	match _stage:
		"help":
			_window = 1 if "--window" in out else 0
			_open()
		"open":
			if code == 0:
				_done("opened in Rally: %s" % (_route if _route != "" else "the dashboard"))
			else:
				var why := err.strip_edges()
				why = why.get_slice("\n", why.get_slice_count("\n") - 1) if why != "" else "no reason given"
				_done("Rally couldn't open it (%d): %s" % [code, why])


static func _drain(f) -> String:
	if not f is FileAccess:
		return ""
	var bytes := PackedByteArray()
	for i in 64:
		var b: PackedByteArray = f.get_buffer(4096)
		bytes.append_array(b)
		if b.size() < 4096:
			break
	return bytes.get_string_from_utf8()


func _done(what: String) -> void:
	outcome = what
	print("detail card: %s" % what)
	queue_redraw()
	finished.emit(what)


# --- Drawing ---------------------------------------------------------------------

func _process(dt: float) -> void:
	_poll()
	var target := 1.0 if shown else 0.0
	if _alpha == target:
		return
	_alpha = move_toward(_alpha, target, dt / FADE)
	visible = _alpha > 0.0
	queue_redraw()


func _draw() -> void:
	if content.is_empty():
		return
	var r := rect()
	var ground := Palette.color("ground")
	var frame := Palette.color("frame")
	var light := Palette.color("light")
	var gold := Palette.color("core")
	var ink := Palette.color("alarm" if int(item.get("level", 1)) >= 2 else "caution")
	draw_rect(r, Palette.dim(ground, 0.9 * _alpha))
	draw_rect(r, Palette.dim(frame, 0.45 * _alpha), false, 1.0, true)
	_corners(r, Palette.dim(gold, 0.8 * _alpha))
	var x := r.position.x + PAD
	var y := r.position.y + PAD + TITLE_SIZE
	var text_w := W - PAD * 2.0 - LABEL_W
	draw_string(_font, Vector2(x, y), str(content["title"]), HORIZONTAL_ALIGNMENT_LEFT, W - PAD * 2.0 - 150.0, TITLE_SIZE, Palette.dim(ink, _alpha))
	draw_string(_font, Vector2(r.end.x - PAD - 150.0, y), "esc or click outside", HORIZONTAL_ALIGNMENT_RIGHT, 150.0, TEXT_SIZE - 1, Palette.dim(frame, 0.9 * _alpha))
	y += 28.0
	for row in content["rows"]:
		draw_string(_font, Vector2(x, y), str(row[0]), HORIZONTAL_ALIGNMENT_LEFT, LABEL_W - 8.0, TEXT_SIZE - 1, Palette.dim(frame, _alpha))
		var n := _wrapped(str(row[1]))
		draw_multiline_string(_font, Vector2(x + LABEL_W, y), str(row[1]), HORIZONTAL_ALIGNMENT_LEFT, text_w, TEXT_SIZE, n, Palette.dim(light, 0.9 * _alpha))
		y += ROW * n
	y += ROW * 0.5
	var held := str(content["held"])
	draw_multiline_string(_font, Vector2(x, y), held, HORIZONTAL_ALIGNMENT_LEFT, W - PAD * 2.0, TEXT_SIZE, -1, Palette.dim(frame, 0.95 * _alpha))
	var a := action_rect()
	if a.has_area():
		draw_rect(a, Palette.dim(gold, 0.12 * _alpha))
		draw_rect(a, Palette.dim(gold, 0.8 * _alpha), false, 1.0, true)
		draw_string(_font, Vector2(a.position.x + 12.0, a.position.y + a.size.y * 0.5 + TEXT_SIZE * 0.35), "OPEN IN RALLY", HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, Palette.dim(gold, _alpha))
	var dr := dismiss_rect()
	draw_rect(dr, Palette.dim(frame, 0.7 * _alpha), false, 1.0, true)
	draw_string(_font, Vector2(dr.position.x + 12.0, dr.position.y + dr.size.y * 0.5 + TEXT_SIZE * 0.35), "DISMISS", HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE, Palette.dim(light, 0.85 * _alpha))
	if outcome != "":
		# Its own line above the buttons (_height counts it).
		draw_string(_font, Vector2(r.position.x + PAD, dr.position.y - 10.0), outcome, HORIZONTAL_ALIGNMENT_LEFT, W - PAD * 2.0, TEXT_SIZE - 1, Palette.dim(gold, 0.85 * _alpha))


## Bracket ticks at the corners, as the key card's.
func _corners(r: Rect2, col: Color) -> void:
	for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
		var sx := 1.0 if c.x == r.position.x else -1.0
		var sy := 1.0 if c.y == r.position.y else -1.0
		draw_line(c, c + Vector2(sx * CORNER, 0.0), col, 2.0, true)
		draw_line(c, c + Vector2(0.0, sy * CORNER), col, 2.0, true)
