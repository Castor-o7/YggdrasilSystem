extends VBoxContainer
## The first instrument: the time, large, and the date under it. Alive
## enough to prove the block is not a picture.
##
## In rally mode an inner line says how the link stands (04-journey, "The
## first 10 seconds"; YGG-17):
##   RALLY · LINKING        the feed started and the service not read yet
##   RALLY 0xC · T+02:41    read: the open rally's number (the first word of
##                          its name), hours:minutes since it opened,
##                          whole days from 100 hours
##   RALLY · NONE OPEN      read, and no rally open
##   RALLY · NO LINK        the service down or out of reach
## A scripted rally says SIM after it, so it's never taken for the live one.
## Out of rally mode the line is gone. It reads Rally's memory, never the
## network, on the clock's own tick.

@onready var time_label: Label = $Time
@onready var date_label: Label = $Date
var link_label: Label

const DAYS := ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
const MONTHS := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]


func _ready() -> void:
	var light := Palette.color("light")
	time_label.add_theme_color_override("font_color", light)
	time_label.add_theme_font_override("font", Palette.DISPLAY)
	time_label.add_theme_font_size_override("font_size", 30)
	date_label.add_theme_color_override("font_color", Palette.dim(light, 0.6))
	date_label.add_theme_font_size_override("font_size", 9)
	link_label = Label.new()
	link_label.name = "Link"
	link_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	link_label.add_theme_font_size_override("font_size", 9)
	add_child(link_label)
	_tick()


func _process(_dt: float) -> void:
	_tick()


func _tick() -> void:
	var d := Time.get_datetime_dict_from_system()
	time_label.text = "%02d:%02d" % [d.hour, d.minute]
	date_label.text = "%s  %s %02d" % [DAYS[d.weekday], MONTHS[d.month - 1], d.day]
	var link := link_state(Rally)
	link_label.visible = link != ""
	if link == "":
		return
	var text := link_line(Rally, Time.get_unix_time_from_system())
	if text != link_label.text:
		link_label.text = text
		var light := Palette.color("light")
		link_label.add_theme_color_override("font_color", {
			"linking": Palette.dim(light, 0.4), "linked": Palette.dim(light, 0.7),
			"no_link": Palette.dim(Palette.color("caution"), 0.8)}[link])


## The rally's number: the first word of its name ("0xC Yggdrasil: the
## rally bridge" is 0xC), cut to 6 so the line keeps to the disc.
static func rally_number(name: String) -> String:
	var words := name.strip_edges().split(" ", false)
	return words[0].left(6) if not words.is_empty() else "?"


## "" out of rally mode, else linking, linked or no_link.
static func link_state(r: Node) -> String:
	if r.source() == null:
		return ""
	if r.up("service"):
		return "linked"
	if r.reason("service") == "not read yet":
		return "linking"
	return "no_link"


## The inner line for `link_state`, at the wall time `now` (seconds).
static func link_line(r: Node, now: float) -> String:
	var line := ""
	match link_state(r):
		"":
			return ""
		"linking":
			line = "RALLY · LINKING"
		"no_link":
			line = "RALLY · NO LINK"
		"linked":
			var rally: Dictionary = r.state.get("rally", {})
			if not rally.get("open", false):
				line = "RALLY · NONE OPEN"
			else:
				var mins := maxi(0, int((now * 1000.0 - float(rally.get("opened_at_ms", now * 1000.0))) / 60000.0))
				var since := "%02d:%02d" % [mins / 60, mins % 60] if mins < 100 * 60 else "%dd" % (mins / 1440)
				line = "RALLY %s · T+%s" % [rally_number(str(rally.get("name", ""))), since]
	if r.source().is_synthetic():
		line += " · SIM"
	return line
