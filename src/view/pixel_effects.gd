class_name PixelEffects
extends RefCounted
## Procedural pixel effects in the game's palette, from layered recipes in
## data/effects.json: a flash, a core, rings and tilted rings, sparks, embers,
## inward streaks and twinkles, each with its own time span, easing and
## colour ramp, built the way hand-made pixel VFX are (anticipation, impact,
## recovery). Solid shapes fade by thinning out; light (glows, halos round
## sparks) adds up on screen, so where it piles up it burns towards white.
## A recipe can also play an original sheet (assets/vfx/) recoloured along a
## ramp, and continue it with its own layers.
##
## A frame is a pure function of the effect, its size (pixels), its age
## (seconds) and a seed: {"discs": filled circles and rings for the
## dither_ring shader, "glows": soft light, "sprites": sheet frames,
## "points": pixels around the centre, "colors": their palette ids,
## "halos": how much light each pixel sheds round itself (0 none)}.

const PATH: String = "res://data/effects.json"
const SHEETS: String = "res://assets/vfx/%s/%s.%s"

static var _data: Dictionary = {}
static var _sheets: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {"ramps": {}, "effects": {}}
	return _data


static func names() -> Array[StringName]:
	var list: Array[StringName] = []
	for key: String in (data()["effects"] as Dictionary).keys():
		list.append(StringName(key))
	return list


static func duration(name: StringName) -> float:
	return float(_recipe(name).get("duration", 1.0))


## How many pixels across the effect is for a body drawn this big.
static func size_for(name: StringName, body_radius: float) -> float:
	var rule: Array = _recipe(name).get("size", [4.0, 16.0, 64.0])
	return clampf(body_radius * float(rule[0]), float(rule[1]), float(rule[2]))


## Whether the effect shakes the screen.
static func shakes(name: StringName) -> bool:
	return bool(_recipe(name).get("shake", false))


## An original sheet's facts (frames, fps, frameSize, pivot) and its
## "image" path; empty if there is no such sheet.
static func sheet(name: String) -> Dictionary:
	if not _sheets.has(name):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SHEETS % [name, name, "json"]))
		var facts: Dictionary = parsed if parsed is Dictionary else {}
		if not facts.is_empty():
			facts["image"] = SHEETS % [name, name, "png"]
		_sheets[name] = facts
	return _sheets[name]


## A ramp's palette ids, hottest first.
static func ramp(name: String) -> Array:
	return (data()["ramps"] as Dictionary).get(name, ["white"])


static func frame(name: StringName, size: float, age: float, seed_value: int) -> Dictionary:
	var recipe: Dictionary = _recipe(name)
	var fps: float = float(recipe.get("fps", 30))
	var length: float = float(recipe.get("duration", 1.0))
	# Pixel animation steps from frame to frame.
	var t: float = floorf(age * fps) / fps / length
	var out: Dictionary = {
		"discs": [] as Array[Dictionary], "glows": [] as Array[Dictionary], "sprites": [] as Array[Dictionary],
		"points": PackedVector2Array(), "colors": [] as Array[StringName], "halos": PackedFloat32Array(),
	}
	if t < 0.0 or t > 1.0:
		return out
	var layers: Array = recipe.get("layers", [])
	for k: int in layers.size():
		var layer: Dictionary = layers[k]
		var from: float = float(layer.get("from", 0.0))
		var to: float = float(layer.get("to", 1.0))
		if t < from or t > to:
			continue
		var p: float = (t - from) / maxf(to - from, 1e-6)
		var random: RandomNumberGenerator = RandomNumberGenerator.new()
		random.seed = hash([seed_value, k])
		var step: int = int(age * fps)
		var before: int = (out["points"] as PackedVector2Array).size()
		match str(layer.get("kind", "")):
			"disc", "ring", "ellipse":
				out["discs"].append(_disc(layer, p, size, random))
			"glow":
				out["glows"].append(_glow(layer, p, size, random))
			"sprite":
				var facts: Dictionary = sheet(str(layer.get("sheet", "")))
				if not facts.is_empty():
					var frames: int = int(facts["frames"])
					out["sprites"].append({"sheet": str(layer["sheet"]), "frame": clampi(int(p * frames), 0, frames - 1), "ramp": str(layer.get("ramp", ""))})
			"sparks":
				_sparks(out, layer, p, size, random)
			"embers":
				_embers(out, layer, p, size, random, step)
			"streaks_in":
				_streaks_in(out, layer, p, size, random)
			"twinkles":
				_twinkles(out, layer, p, size, random, step)
			"arcs":
				_arcs(out, layer, p, size, random, step)
		var halo: float = float(layer.get("halo", 0.0))
		for i: int in (out["points"] as PackedVector2Array).size() - before:
			out["halos"].append(halo)
	return out


static func _recipe(name: StringName) -> Dictionary:
	return (data()["effects"] as Dictionary).get(String(name), {})


static func _ease(p: float, kind: String) -> float:
	match kind:
		"out":
			return 1.0 - pow(1.0 - p, 3.0)
		"in":
			return p * p * p
	return p


static func _between(pair: Variant, e: float) -> float:
	var values: Array = pair if pair is Array else [pair, pair]
	return lerpf(float(values[0]), float(values[1]), e)


## The colour of a layer at a point of its life (0 hottest).
static func _shade(layer: Dictionary, p: float) -> StringName:
	var colors: Array = ramp(str(layer.get("ramp", "")))
	var at: float = (float(layer["shade"]) if layer.has("shade") else p) + float(layer.get("shift", 0.0))
	return StringName(colors[clampi(int(at * colors.size()), 0, colors.size() - 1)])


static func _disc(layer: Dictionary, p: float, size: float, random: RandomNumberGenerator) -> Dictionary:
	var kind: String = str(layer["kind"])
	var radius: float = _between(layer.get("radius", 0.5), _ease(p, str(layer.get("ease", "linear")))) * size
	var density: float = _between(layer.get("density", 1.0), p)
	var disc: Dictionary = {
		"inner": 0.0, "outer": radius, "color": _shade(layer, p),
		"density_inner": density, "density_outer": density * float(layer.get("edge", 1.0)),
		"flatten": 1.0, "rotation": 0.0,
	}
	if kind != "disc":
		var width: float = float(layer.get("width", 1))
		disc["inner"] = maxf(radius - width * 0.5, 0.0)
		disc["outer"] = radius + width * 0.5
		disc["density_outer"] = density
	if kind == "ellipse":
		disc["flatten"] = float(layer.get("flatten", 0.3))
		disc["rotation"] = random.randf_range(-1.0, 1.0) * float(layer.get("tilt", 0.0))
	return disc


## Soft light: brightest in the middle, gone at the radius.
static func _glow(layer: Dictionary, p: float, size: float, random: RandomNumberGenerator) -> Dictionary:
	var tilt: float = float(layer.get("tilt", 0.0))
	return {
		"radius": _between(layer.get("radius", 0.5), _ease(p, str(layer.get("ease", "linear")))) * size,
		"intensity": clampf(_between(layer.get("intensity", [1.0, 0.0]), p), 0.0, 1.0),
		"color": _shade(layer, p),
		"flatten": float(layer.get("flatten", 1.0)),
		"rotation": random.randf_range(-1.0, 1.0) * tilt,
	}


static func _line(out: Dictionary, from: Vector2, to: Vector2, color: StringName) -> void:
	var steps: int = maxi(ceili(from.distance_to(to)), 1)
	for s: int in steps + 1:
		out["points"].append(from.lerp(to, float(s) / steps).round())
		out["colors"].append(color)


## Streaks flung out from the centre, slowing down and shortening.
static func _sparks(out: Dictionary, layer: Dictionary, p: float, size: float, random: RandomNumberGenerator) -> void:
	var color: StringName = _shade(layer, p)
	var tail: float = float(layer.get("length", 3)) * (1.0 - p)
	for i: int in int(layer.get("count", 8)):
		var direction: Vector2 = Vector2.RIGHT.rotated(random.randf() * TAU)
		var reach: float = random.randf_range(float(layer["speed"][0]), float(layer["speed"][1])) * size
		var head: Vector2 = direction * reach * _ease(p, "out")
		_line(out, head - direction * tail, head, color)


## Single pixels between two radii, each living part of the layer's time,
## drifting out a little and blinking.
static func _embers(out: Dictionary, layer: Dictionary, p: float, size: float, random: RandomNumberGenerator, step: int) -> void:
	for i: int in int(layer.get("count", 12)):
		var direction: Vector2 = Vector2.RIGHT.rotated(random.randf() * TAU)
		var radius: float = _between(layer.get("radius", [0.2, 1.0]), random.randf()) * size
		var born: float = random.randf_range(0.0, 0.5)
		var dies: float = random.randf_range(maxf(born + 0.2, 0.6), 1.0)
		if p < born or p > dies:
			continue
		var life: float = (p - born) / (dies - born)
		if (step + i * 7) % 5 == 0 and life > 0.3:
			continue
		out["points"].append((direction * radius * (1.0 + 0.15 * life)).round())
		out["colors"].append(_shade(layer, 0.3 + 0.7 * life))


## Streaks rushing in from far out to near the centre, speeding up.
static func _streaks_in(out: Dictionary, layer: Dictionary, p: float, size: float, random: RandomNumberGenerator) -> void:
	var tail: float = float(layer.get("length", 4))
	for i: int in int(layer.get("count", 12)):
		var direction: Vector2 = Vector2.RIGHT.rotated(random.randf() * TAU)
		var delay: float = random.randf_range(0.0, 0.4)
		if p < delay:
			continue
		var q: float = (p - delay) / (1.0 - delay)
		var radius: float = _between(layer.get("radius", [1.0, 0.05]), _ease(q, "in")) * size
		_line(out, direction * (radius + tail * (1.0 - q)), direction * radius, _shade(layer, 1.0 - q))


## Small crosses thrown out on curving paths, braking, hanging, winking out.
static func _twinkles(out: Dictionary, layer: Dictionary, p: float, size: float, random: RandomNumberGenerator, step: int) -> void:
	for i: int in int(layer.get("count", 8)):
		var angle: float = random.randf() * TAU
		var curve: float = random.randf_range(-0.6, 0.6)
		var reach: float = _between(layer.get("radius", [0.4, 1.0]), random.randf()) * size
		var winks: float = random.randf_range(0.6, 1.0)
		if p > winks or (p > winks - 0.15 and (step + i) % 2 == 0):
			continue
		var e: float = _ease(minf(p * 1.8, 1.0), "out")
		var at: Vector2 = (Vector2.RIGHT.rotated(angle + curve * e) * reach * e).round()
		var color: StringName = _shade(layer, p)
		var arm: int = 1 if p > 0.5 else 2
		for d: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			out["points"].append(at + d * (arm if d != Vector2.ZERO else 0))
			out["colors"].append(color)


## Zigzag bolts from the centre out, flickering every other frame.
static func _arcs(out: Dictionary, layer: Dictionary, p: float, size: float, random: RandomNumberGenerator, step: int) -> void:
	var color: StringName = _shade(layer, p)
	var reach: float = _between(layer.get("radius", [0.3, 0.8]), _ease(p, "out")) * size
	var flicker: RandomNumberGenerator = RandomNumberGenerator.new()
	flicker.seed = hash([random.seed, step / 2])
	for i: int in int(layer.get("count", 4)):
		var angle: float = random.randf() * TAU
		var at: Vector2 = Vector2.ZERO
		for s: int in 5:
			var next: Vector2 = Vector2.RIGHT.rotated(angle + flicker.randf_range(-0.5, 0.5)) * reach * (s + 1) / 5.0
			_line(out, at, next, color)
			at = next
