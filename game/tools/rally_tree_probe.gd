extends Node
## The tree in rally mode (YGG-10): a bud is an open claim, the sap runs
## only while a job does, a stall dims, a parked team stays a ghost until
## the close. Its labels (YGG-12): a second line, and ghosts' names giving
## way to live ones. Plays the synthetic scenarios (rally/rally_synthetic.gd) and
## steps the tree by hand. Prints each check and exits 1 on any failure.
## Run: godot --headless --path game res://tools/rally_tree_probe.tscn

const TREE := preload("res://scenes/void/tree.gd")
const ETHER := preload("res://scenes/void/ether.gd")
const BEAD := 0.08
const LIVE_TEAMS := '[{"name": "soaring-oasis", "story": "RAL-207", "session": {"count": 1, "working": 1, "names": ["soaring-oasis"]}}, {"name": "rugged-gull", "session": {"count": 1, "working": 1, "names": ["rugged-gull"]}}, {"name": "jade-blenny", "story": "RAL-208", "session": {"count": 1, "working": 1, "names": ["jade-blenny"]}}, {"name": "chipper-chipmunk", "stall": "out_of_work", "session": {"count": 1, "working": 1, "names": ["chipper-chipmunk"]}}, {"name": "sparkling-pronghorn", "stall": "out_of_work", "session": {"count": 1, "working": 0, "names": ["sparkling-pronghorn"]}}, {"name": "cobalt-bream", "story": "RAL-144", "session": {"count": 0, "working": 0, "names": []}}, {"name": "sunlit-hornet", "story": "RAL-200", "stall": "cant_be_woken_with_claim", "resting": true, "session": {"count": 1, "working": 0, "names": ["sunlit-hornet"]}}]'   # bough.gdshader: no sap below this heat

var _failed := 0
var _checks := 0


func _ready() -> void:
	var tree: Node2D = TREE.new()
	add_child(tree)

	# calm, 20 s in: four teams with claims; sleek-moth parked at 8 s.
	var src := _play(tree, "calm", 20.0)
	var apps: Dictionary = Rally.apps
	_check("every team holding a claim has a bud", _all(["deft-pelican", "steely-ridge", "vibrant-gull", "balmy-earwig"], func(id): return tree._bud(apps[id])))
	_check("one bud each, not only the newest record", _count(func(a): return tree._bud(a)) == 4)
	_check("the sap runs on the team whose job runs", tree._branches["balmy-earwig"].heat >= BEAD)
	_check("and on no other, however recent its records", _all(["deft-pelican", "steely-ridge", "vibrant-gull"], func(id): return tree._branches[id].heat < BEAD))
	_check("a parked team stays a ghost, though it ran briefly", tree._branches.has("sleek-moth") and is_equal_approx(tree._branches["sleek-moth"].life, TREE.GHOST))
	_check("a ghost has no bud", not tree._bud(apps["sleek-moth"]))
	# Labels (YGG-12): a second line for what the team holds, or why not.
	_check("a claim's line names it, its part and how long it's held", tree._subline(apps["deft-pelican"]) == "DSM-125 P1 · 38M")
	_check("a claim without a part names the story alone", tree._subline(apps["steely-ridge"]).begins_with("DSM-52 · "))
	_check("a parked team's line says so, and when", tree._subline(apps["sleek-moth"]).begins_with("PARKED "))
	# YGG-72: on demand, one line. A pointer on a branch whose team holds a
	# titled story gets that title; off every branch, or on a ghost, none.
	# Laid out where the void lays it (the probe never runs _process).
	var os_was: Vector2 = tree._os
	tree._os = tree.get_viewport_rect().size * Vector2(0.5, 1.0) - Vector2(0, TREE.OS_RISE)
	tree._lay_out()
	var mid := func(id):
		for entry in tree._laid:
			if entry[2].id == id:
				var pts: PackedVector2Array = entry[4]
				return pts[pts.size() / 2]
		return Vector2(-999, -999)
	var on_pelican: Vector2 = mid.call("deft-pelican")
	_check("a branch's hover is its story's title", tree.hover_at(on_pelican) == ["deft-pelican", "Ledger compaction keeps every merge"])
	_check("a little off the bough still finds it", tree.hover_at(on_pelican + Vector2(0, 8)) == ["deft-pelican", "Ledger compaction keeps every merge"])
	_check("off every branch, nothing", tree.hover_at(Vector2(3, 3)).is_empty())
	_check("a ghost holds no story: nothing", tree.hover_at(mid.call("sleek-moth")).is_empty() or tree.hover_at(mid.call("sleek-moth"))[0] != "sleek-moth")
	_check("the team carries its story's leg, or none", apps["deft-pelican"].leg == "1" and apps["balmy-earwig"].leg == "")
	_check("the rally's legs reach the cockpit", (Rally.state.get("rally", {}).get("legs", []) as Array).size() == 3)
	_check("a title is one line, cut with an ellipsis", TREE.hover_line("a\nb") == "a b"
		and TREE.hover_line("x".repeat(100)).length() == TREE.HOVER_CHARS and TREE.hover_line("x".repeat(100)).ends_with("…"))
	tree._hover(0.1)
	_check("no pointer on a branch, no line drawn", tree._hover_k == 0.0 and tree._hover_text.is_empty())
	tree.pointer = on_pelican
	tree._hover(TREE.HOVER_FADE / 2.0)
	_check("on a branch, the line fades in", tree._hover_k > 0.4 and tree._hover_k < 0.6 and tree._hover_text == "Ledger compaction keeps every merge")
	tree._hover(TREE.HOVER_FADE)
	_check("beside the pointer, on screen", tree._hover_k == 1.0 and tree._hover_at.distance_to(on_pelican) < 40.0
		and tree.get_viewport_rect().encloses(tree._hover_rect()))
	var over_names := false
	for q in tree._quiet:
		over_names = over_names or q.intersects(tree._hover_rect())
	_check("and over no caption", not over_names)
	tree.pointer = Vector2(3, 3)
	tree._hover(TREE.HOVER_FADE / 2.0)
	_check("off it, the line fades out, still saying it", tree._hover_k > 0.4 and tree._hover_k < 0.6 and not tree._hover_text.is_empty())
	tree._hover(TREE.HOVER_FADE)
	_check("and is gone", tree._hover_k == 0.0 and tree._hover_text.is_empty())
	tree.pointer = null
	tree._rally = false
	_check("out of rally mode, no hover", tree.hover_at(on_pelican).is_empty())
	tree._rally = true
	tree._os = os_was
	tree._lay_out()
	# Laid over deft-pelican's branch, the ghost's name would sit on its.
	var ghost_b = tree._branches["sleek-moth"]
	var live_b = tree._branches["deft-pelican"]
	var was := [ghost_b.az, ghost_b.el, ghost_b.reach, ghost_b.twigs.duplicate()]
	ghost_b.twigs = live_b.twigs.duplicate()
	ghost_b.az = live_b.az
	ghost_b.el = live_b.el
	ghost_b.reach = live_b.reach
	tree._lay_out()
	var yielded: Dictionary = tree._yielded_labels()
	_check("a ghost's name gives way to a live one it would sit on", yielded.has("sleek-moth"))
	_check("no live team's name gives way", _all(["deft-pelican", "steely-ridge", "vibrant-gull", "balmy-earwig"], func(id): return not yielded.has(id)))
	ghost_b.az = was[0]
	ghost_b.el = was[1]
	ghost_b.reach = was[2]
	ghost_b.twigs = was[3]
	tree._lay_out()
	# YGG-48: one rule for every caption, tight beside its branch's end,
	# never on its own stem; a branch with no twig is no farther from it.
	_check("every caption sits beside its end, off its stem", _captions_tight(tree))
	var bare_id := "steely-ridge"
	tree._branches[bare_id].twigs.clear()
	tree._lay_out()
	_check("with no twig, the caption keeps to the tip", _captions_tight(tree))
	_check("the void keeps quiet under the hull's words", ETHER._hush(Vector2(50, 50), [Rect2(0, 0, 100, 100)]) == 0.0
		and ETHER._hush(Vector2(400, 50), [Rect2(0, 0, 100, 100)]) == 1.0
		and ETHER._hush(Vector2(118, 50), [Rect2(0, 0, 100, 100)]) > 0.0
		and ETHER._hush(Vector2(400, 50), [] as Array[Rect2]) == 1.0)
	# YGG-51: the tree's captions are quiet rects too, as last drawn.
	tree._crown.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var quiet: Array[Rect2] = tree.quiet_rects()
	var shown := 0
	for entry in tree._laid:
		if entry[1].growth >= 1.0 and not tree._yielded_labels().has(entry[2].id):
			shown += 1
	_check("every caption drawn is a quiet rect (%d of %d)" % [quiet.size(), shown], shown > 0 and quiet.size() == shown)
	var hushed := true
	for r in quiet:
		hushed = hushed and ETHER._hush(r.get_center(), quiet) == 0.0
	_check("and the ether is silent at each caption", hushed)
	# YGG-63: captions, plates included, draw on their own node above the
	# crown and the cores, so no bud or glow covers a plated caption.
	var kids := tree.get_children()
	_check("captions draw last, above the crown and the cores",
		kids[-1] == tree._captions and kids.find(tree._cores) < kids.find(tree._captions) and kids.find(tree._crown) < kids.find(tree._cores))
	var texts: int = tree._caption_ops.filter(func(op): return op[0] == "text").size()
	_check("every drawn caption is on that node (%d lines for %d captions)" % [texts, shown], texts >= shown and shown > 0)
	tree.visible = false
	_check("a hidden tree asks for no quiet", tree.quiet_rects().is_empty())
	tree.visible = true

	# caution, 30 s in: vibrant-gull has dropped its claim and stalled.
	src = _play(tree, "caution", 30.0)
	apps = Rally.apps
	_check("a stalled team dims", tree._dim(apps["vibrant-gull"]))
	_check("having dropped its claim, it has no bud", not tree._bud(apps["vibrant-gull"]))
	_check("a stall's line gives its reason", tree._subline(apps["vibrant-gull"]).begins_with("NO CHECK-IN"))
	_check("the others neither dim nor lose their buds", _all(["deft-pelican", "steely-ridge", "balmy-earwig"], func(id): return tree._bud(apps[id]) and not tree._dim(apps[id])))

	# A stalled claim (D3): the bud stays, its halo goes still on the cores.
	var gull = apps["deft-pelican"]
	gull.stall = "missed_check_in"
	_check("a stalled claim keeps its bud and dims", tree._bud(gull) and tree._dim(gull))
	gull.stall = ""

	# The feed lost (YGG-30): the last known tree holds, frozen. The same
	# branches, unmoved, grown as they were, the buds kept, at the ghost
	# register's level once past the grace; still, not breathing.
	src = _play(tree, "service_down", 14.0)
	var held_was := {}
	for id in tree._branches:
		var b = tree._branches[id]
		held_was[id] = [snappedf(b.az, 0.001), snappedf(b.el, 0.001), b.growth, b.twigs.duplicate(), b.heat, b.sap]
	var buds := _count_buds(tree)
	var at := 14.0
	while at < 30.0:
		at += 2.0
		src.seek(at)
		_settle(tree, 10)
	_settle(tree, 60)
	_check("feed lost: the picture freezes", Rally.frozen and tree._frozen())
	_check("frozen: the same branches", tree._branches.keys().size() == held_was.size() and _all(held_was.keys(), func(id): return tree._branches.has(id)))
	_check("frozen: nothing moved, grew or flowed", _all(held_was.keys(), func(id):
		var b = tree._branches[id]
		return [snappedf(b.az, 0.001), snappedf(b.el, 0.001), b.growth, b.twigs, b.heat, b.sap] == held_was[id]))
	_check("frozen: the held at the ghost register's level", _all(held_was.keys(), func(id):
		return not Rally.apps[id].held or is_equal_approx(tree._branches[id].life, TREE.FROZEN)))
	_check("frozen: above a withered ghost", TREE.FROZEN > TREE.GHOST)
	_check("frozen: the buds kept (%d)" % buds, buds > 0 and _count_buds(tree) == buds)
	_check("frozen: no breath", tree._breath() == TREE.FROZEN_BREATH)
	src.seek(50.0)
	_settle(tree, 40)
	_check("back up: it thaws", not Rally.frozen and not tree._frozen() and Rally.apps.values().all(func(a): return not a.held))

	# service_down, 30 s in: nothing reads the rally, so every team is a ghost and all hold.
	src = _play(tree, "service_down", 30.0)
	_check("with the service down every team is a ghost", Rally.source_name == "none" and Rally.alive_apps().is_empty())
	_check("while nothing reads the rally, no second lines", _all(tree._branches.keys(), func(id): return tree._subline(Rally.apps[id]).is_empty()))
	_check("and every ghost holds", tree._branches.size() == 5 and _all(tree._branches.keys(), func(id): return tree._branches[id].life >= TREE.GHOST - 0.001))
	src.seek(50.0)
	_settle(tree, 40)
	_check("back up, they revive in place", _all(["deft-pelican", "steely-ridge", "vibrant-gull", "balmy-earwig"], func(id): return tree._branches[id].life == 1.0))

	# voyage: the rally closes at 80 s, and its ghosts fade out whole.
	src = _play(tree, "voyage", 60.0)
	_check("during the voyage the teams are on the tree", tree._branches.size() == 4)
	src.seek(85.0)
	_settle(tree, 120)
	_check("after the close every ghost has faded", tree._branches.is_empty())

	# restart (YGG-18): at 20 s steely-ridge's session restarts as keen-ridge,
	# which succeeds it and keeps DSM-52.
	src = _play(tree, "restart", 18.0)
	tree._lay_out()   # the boughs are made with the geometry
	var before: Dictionary = tree._branches.duplicate()
	var steely = before.get("steely-ridge")
	var az: float = steely.az_target if steely else 0.0
	var bough: Line2D = tree._boughs.get("steely-ridge")
	_check("before the restart steely-ridge has its branch and named twig", steely != null and Array(steely.twig_names) == ["steely-ridge"])
	src.seek(20.0)
	tree._sync(0.1)
	_check("the successor takes the same branch", tree._branches.get("keen-ridge") == steely and not tree._branches.has("steely-ridge"))
	_check("and the same bough", bough != null and tree._boughs.get("keen-ridge") == bough)
	_check("and keeps its slot", absf(angle_difference(steely.az_target, az)) < 0.001)
	_check("its twig takes the predecessor's place and starts over", Array(steely.twig_names) == ["keen-ridge"] and steely.twigs[0] < 0.1)
	_settle(tree, 40)
	_check("and grows back there", steely.twigs.size() == 1 and steely.twigs[0] == 1.0)
	_check("no ghost is left of the predecessor", not tree._branches.has("steely-ridge") and tree._branches.size() == before.size())
	_check("the other teams keep their branches", _all(["deft-pelican", "vibrant-gull", "balmy-earwig"], func(id): return tree._branches.get(id) == before.get(id)))

	# Named twigs keep their places: a session gone mid-fan withers in place.
	var nb = tree._branches["balmy-earwig"]
	var team = Rally.apps["balmy-earwig"]
	nb.twigs.assign([1.0, 1.0, 1.0])
	nb.twig_names.assign(["a", "b", "c"])
	team.session_names = PackedStringArray(["a", "c"])
	team.windows = 2
	tree._grow_named_twigs(nb, team, 10.0)
	_check("a session gone from the middle withers in place", Array(nb.twig_names) == ["a", "", "c"] and Array(nb.twigs) == [1.0, 0.0, 1.0])
	team.session_names = PackedStringArray(["a", "c", "d"])
	team.windows = 3
	tree._grow_named_twigs(nb, team, 0.1)
	_check("a new session takes the withered place", Array(nb.twig_names) == ["a", "d", "c"])
	nb.twigs.assign([1.0, 1.0])
	nb.twig_names.assign(["", ""])
	team.session_names = PackedStringArray(["x"])
	team.windows = 2
	tree._grow_named_twigs(nb, team, 0.1)
	_check("named sessions adopt twigs grown unnamed, none doubled", nb.twigs.size() == 2 and nb.twig_names[0] == "x")

	# YGG-21 (a): `succeeds` a read late, after the successor grew its own branch.
	src = _play(tree, "restart", 18.0)
	tree._lay_out()
	var old_b = tree._branches.get("steely-ridge")
	src.seek(20.0)
	var heir = Rally.apps["keen-ridge"]
	var said: String = heir.succeeds
	heir.succeeds = ""
	_settle(tree, 20)
	tree._lay_out()
	_check("without succeeds the session grows a young branch of its own", tree._branches.has("keen-ridge") and tree._branches["keen-ridge"] != old_b)
	var young_bough: Line2D = tree._boughs.get("keen-ridge")
	heir.succeeds = said
	tree._sync(0.1)
	_check("when succeeds arrives it takes the predecessor's branch", tree._branches.get("keen-ridge") == old_b and not tree._branches.has("steely-ridge"))
	_check("and the young branch's bough goes", young_bough == null or young_bough.is_queued_for_deletion())

	# YGG-21 (b): never more than MAX_TWIGS, however many fade out meanwhile.
	var mb = tree._branches["balmy-earwig"]
	var mt = Rally.apps["balmy-earwig"]
	var gone: Array[String] = []
	var fresh := PackedStringArray()
	for i in TREE.MAX_TWIGS:
		gone.append("old%d" % i)
		fresh.append("new%d" % i)
	mb.twigs.assign([])
	for i in TREE.MAX_TWIGS:
		mb.twigs.append(0.5)
	mb.twig_names.assign(gone)
	mt.session_names = fresh
	mt.windows = TREE.MAX_TWIGS + 3
	tree._grow_named_twigs(mb, mt, 0.1)
	_check("new sessions arriving while old ones fade stay within MAX_TWIGS", mb.twigs.size() <= TREE.MAX_TWIGS)
	_check("and every new session has its twig", _all(Array(fresh), func(n): return mb.twig_names.has(n)))

	# YGG-21 (c): two live names on one spot: the farther moves, none hides.
	src = _play(tree, "calm", 20.0)
	var p1 = tree._branches["deft-pelican"]
	var p2 = tree._branches["steely-ridge"]
	p2.az = p1.az
	p2.el = p1.el
	p2.reach = p1.reach
	tree._lay_out()
	var placed: Array = tree._place_labels()
	_check("two live names on one spot: neither is hidden", not placed[0].has("deft-pelican") and not placed[0].has("steely-ridge"))
	_check("one of them is moved clear (nudged or to the other side)", placed[1].has("deft-pelican") or placed[1].has("steely-ridge")
		or placed[2].has("deft-pelican") or placed[2].has("steely-ridge"))

	# Out of rally mode nothing changes: the bud is the frontmost app.
	Rally.stop()
	tree.set_source(Workspace, false)
	var app := Workspace.App.new()
	app.active = true
	app.hidden = true
	app.cpu = 0.03
	_check("in workspace mode the bud is the frontmost app", tree._bud(app))
	_check("and the dim is a hidden app", tree._dim(app))
	_check("and the heat is the CPU", is_equal_approx(tree._heat_of(app), 0.03))
	_check("and names have no second line", tree._subline(app).is_empty())
	_check("and no name gives way", tree._yielded_labels().is_empty())
	var idle := Rally.Team.new()
	idle.alive = true
	tree.set_source(Rally, true)
	Rally.use_synthetic("calm")
	_check("a team with no claim, running nothing, is idle", tree._subline(idle) == "IDLE")
	idle.running = true
	_check("one with no claim running a job says so", tree._subline(idle) == "RUNNING")
	idle.running = false
	idle.resting = true
	_check("a resting team says so", tree._subline(idle) == "RESTING")
	# YGG-46: a claim with no session on a fresh roster, and a resting claim.
	var ses := {"count": 0, "working": 0, "names": [], "wake": "", "activity": ""}
	var line := {"kind": "state", "interval": 30, "service": {"up": true}, "marshal": {"up": true},
		"teams": [{"name": "ended-eel", "story": "RAL-144", "claim_since_ms": 1, "session": ses},
			{"name": "here-hare", "story": "RAL-9", "part": 2, "claim_since_ms": 1,
				"session": {"count": 1, "working": 1, "names": ["here-hare"], "wake": "busy", "activity": "busy"}},
			{"name": "rest-rook", "story": "RAL-200", "claim_since_ms": 1, "resting": true,
				"session": {"count": 1, "working": 0, "names": ["rest-rook"], "wake": "", "activity": "idle"}},
			{"name": "free-fox", "session": ses}]}
	Rally.ingest(line)
	var ended: Rally.Team = Rally.apps["ended-eel"]
	_check("a claim with no session on the roster says so", tree._subline(ended) == "NO SESSION · RAL-144")
	_check("and is dimmed, with no bud", tree._dim(ended) and not tree._bud(ended))
	_check("a claim with its session keeps the story", tree._subline(Rally.apps["here-hare"]).begins_with("RAL-9 P2 · ")
		and tree._bud(Rally.apps["here-hare"]) and not tree._dim(Rally.apps["here-hare"]))
	_check("a resting claim says RESTING and the story", tree._subline(Rally.apps["rest-rook"]) == "RESTING · RAL-200")
	_check("no claim and no session is only idle", tree._subline(Rally.apps["free-fox"]) == "IDLE")
	line["marshal"] = {"up": false, "reason": "timed out", "since_ms": 1}
	for t in line["teams"]:
		t.erase("session")
	Rally.ingest(line)
	_check("with the roster unread, the claim isn't called sessionless", tree._subline(ended).begins_with("RAL-144 · ")
		and tree._bud(ended))
	Rally.stop()
	_check("spans read as minutes, then hours", tree._span(7 * 60) == "7M" and tree._span(125 * 60 + 30) == "2H 05M")
	# YGG-47: past two days an age reads in days; stall rows in plain words.
	_check("past two days, days and hours", tree._span((28 * 24 + 22) * 3600 + 41 * 60) == "28D 22H"
		and tree._span(47 * 3600 + 59 * 60) == "47H 59M" and tree._span(48 * 3600) == "2D 00H")
	_check("under a minute, no seconds on the tree", tree._span(30) == "0M")
	_check("stall rows read as plain words", Rally.stall_words("cant_be_woken_with_claim") == "CAN'T BE WOKEN"
		and Rally.stall_words("out_of_work") == "NO WORK LEFT" and Rally.stall_words("missed_check_in") == "NO CHECK-IN"
		and Rally.stall_words("declared_blocked") == "BLOCKED" and Rally.stall_words("new_row") == "NEW ROW")

	# YGG-53: the live crown of 2026-12-16 16:20, where branches ran
	# through captions (sunlit-hornet's through SPARKLING-PRONGHORN).
	Rally.stop()
	Rally.apps.clear()
	tree.set_source(Workspace, false)
	Rally.use_synthetic("calm")
	tree.set_source(Rally, true)
	var teams: Array = JSON.parse_string(LIVE_TEAMS)
	for t in teams:
		t["claim_since_ms"] = 1 if t.has("story") else 0
	# Two reads: a team the first leaves out is held through one (YGG-68).
	for i in 2:
		Rally.ingest({"kind": "state", "interval": 30, "service": {"up": true}, "marshal": {"up": true}, "teams": teams})
	_settle(tree, 140)
	tree._lay_out()
	var res := _captions_clear(tree)
	_check("no caption is crossed by a line of the crown, unless on a plate (%s)" % [res[1]], res[0])
	_check("some caption moved or stood on a plate to get there", int(res[2]) > 0)
	# YGG-56: a caption never carried off: within a step of its end, and
	# nearer its own end than any other branch's.
	var near_res := _captions_own(tree)
	_check("every caption is nearest its own end, a step at most from it (%s)" % [near_res[1]], near_res[0])
	# The 16:48 case: two branches whose ends sit close, crowded; the one
	# that can't place nearest its own end takes a plate, never a long step.
	var cb = tree._branches.get("rugged-gull")
	var so = tree._branches.get("soaring-oasis")
	if cb != null and so != null:
		cb.el = so.el - 0.06
		cb.az = so.az - 0.05
		cb.reach = so.reach * 0.92
		_settle(tree, 4)
		tree._lay_out()
		near_res = _captions_own(tree)
		_check("crowded ends: still nearest its own, at most a step (%s)" % [near_res[1]], near_res[0])

	_transitions(tree)
	_sap(tree)

	print("rally_tree_probe: %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


## A fresh tree on a scenario at t, settled.
func _play(tree: Node2D, scenario: String, t: float) -> SyntheticRallySource:
	Rally.stop()
	Rally.apps.clear()
	tree.set_source(Workspace, false)
	var src := Rally.use_synthetic(scenario)
	tree.set_source(Rally, true)
	# Walk up to t, so the tree sees the teams as the scenario plays them.
	var step := 2.0
	var at := 0.0
	while at < t:
		at = minf(t, at + step)
		src.seek(at)
		_settle(tree, 10)
	_settle(tree, 120)
	return src


## Every laid branch's caption: its rect within a short reach of the
## branch's end (its twigs' tip, or its own), and clear of its own stem.
func _captions_tight(tree: Node2D) -> bool:
	var ok := true
	for entry in tree._laid:
		var b = entry[1]
		if b.growth < 1.0:
			continue
		var pts: PackedVector2Array = entry[4]
		var d2: Vector2 = (pts[-1] - pts[-2]).normalized()
		var reach := 0.0
		for g in b.twigs:
			reach = maxf(reach, g)
		var end: Vector2 = pts[-1] + d2 * TREE.TWIG_LEN * entry[6] * reach
		var r: Rect2 = tree._label(entry).rect
		var gap := Vector2(maxf(maxf(r.position.x - end.x, end.x - r.end.x), 0.0),
			maxf(maxf(r.position.y - end.y, end.y - r.end.y), 0.0)).length()
		var limit: float = TREE.LABEL_GAP + 2.0 + (TREE.TWIG_LEN * entry[6] * reach if b.twigs.size() > 1 else 0.0)
		var on_stem := false
		for i in range(pts.size() - 1):
			for u in [0.0, 0.5]:
				if r.has_point(pts[i].lerp(pts[i + 1], u)):
					on_stem = true
		if gap > limit or on_stem:
			print("  caption of %s: %.1f px from its end (limit %.1f), on its stem %s" % [entry[2].id, gap, limit, on_stem])
			ok = false
	return ok


## Every caption as drawn (placed: nudged, flipped): [none crossed by a
## line of the crown unless on a plate, the crossed ones, how many moved or
## plated].
func _captions_clear(tree: Node2D) -> Array:
	var placed: Array = tree._place_labels()
	var segs: Array = tree._crown_segments()
	var bad := []
	for entry in tree._laid:
		var id: String = entry[2].id
		if entry[1].growth < 1.0 or placed[0].has(id):
			continue
		var r: Rect2 = tree._label(entry, placed[2].has(id)).rect
		r.position += placed[1].get(id, Vector2.ZERO)
		if tree._crosses(r, segs) and not placed[3].has(id):
			bad.append(id)
	var moved: int = placed[1].size() + placed[2].size() + placed[3].size()
	return [bad.is_empty(), bad, moved]


## Every caption as placed: [each nearer its own end than any other's
## and within one step of it, the ones that aren't].
func _captions_own(tree: Node2D) -> Array:
	var placed: Array = tree._place_labels()
	var ends := {}
	for entry in tree._laid:
		if entry[1].growth >= 1.0:
			ends[entry[2].id] = tree._label_end(entry)
	var bad := []
	for entry in tree._laid:
		var id: String = entry[2].id
		if entry[1].growth < 1.0 or placed[0].has(id):
			continue
		var r: Rect2 = tree._label(entry, placed[2].has(id)).rect
		var off: Vector2 = placed[1].get(id, Vector2.ZERO)
		r.position += off
		if not TREE._own_nearest(r, id, ends) or absf(off.y) > r.size.y * TREE.NUDGES + 0.5:
			bad.append(id)
	return [bad.is_empty(), bad]


func _settle(tree: Node2D, n: int) -> void:
	for i in n:
		tree._sync(0.1)


func _count_buds(tree: Node2D) -> int:
	var n := 0
	for id in tree._branches:
		if tree._bud(Rally.apps[id]):
			n += 1
	return n


func _all(ids: Array, f: Callable) -> bool:
	for id in ids:
		if not f.call(id):
			return false
	return true


func _count(f: Callable) -> int:
	var n := 0
	for id in Rally.apps:
		if f.call(Rally.apps[id]):
			n += 1
	return n


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failed += 1
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


## YGG-68: the tree changes smoothly. Branches grow, then show; leave by
## fading, then drawing back; glide to new slots; cross-fade their states;
## and a roster blip doesn't remove one.
func _transitions(tree: Node2D) -> void:
	Rally.stop()
	Rally.apps.clear()
	tree.set_source(Workspace, false)
	Rally.use_synthetic("calm")
	tree.set_source(Rally, true)
	var mk := func(names: Array) -> Dictionary:
		var teams := []
		for n in names:
			teams.append({"name": n, "story": "YGG-1", "claim_since_ms": 1, "running": false,
				"session": {"count": 1, "working": 1, "names": [n]}})
		return {"kind": "state", "interval": 30, "service": {"up": true}, "marshal": {"up": true}, "teams": teams}
	for i in 2:
		Rally.ingest(mk.call(["ash-owl", "birch-elk", "cedar-fox"]))
	for i in 120:
		tree._sync(0.1)
		tree._lay_out()
	_check("settled: nothing glides, the captions are placed", not tree._gliding() and not tree._place_due)
	var sig: Array = tree._signature.duplicate(true)
	tree._sync(0.1)
	tree._lay_out()
	_check("at rest the crown isn't redrawn", tree._signature == sig and not tree._place_due)

	# A blip: one read leaves cedar-fox out. It holds; a second withers it.
	Rally.ingest(mk.call(["ash-owl", "birch-elk"]))
	_check("one read without a team holds it", Rally.apps["cedar-fox"].alive)
	Rally.ingest(mk.call(["ash-owl", "birch-elk", "cedar-fox"]))
	Rally.ingest(mk.call(["ash-owl", "birch-elk"]))
	_check("and the count starts again once it's back", Rally.apps["cedar-fox"].alive)

	# Arriving: dell-gnu grows, then its bud and caption fade in; the
	# others glide to their new slots, easing, never past them.
	var placed_before: Array = tree._placed.duplicate(true)
	var ash = tree._branches["ash-owl"]
	var az0: float = ash.az
	Rally.ingest(mk.call(["ash-owl", "birch-elk", "cedar-fox", "dell-gnu"]))
	var dell = null
	var steps := []
	var shown_while_growing := false
	var placed_mid_glide := false
	for i in 40:
		tree._sync(1.0 / 30.0)
		tree._lay_out()
		dell = tree._branches.get("dell-gnu")
		if dell != null and dell.growth < 1.0 and dell.show > 0.0:
			shown_while_growing = true
		if tree._gliding() and tree._placed != placed_before:
			placed_mid_glide = true
		steps.append(ash.az)
	var target: float = ash.az_target
	var moves := []
	for i in range(1, steps.size()):
		moves.append(absf(angle_difference(steps[i - 1], steps[i])))
	var past := false
	for a in steps:
		if signf(angle_difference(a, target)) != signf(angle_difference(az0, target)) and absf(angle_difference(a, target)) > 0.001:
			past = true
	_check("a re-fan glides: no frame jumps (max %.4f rad)" % [moves.max()], moves.max() < 0.05 and absf(angle_difference(az0, target)) > 0.05)
	_check("easing in: the first step is the smallest of the first ten", moves[0] < moves.slice(1, 10).max())
	_check("and never past the slot", not past)
	_check("the newcomer grows before it shows its bud and caption", dell != null and not shown_while_growing)
	_check("captions aren't re-placed mid-glide", not placed_mid_glide)
	_settle(tree, 40)
	tree._lay_out()
	_check("then all settles: the newcomer shown, nothing gliding", dell.show == 1.0 and dell.cap_k == 1.0 and not tree._gliding())

	# A state change cross-fades: dell-gnu's claim ends, it goes IDLE.
	var line: Dictionary = mk.call(["ash-owl", "birch-elk", "cedar-fox", "dell-gnu"])
	line["teams"][3].erase("story")
	line["teams"][3]["claim_since_ms"] = 0
	Rally.ingest(line)
	tree._sync(0.3)
	_check("the second line cross-fades, old out as new in (%s → %s, %.2f)" % [dell.sub_old, dell.sub_now, dell.sub_mix],
		dell.sub_old.begins_with("YGG-1") and dell.sub_now == "IDLE" and dell.sub_mix > 0.0 and dell.sub_mix < 1.0)
	_check("and the bud fades, not off at once (%.2f)" % [dell.bud_k], dell.bud_k > 0.0 and dell.bud_k < 1.0)
	_settle(tree, 20)
	_check("then rests", dell.sub_mix == 1.0 and dell.bud_k == 0.0)

	# Leaving for good (the rally closes): caption and bud fade first,
	# then the stem draws back into the trunk, then it's gone.
	var close: Dictionary = mk.call([])
	close["rally"] = {"open": false}
	Rally.ingest(close)
	var b = tree._branches["ash-owl"]
	var retract_first := false
	var shrank := false
	var last_g := 1.0
	for i in 200:
		tree._sync(1.0 / 30.0)
		if not tree._branches.has("ash-owl"):
			break
		if b.growth < 1.0 and b.show > 0.0:
			retract_first = true
		if b.growth < last_g:
			shrank = true
		last_g = b.growth
	_check("leaving: the caption fades before the stem draws back", not retract_first)
	_check("the stem draws back into the trunk, then the branch is gone", shrank and not tree._branches.has("ash-owl"))
	Rally.stop()


## YGG-66: the sap. Pulses by activity, light by CPU, still when idle; a
## stuck claim's bud cools unless its CPU holds it warm; the trunk sums.
func _sap(tree: Node2D) -> void:
	Rally.stop()
	Rally.apps.clear()
	tree.set_source(Workspace, false)
	var src := Rally.use_synthetic("effort")
	tree.set_source(Rally, true)
	src.seek(5.0)
	for i in 120:
		tree._sync(0.1)
		tree._lay_out()
	var br: Dictionary = tree._branches
	var hard = br.get("deft-pelican")
	var steady = br.get("steely-ridge")
	var busy = br.get("balmy-earwig")
	var stuck = br.get("vibrant-gull")
	var idle = br.get("idle-ibis")
	_check("every effort team has a branch", hard and steady and busy and stuck and idle)
	if not (hard and steady and busy and stuck and idle):
		return
	_check("pulse rate follows activity (%.2f > %.2f > %.2f)" % [hard.rate, busy.rate, steady.rate],
		hard.rate > busy.rate and busy.rate > steady.rate and steady.rate > 0.0)
	_check("light follows CPU (%.2f > %.2f > %.2f)" % [hard.glow, steady.glow, busy.glow],
		hard.glow > steady.glow and steady.glow > busy.glow and busy.glow >= tree.SAP_FLOOR * 0.95)
	_check("an idle team is still (%.3f, %.3f)" % [idle.glow, idle.rate], idle.glow < 0.01 and idle.rate < 0.01)
	_check("a claim with no activity for 24 min cools (%.2f)" % [stuck.cool], stuck.cool > 0.85)
	_check("one working doesn't (%.2f)" % [hard.cool], hard.cool == 0.0)
	_check("a team without a claim never cools", idle.cool == 0.0)
	var team = Rally.apps["vibrant-gull"]
	var was: float = team.stuck_since
	team.stuck_since = 0.0
	_check("only the helper's stuck_since cools a bud (CPU held, or unknown)", tree._cool_of(team) == 0.0)
	team.stuck_since = was
	_check("the trunk carries the crew's sum, lit and pulsing (%.2f, %.2f)" % [tree._trunk_glow, tree._trunk_rate],
		tree._trunk.visible and tree._trunk_glow > tree.SAP_FLOOR and tree._trunk_rate > hard.rate)
	var s0: float = hard.sap
	tree._sync(0.5)
	_check("its pulses move root to tip", not is_equal_approx(hard.sap, s0))
	Rally.stop()
