class_name EffectLayer
extends Node2D
## Plays pixel effects (PixelEffects) on screen, back to front: original
## sheets recoloured along a ramp, discs and rings through the dither_ring
## shader, pixels as they are, then the light (glows, and halos round
## bright pixels) added on top. Each effect follows a screen position given
## as a Callable (a body, or a point in space), so it stays where it
## happened as the camera moves.

const RING_SHADER: Shader = preload("res://assets/shaders/dither_ring.gdshader")
const GLOW_SHADER: Shader = preload("res://assets/shaders/glow.gdshader")
const RAMP_SHADER: Shader = preload("res://assets/shaders/ramp_map.gdshader")
## Light a halo sheds on the four pixels beside its pixel; the corners get half.
const HALO_SIDE: float = 1.0
const HALO_CORNER: float = 0.5

## When true, effects keep their age (tools step them by hand).
var frozen: bool = false

## {"name", "size", "age", "seed", "at": Callable -> Vector2}.
var _playing: Array[Dictionary] = []
## What the pixels and halos draw: [{"at": Vector2, "frame": Dictionary}].
var _frames: Array[Dictionary] = []
var _sprite_root: Node2D = Node2D.new()
var _disc_root: Node2D = Node2D.new()
var _pixels: Node2D = Node2D.new()
var _glow_root: Node2D = Node2D.new()
var _halos: Node2D = Node2D.new()
## Ramp textures by ramp name, sheet textures by sheet name.
static var _ramps: Dictionary = {}
static var _textures: Dictionary = {}


func _init() -> void:
	for node: Node2D in [_sprite_root, _disc_root, _pixels, _glow_root, _halos]:
		add_child(node)
	var add: CanvasItemMaterial = CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_halos.material = add
	_pixels.draw.connect(_draw_pixels)
	_halos.draw.connect(_draw_halos)


## Starts an effect size pixels across at a screen position (at() is asked
## every frame).
func play(name: StringName, size: float, seed_value: int, at: Callable, age: float = 0.0) -> void:
	_playing.append({"name": name, "size": size, "age": age, "seed": seed_value, "at": at})
	_refresh()


## The effects playing, by name.
func playing() -> Array[StringName]:
	var names: Array[StringName] = []
	for effect: Dictionary in _playing:
		names.append(effect["name"])
	return names


## Sets every playing effect to an age (seconds), for tools.
func set_age(age: float) -> void:
	for effect: Dictionary in _playing:
		effect["age"] = age
	_refresh()


func _process(delta: float) -> void:
	if not frozen:
		for effect: Dictionary in _playing:
			effect["age"] = float(effect["age"]) + delta
		_playing = _playing.filter(func(effect: Dictionary) -> bool:
			return float(effect["age"]) <= PixelEffects.duration(effect["name"]))
	_refresh()


func _refresh() -> void:
	_frames.clear()
	var used: Dictionary = {"sprites": 0, "discs": 0, "glows": 0}
	for effect: Dictionary in _playing:
		var at: Vector2 = ((effect["at"] as Callable).call() as Vector2).round()
		var frame: Dictionary = PixelEffects.frame(effect["name"], effect["size"], effect["age"], effect["seed"])
		_frames.append({"at": at, "frame": frame})
		for sprite: Dictionary in frame["sprites"]:
			_set_sprite(_node(_sprite_root, used, "sprites", _sprite_node) as Sprite2D, at, sprite)
		for disc: Dictionary in frame["discs"]:
			_set_disc(_node(_disc_root, used, "discs", _shader_node.bind(RING_SHADER)), at, disc)
		for glow: Dictionary in frame["glows"]:
			_set_glow(_node(_glow_root, used, "glows", _shader_node.bind(GLOW_SHADER)), at, glow)
	for pool: Array in [[_sprite_root, "sprites"], [_disc_root, "discs"], [_glow_root, "glows"]]:
		var root: Node2D = pool[0]
		for k: int in range(used[pool[1]], root.get_child_count()):
			(root.get_child(k) as Node2D).visible = false
	_pixels.queue_redraw()
	_halos.queue_redraw()


## The next pooled node under root (made with make() when the pool is short).
func _node(root: Node2D, used: Dictionary, kind: String, make: Callable) -> Node2D:
	if used[kind] == root.get_child_count():
		root.add_child(make.call())
	used[kind] += 1
	var node: Node2D = root.get_child(used[kind] - 1)
	node.visible = true
	return node


func _draw_pixels() -> void:
	for item: Dictionary in _frames:
		var at: Vector2 = item["at"]
		var points: PackedVector2Array = item["frame"]["points"]
		var colors: Array[StringName] = item["frame"]["colors"]
		for k: int in points.size():
			_pixels.draw_rect(Rect2(at + points[k], Vector2.ONE), Palette.color(colors[k]))


func _draw_halos() -> void:
	for item: Dictionary in _frames:
		var at: Vector2 = item["at"]
		var points: PackedVector2Array = item["frame"]["points"]
		var colors: Array[StringName] = item["frame"]["colors"]
		var halos: PackedFloat32Array = item["frame"]["halos"]
		for k: int in points.size():
			if halos[k] <= 0.0:
				continue
			var side: Color = Palette.color(colors[k])
			side.a = halos[k] * HALO_SIDE
			var corner: Color = side
			corner.a = halos[k] * HALO_CORNER
			var p: Vector2 = at + points[k]
			for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				_halos.draw_rect(Rect2(p + d, Vector2.ONE), side)
			for d: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				_halos.draw_rect(Rect2(p + d, Vector2.ONE), corner)


## A node drawing a white square for a shader to shape; the square's half
## side is kept in its "extent" meta.
func _shader_node(shader: Shader) -> Node2D:
	var node: Node2D = Node2D.new()
	var material_: ShaderMaterial = ShaderMaterial.new()
	material_.shader = shader
	node.material = material_
	node.set_meta(&"extent", 1.0)
	node.draw.connect(func() -> void:
		var extent: float = float(node.get_meta(&"extent"))
		node.draw_rect(Rect2(Vector2(-extent, -extent), Vector2(extent, extent) * 2.0), Palette.color(&"white")))
	return node


func _sprite_node() -> Node2D:
	var sprite: Sprite2D = Sprite2D.new()
	sprite.centered = false
	sprite.region_enabled = true
	var material_: ShaderMaterial = ShaderMaterial.new()
	material_.shader = RAMP_SHADER
	sprite.material = material_
	return sprite


func _set_extent(node: Node2D, extent: float) -> void:
	if float(node.get_meta(&"extent")) != extent:
		node.set_meta(&"extent", extent)
		node.queue_redraw()


func _set_disc(node: Node2D, at: Vector2, disc: Dictionary) -> void:
	node.position = at
	var shader: ShaderMaterial = node.material as ShaderMaterial
	var color: Color = Palette.color(disc["color"])
	shader.set_shader_parameter(&"color", color)
	shader.set_shader_parameter(&"edge_color", color)
	shader.set_shader_parameter(&"inner_radius", disc["inner"])
	shader.set_shader_parameter(&"outer_radius", disc["outer"])
	shader.set_shader_parameter(&"density_inner", disc["density_inner"])
	shader.set_shader_parameter(&"density_outer", disc["density_outer"])
	shader.set_shader_parameter(&"flatten", disc["flatten"])
	shader.set_shader_parameter(&"rotation", disc["rotation"])
	_set_extent(node, ceilf(float(disc["outer"])) + 1.0)


func _set_glow(node: Node2D, at: Vector2, glow: Dictionary) -> void:
	node.position = at
	var shader: ShaderMaterial = node.material as ShaderMaterial
	shader.set_shader_parameter(&"color", Palette.color(glow["color"]))
	shader.set_shader_parameter(&"radius", glow["radius"])
	shader.set_shader_parameter(&"intensity", glow["intensity"])
	shader.set_shader_parameter(&"flatten", glow["flatten"])
	shader.set_shader_parameter(&"rotation", glow["rotation"])
	_set_extent(node, ceilf(float(glow["radius"])) + 1.0)


func _set_sprite(sprite: Sprite2D, at: Vector2, frame: Dictionary) -> void:
	var facts: Dictionary = PixelEffects.sheet(frame["sheet"])
	var texture: Texture2D = _texture(frame["sheet"])
	var size: Vector2 = Vector2(facts["frameSize"][0], facts["frameSize"][1])
	var columns: int = maxi(int(texture.get_width() / size.x), 1)
	var index: int = frame["frame"]
	sprite.texture = texture
	sprite.region_rect = Rect2(Vector2(index % columns, index / columns) * size, size)
	sprite.position = at - Vector2(facts["pivot"][0], facts["pivot"][1])
	var shader: ShaderMaterial = sprite.material as ShaderMaterial
	var ramp: ImageTexture = _ramp(frame["ramp"])
	shader.set_shader_parameter(&"ramp", ramp)
	shader.set_shader_parameter(&"ramp_size", float(ramp.get_width()))


static func _texture(sheet: String) -> Texture2D:
	if not _textures.has(sheet):
		_textures[sheet] = load(PixelEffects.sheet(sheet)["image"])
	return _textures[sheet]


## A ramp's palette colours as a one-pixel-high texture, hottest first.
static func _ramp(name: String) -> ImageTexture:
	if not _ramps.has(name):
		var colors: Array = PixelEffects.ramp(name)
		var image: Image = Image.create_empty(colors.size(), 1, false, Image.FORMAT_RGBA8)
		for k: int in colors.size():
			image.set_pixel(k, 0, Palette.color(StringName(colors[k])))
		_ramps[name] = ImageTexture.create_from_image(image)
	return _ramps[name]
