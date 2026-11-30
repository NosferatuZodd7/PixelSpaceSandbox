extends TestCase
## Pixel effects: every frame is made of palette colours only (light
## included, and the originals recoloured along a ramp), the same arguments
## always draw the same frame, each effect ends, and each one has the shape
## of its story (a blast flashes first and spreads; a vanishing gathers in,
## holds, then pops).

const SIZE: float = 40.0


func _frame(name: StringName, share: float, seed_value: int = 7) -> Dictionary:
	return PixelEffects.frame(name, SIZE, share * PixelEffects.duration(name), seed_value)


## How far the frame's pixels reach from the centre, on average.
static func _spread(frame: Dictionary) -> float:
	var points: PackedVector2Array = frame["points"]
	if points.is_empty():
		return 0.0
	var total: float = 0.0
	for point: Vector2 in points:
		total += point.length()
	return total / points.size()


func test_every_effect_draws_in_the_palette_only() -> void:
	for name: StringName in PixelEffects.names():
		for share: float in [0.0, 0.1, 0.3, 0.5, 0.8, 0.99]:
			var frame: Dictionary = _frame(name, share)
			for color: StringName in frame["colors"]:
				assert_true(Palette.has(color), "%s at %.2f: %s is a palette colour" % [name, share, color])
			for disc: Dictionary in frame["discs"]:
				assert_true(Palette.has(disc["color"]), "%s at %.2f: disc colour %s" % [name, share, disc["color"]])
				assert_true(float(disc["density_inner"]) <= 1.0 and float(disc["density_outer"]) >= 0.0, "densities, not transparency")
			for glow: Dictionary in frame["glows"]:
				assert_true(Palette.has(glow["color"]), "%s at %.2f: glow colour %s" % [name, share, glow["color"]])
				assert_true(float(glow["intensity"]) >= 0.0 and float(glow["intensity"]) <= 1.0, "%s: light between none and full" % name)
			for sprite: Dictionary in frame["sprites"]:
				assert_false(str(sprite["ramp"]).is_empty(), "%s: an original is recoloured along a ramp" % name)
				for color: Variant in PixelEffects.ramp(sprite["ramp"]):
					assert_true(Palette.has(StringName(color)), "%s: ramp colour %s" % [name, color])
			assert_eq((frame["halos"] as PackedFloat32Array).size(), (frame["points"] as PackedVector2Array).size(), "%s: a halo value per pixel" % name)


func test_frames_are_the_same_for_the_same_arguments() -> void:
	for name: StringName in PixelEffects.names():
		assert_eq(_frame(name, 0.37), _frame(name, 0.37), "%s draws the same frame twice" % name)
		assert_ne(_frame(name, 0.37, 1), _frame(name, 0.37, 2), "%s differs with another seed" % name)


func test_every_effect_ends_and_stays_near_its_size() -> void:
	for name: StringName in PixelEffects.names():
		var after: Dictionary = PixelEffects.frame(name, SIZE, PixelEffects.duration(name) + 0.01, 7)
		for key: String in ["points", "discs", "glows", "sprites"]:
			assert_true(after[key].is_empty(), "%s is over (%s)" % [name, key])
		for share: float in [0.05, 0.25, 0.5, 0.75]:
			for point: Vector2 in _frame(name, share)["points"]:
				assert_true(point.length() <= SIZE * 1.25, "%s at %.2f: %s stays near the effect" % [name, share, point])


## A blast: the flash comes first, white; then it spreads out; embers stay
## after the rest is gone.
func test_a_blast_flashes_then_spreads_then_smoulders() -> void:
	var first: Dictionary = _frame(&"merge", 0.0)
	var white: bool = false
	for disc: Dictionary in first["discs"]:
		white = white or disc["color"] == &"white"
	assert_true(white, "a white flash at once")
	assert_false((first["glows"] as Array).is_empty(), "with light round it")
	var shining: bool = false
	for halo: float in _frame(&"merge", 0.1)["halos"]:
		shining = shining or halo > 0.0
	assert_true(shining, "sparks shed light")
	assert_true(_spread(_frame(&"merge", 0.25)) > _spread(_frame(&"merge", 0.05)), "sparks fly out")
	var late: Dictionary = _frame(&"merge", 0.8)
	assert_true((late["discs"] as Array).is_empty(), "the flash, core and rings are gone late")
	assert_false((late["points"] as PackedVector2Array).is_empty(), "embers linger")


## A vanishing: streaks rush in, it holds as a point, then pops out.
func test_a_vanishing_gathers_holds_and_pops() -> void:
	assert_true(_spread(_frame(&"vanish", 0.35)) < _spread(_frame(&"vanish", 0.05)), "streaks rush in")
	var held: Dictionary = _frame(&"vanish", 0.55)
	assert_true((held["points"] as PackedVector2Array).is_empty(), "a beat of stillness")
	assert_eq((held["discs"] as Array).size(), 1, "just the point")
	var popped: float = 0.0
	for disc: Dictionary in _frame(&"vanish", 0.8)["discs"]:
		popped = maxf(popped, float(disc["outer"]))
	assert_true(popped > SIZE * 0.5, "then a ring pops out (%.1f px)" % popped)


## The originals the recipes play: each sheet is there with its licence and
## notice, plays from its first frame to its last, and only the big events
## use them (a star meeting a star, a star taken away, a supernova).
func test_originals_play_whole_and_keep_their_licence() -> void:
	var played: Array[StringName] = []
	for name: StringName in PixelEffects.names():
		var first: Array = _frame(name, 0.0)["sprites"]
		if first.is_empty():
			continue
		played.append(name)
		var sheet: String = first[0]["sheet"]
		var facts: Dictionary = PixelEffects.sheet(sheet)
		assert_true(int(facts.get("frames", 0)) > 0, "%s: sheet %s is there" % [name, sheet])
		for file: String in ["LICENSE.txt", "NOTICE.txt"]:
			assert_true(FileAccess.file_exists("res://assets/vfx/%s/%s" % [sheet, file]), "%s keeps its %s" % [sheet, file])
		assert_true(ResourceLoader.exists(facts["image"]), "%s: the image is imported" % sheet)
		assert_eq(int(first[0]["frame"]), 0, "%s starts at the first frame" % name)
		var last: int = -1
		for step: int in 200:
			for sprite: Dictionary in _frame(name, step / 200.0)["sprites"]:
				last = maxi(last, int(sprite["frame"]))
		assert_eq(last, int(facts["frames"]) - 1, "%s plays to the last frame" % name)
	assert_eq(played.size(), 3, "three effects play originals")
	for name: StringName in [&"star_collision", &"vanish_star", &"supernova"]:
		assert_true(played.has(name), "%s plays one" % name)
