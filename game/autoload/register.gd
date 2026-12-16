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

signal changed

enum { CALM, CAUTION, CRITICAL }

## When the shown item clears, the next steps up after this long, so the
## band never flickers between two items. A higher level does not wait.
const HOLD := 2.0

## key -> {level, what, why, since (unix s), owner}
var _items: Dictionary = {}
var _shown := ""         # key of the item on the band, "" for none
var _hold := 0.0         # seconds left before the next item may step up
var _level := CALM
var refused := 0         # proposals refused for want of a reason (for probes)


## Propose (or update) an item. `owner` is the title of the instrument at
## fault (its frame warms), "" for none. `since` is unix seconds, 0 for now
## (an update keeps the first since). Returns false if refused.
func propose(key: String, level: int, what: String, why: String, owner := "", since := 0.0) -> bool:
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
	}
	if item == old:
		return true
	_items[key] = item
	_settle()
	return true


func clear(key: String) -> void:
	if not _items.has(key):
		return
	_items.erase(key)
	if key == _shown:
		_shown = ""
		_hold = HOLD
	_settle()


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


## How many wait behind the shown one: the band's "+n".
func waiting() -> int:
	return maxi(0, _items.size() - (1 if _shown != "" else 0))


## The level the instrument titled `owner` is at fault at: CALM if none.
func fault(owner: String) -> int:
	var worst := CALM
	for item in _items.values():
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
	for key in _items:
		if best == "" or _better(_items[key], _items[best]):
			best = key
	var was_level := _level
	_level = CALM if best == "" else int(_items[best]["level"])
	var was_shown := _shown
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
