@abstract
class_name RallySource
extends Node
## The contract every source of the rally feed honours: the yggrally helper
## (YGG-3) and the synthetic scenarios (SyntheticRallySource). Each emits the
## helper's JSON lines already parsed, one Dictionary per line, in the shape
## SPEC.md "The rally feed" gives. The Rally autoload sees only this.

## One line of the feed: {"t", "kind": "state" | "records" | "events", ...}.
signal line(d: Dictionary)
## The source itself is gone (a helper missing or exited), not the service.
signal failed(reason: String)


@abstract func start() -> void


@abstract func stop() -> void


## "synthetic/<scenario>" or "yggrally". What the help card shows.
@abstract func source_name() -> String


## Whether this source plays a script (Rally then names itself "scripted").
func is_synthetic() -> bool:
	return false


## Rally is done with this source. One that must wind down first (a
## helper's reader thread) overrides this and frees itself later.
func retire() -> void:
	stop()
	queue_free()
