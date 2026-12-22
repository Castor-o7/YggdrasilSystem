extends Node
## The watchman's and lamplighter's discs on the live helper (read-only),
## photographed off-display into $OUT as watchman.png and lamplighter.png
## (YGG-91: before and after the cores lost their numerals).
##   OUT=dir godot --path game res://tools/cores_shot.tscn

func _ready() -> void:
	OS.low_processor_usage_mode = false
	var main: Node = load("res://scenes/main.tscn").instantiate()
	main.persist = false
	add_child(main)
	await get_tree().process_frame
	Rally.use_helper()
	var waited := 0.0
	while not (Rally.state.has("waiting") and Rally.state.has("lamplighter")) and waited < 60.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	await get_tree().create_timer(3.0).timeout   # the fade in
	var out := OS.get_environment("OUT")
	var img := get_viewport().get_texture().get_image()
	for c in main.get_node("Hull").get_children():
		if c is SigilBlock and c.title in ["watchman", "lamplighter"]:
			var r: Rect2 = c.get_global_rect().grow(8.0)
			r.size.y += SigilBlock.CAPTION_DEPTH
			var crop := Rect2i(r).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			img.get_region(crop).save_png(out.path_join("%s.png" % c.title))
			print("cores_shot: %s at %s" % [c.title, crop])
	get_tree().quit()
