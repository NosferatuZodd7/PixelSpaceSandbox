extends SceneTree
## Draws every pixel effect (data/effects.json) as a sheet of frames, for
## reviewing them: one row per effect, one column per moment.
## Needs a real renderer (not --headless):
##
##   godot --path . --script res://tools/effects_sheet.gd -- --out=effects.png [--radius=10] [--only=merge,vanish] [--columns=12] [--scale=2]
##
## --radius is the drawn body's radius (pixels): each effect takes the size
## the game would give it.

const CELL_MARGIN: float = 1.3


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = {}
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "on"
	var radius: float = float(args.get("radius", "10"))
	var columns: int = int(args.get("columns", "12"))
	var scale_by: int = int(args.get("scale", "2"))
	var names: Array[StringName] = PixelEffects.names()
	if args.has("only"):
		names.assign(Array(str(args["only"]).split(",")).map(func(n: String) -> StringName: return StringName(n)))
	var biggest: float = 0.0
	for name: StringName in names:
		biggest = maxf(biggest, PixelEffects.size_for(name, radius))
	var cell: int = int(ceilf(biggest * 2.0 * CELL_MARGIN))
	root.size = Vector2i(cell, cell)
	var background: ColorRect = ColorRect.new()
	background.color = Palette.color(&"space_deep")
	background.size = Vector2(cell, cell)
	root.add_child(background)
	var sheet: Image = Image.create_empty(cell * columns, cell * names.size(), false, Image.FORMAT_RGBA8)
	for row: int in names.size():
		var layer: EffectLayer = EffectLayer.new()
		layer.frozen = true
		root.add_child(layer)
		layer.play(names[row], PixelEffects.size_for(names[row], radius), 7, func() -> Vector2: return Vector2(cell, cell) * 0.5)
		for column: int in columns:
			layer.set_age(PixelEffects.duration(names[row]) * column / float(columns))
			await RenderingServer.frame_post_draw
			await process_frame
			await RenderingServer.frame_post_draw
			var shot: Image = root.get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(shot, Rect2i(0, 0, cell, cell), Vector2i(column * cell, row * cell))
		layer.queue_free()
	sheet.resize(sheet.get_width() * scale_by, sheet.get_height() * scale_by, Image.INTERPOLATE_NEAREST)
	sheet.save_png(str(args.get("out", "effects.png")))
	print("saved %s: %s" % [args.get("out", "effects.png"), ", ".join(names)])
	quit()
