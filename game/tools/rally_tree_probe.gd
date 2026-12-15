extends Node
## The tree in rally mode (YGG-10): a bud is an open claim, the sap runs
## only while a job does, a stall dims, a parked team stays a ghost until
## the close. Its labels (YGG-12): a second line, and ghosts' names giving
## way to live ones. Plays the synthetic scenarios (rally/rally_synthetic.gd) and
## steps the tree by hand. Prints each check and exits 1 on any failure.
## Run: godot --headless --path game res://tools/rally_tree_probe.tscn

const TREE := preload("res://scenes/void/tree.gd")
const BEAD := 0.08   # bough.gdshader: no sap below this heat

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
	tree._lay_out()
	var yielded: Dictionary = tree._yielded_labels()
	_check("a ghost's name gives way to a live one it would sit on", yielded.has("sleek-moth"))
	_check("no live team's name gives way", _all(["deft-pelican", "steely-ridge", "vibrant-gull", "balmy-earwig"], func(id): return not yielded.has(id)))

	# caution, 30 s in: vibrant-gull has dropped its claim and stalled.
	src = _play(tree, "caution", 30.0)
	apps = Rally.apps
	_check("a stalled team dims", tree._dim(apps["vibrant-gull"]))
	_check("having dropped its claim, it has no bud", not tree._bud(apps["vibrant-gull"]))
	_check("a stall's line gives its reason", tree._subline(apps["vibrant-gull"]).begins_with("MISSED CHECK IN"))
	_check("the others neither dim nor lose their buds", _all(["deft-pelican", "steely-ridge", "balmy-earwig"], func(id): return tree._bud(apps[id]) and not tree._dim(apps[id])))

	# A stalled claim (D3): the bud stays, its halo goes still on the cores.
	var gull = apps["deft-pelican"]
	gull.stall = "missed_check_in"
	_check("a stalled claim keeps its bud and dims", tree._bud(gull) and tree._dim(gull))
	gull.stall = ""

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
	_check("a team with no claim says so", tree._subline(idle) == "NO CLAIM")
	idle.resting = true
	_check("a resting team says so", tree._subline(idle) == "RESTING")
	Rally.stop()
	_check("spans read as minutes, then hours", tree._span(7 * 60) == "7M" and tree._span(125 * 60 + 30) == "2H 05M")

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


func _settle(tree: Node2D, n: int) -> void:
	for i in n:
		tree._sync(0.1)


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
