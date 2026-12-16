extends Node
## "Register": calm, caution or critical, and the one thing asking for
## attention (YGG-4; docs/rally-bridge/03-instruments.md (d), the roadmap's
## D1). Instruments *propose* what they want said; the register shows one
## at a time: the highest level, then the oldest. The rest wait, shown only
## as a count.
##
## House rule, enforced here: anything held, waiting or blocked says so with
## its reason. A proposal without a `why` is refused and logged.
##
## Eva's ledger device is the caution band (hull/band.gd); critical reddens
## every frame toward alarm (Palette.mood) and is the only state that blinks.
##
## Every item can be dismissed (YGG-62): hidden until its content changes
## (level, what, why, or its tag: the operator's urgent seqs), then it
## returns. Dismissed items are out of the band, the count and the level;
## a dismissed critical still leaves a faint mark (dismissed_critical()),
## so the ship never looks falsely calm. Dismissals are kept by content in
## user data when `persist` is on (the cockpit; never a probe).

signal changed

enum { CALM, CAUTION, CRITICAL }

## When the shown item clears, the next steps up after this long, so the
## band never flickers between two items. A higher level does not wait.
const HOLD := 2.0

## key -> {level, what, why, since (unix s), owner, tag}
var _items: Dictionary = {}
## Dismissed content: fingerprint -> unix s it was dismissed.
var _dismissed: Dictionary = {}
## Keep dismissals in user data (main.gd turns it on for the cockpit).
var persist := false:
	set(v):
		persist = v
		if persist:
			_load_dismissed()
## Where they're kept: a probe points it elsewhere before turning persist on.
var dismissed_file := "user://register_dismissed.json"
const DISMISSED_KEPT := 200
var _shown := ""         # key of the item on the band, "" for none
var _hold := 0.0         # seconds left before the next item may step up
var _level := CALM
var refused := 0         # proposals refused for want of a reason (for probes)


## Propose (or update) an item. `owner` is the title of the instrument at
## fault (its frame warms), "" for none. `since` is unix seconds, 0 for now
## (an update keeps the first since). Returns false if refused.
func propose(key: String, level: int, what: String, why: String, owner := "", since := 0.0, tag := "") -> bool:
	if why.strip_edges().is_empty() or what.strip_edges().is_empty():
		refused += 1
		push_warning("Register: refused '%s': a proposal says what and why" % key)
		return false
	if level <= CALM:
		clear(key)
		return true
	var old: Dictionary = _items.get(key, {})
	var item := {
		"level": clampi(level, CAUTION, CRITICAL),
		"what": what.strip_edges(), "why": why.strip_edges(), "owner": owner,
		"since": since if since > 0.0 else float(old.get("since", Time.get_unix_time_from_system())),
		"tag": tag,
	}
	if item == old:
		return true
	# Changed content: its old dismissals no longer apply, even if it changes
	# back. (A first proposal, as after a restart, keeps those from the file.)
	if not old.is_empty() and fingerprint(key, old) != fingerprint(key, item):
		_forget(key)
	_items[key] = item
	_settle()
	return true


func clear(key: String) -> void:
	if not _items.has(key):
		return
	_items.erase(key)
	_forget(key)
	if key == _shown:
		_shown = ""
		_hold = HOLD
	_settle()


## An item that went away forgets its dismissals: when the same fault comes
## back another day, it shows (YGG-62).
func _forget(key: String) -> void:
	var gone := false
	for f in _dismissed.keys():
		if str(f).begins_with(key + "|"):
			_dismissed.erase(f)
			gone = true
	if gone:
		_save_dismissed()


func clear_all() -> void:
	_items.clear()
	_shown = ""
	_hold = 0.0
	_settle()


## The overall level: the highest of every item, shown or waiting. The
## mood follows it at once; only the band's text waits on the hold.
func level() -> int:
	return _level


## The item on the band ({} for none), with its key.
func shown() -> Dictionary:
	if _shown == "":
		return {}
	var d: Dictionary = _items[_shown].duplicate()
	d["key"] = _shown
	return d


## How many wait behind the shown one: the band's "+n" (dismissed ones aside).
func waiting() -> int:
	return maxi(0, _live().size() - (1 if _shown != "" else 0))


# --- Dismissal (YGG-62) ------------------------------------------------------------

## What an item says, for dismissal: a change to any of it brings it back.
static func fingerprint(key: String, item: Dictionary) -> String:
	return "%s|%d|%s|%s|%s" % [key, int(item["level"]), item["what"], item["why"], item.get("tag", "")]


func is_dismissed(key: String) -> bool:
	return _items.has(key) and _dismissed.has(fingerprint(key, _items[key]))


## Hide the item under `key` until it changes. Returns false if no such item.
func dismiss(key: String) -> bool:
	if not _items.has(key):
		return false
	_dismissed[fingerprint(key, _items[key])] = Time.get_unix_time_from_system()
	if _dismissed.size() > DISMISSED_KEPT:
		var keys := _dismissed.keys()
		keys.sort_custom(func(a, b): return _dismissed[a] < _dismissed[b])
		for k in keys.slice(0, _dismissed.size() - DISMISSED_KEPT):
			_dismissed.erase(k)
	_save_dismissed()
	if key == _shown:
		_shown = ""
	_settle()
	return true


## A critical item is dismissed and still standing: the band's faint mark.
func dismissed_critical() -> bool:
	for key in _items:
		if int(_items[key]["level"]) == CRITICAL and is_dismissed(key):
			return true
	return false


## The items not dismissed.
func _live() -> Array:
	var out := []
	for key in _items:
		if not is_dismissed(key):
			out.append(key)
	return out


func _load_dismissed() -> void:
	var text := FileAccess.get_file_as_string(dismissed_file)
	var d = JSON.parse_string(text) if text != "" else null
	if d is Dictionary:
		_dismissed = d
		_settle()


func _save_dismissed() -> void:
	if not persist:
		return
	var f := FileAccess.open(dismissed_file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_dismissed))


## The level the instrument titled `owner` is at fault at: CALM if none
## (its dismissed items aside).
func fault(owner: String) -> int:
	var worst := CALM
	for key in _live():
		var item: Dictionary = _items[key]
		if item["owner"] == owner and owner != "":
			worst = maxi(worst, item["level"])
	return worst


## The band's one line: WHAT · WHY · SINCE.
func line(item: Dictionary) -> String:
	if item.is_empty():
		return ""
	return ("%s · %s · since %s" % [item["what"], item["why"], since_words(float(item["since"]))]).to_upper()


const MONTHS := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

## SINCE as the band says it: HH:MM today, else the date first, DEC 15 13:31
## (YGG-50: an item from yesterday must not read as today's). `now` is for
## probes; 0 means the clock.
static func since_words(since: float, now := 0.0) -> String:
	var off := _utc_offset()
	var t := Time.get_datetime_dict_from_unix_time(int(since) + off)
	var n := Time.get_datetime_dict_from_unix_time(int(now if now > 0.0 else Time.get_unix_time_from_system()) + off)
	var hm := "%02d:%02d" % [t["hour"], t["minute"]]
	if t["year"] == n["year"] and t["month"] == n["month"] and t["day"] == n["day"]:
		return hm
	return "%s %d %s" % [MONTHS[int(t["month"]) - 1], t["day"], hm]


func _process(dt: float) -> void:
	if _hold > 0.0:
		_hold -= dt
		if _hold <= 0.0:
			_settle()


## Pick what the band shows. The shown item stays while it lasts unless a
## higher level arrives; when it clears, the best next one waits out HOLD.
func _settle() -> void:
	var best := ""
	for key in _live():
		if best == "" or _better(_items[key], _items[best]):
			best = key
	var was_level := _level
	_level = CALM if best == "" else int(_items[best]["level"])
	var was_shown := _shown
	if _shown != "" and is_dismissed(_shown):
		_shown = ""
	if best == "":
		_shown = ""
	elif _shown == "" and _hold <= 0.0:
		_shown = best
	elif _shown != "" and int(_items[best]["level"]) > int(_items[_shown]["level"]):
		_shown = best   # a higher level never waits
		_hold = 0.0
	elif _shown == "" and int(_items[best]["level"]) == CRITICAL:
		_shown = best
		_hold = 0.0
	changed.emit()
	if was_level != _level or was_shown != _shown:
		Palette.set_mood(1.0 if _level == CRITICAL else 0.0)


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if a["level"] != b["level"]:
		return a["level"] > b["level"]
	return a["since"] < b["since"]


static func _utc_offset() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60
