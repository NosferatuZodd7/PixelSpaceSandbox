extends TestCase
## Starting the game on each system the new system dialog offers: it loads
## without errors, the view frames it, and time runs.

const SPACE_SCENE: String = "res://scenes/space.tscn"
const SETTINGS_PATH: String = "user://test_new_systems_settings.cfg"

var _screen: Node


func after_each() -> void:
	if _screen != null:
		_screen.queue_free()
		_screen = null
	await wait_frames(2)
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))


func _start(spec: Dictionary) -> Simulation:
	_screen = (load(SPACE_SCENE) as PackedScene).instantiate()
	_screen.set(&"system_spec", spec)
	_screen.set(&"settings", GameSettings.new(SETTINGS_PATH))
	tree.root.add_child(_screen)
	await wait_frames(3)
	return _screen.get(&"simulation")


func test_every_real_system_starts_framed() -> void:
	for id: String in NewSystem.preset_ids():
		var simulation: Simulation = await _start({"preset": id})
		var view: SpaceView = _screen.get_node("View")
		assert_eq(simulation.system.name_key, "PRESET_" + id.to_upper(), "%s is loaded" % id)
		assert_almost_eq(view.camera.scale, 180.0 / simulation.system.view_au, 1e-6, "%s: framed" % id)
		assert_true(view.is_shown(0), "%s: its star is drawn" % id)
		var start: float = simulation.clock.time
		await wait_frames(10)
		assert_true(simulation.clock.time > start, "%s: time runs" % id)
		_screen.queue_free()
		_screen = null
		await wait_frames(2)


func test_an_unknown_preset_is_refused() -> void:
	var built: Dictionary = NewSystem.build({"preset": "../../project"})
	assert_false((built["errors"] as PackedStringArray).is_empty(), "only presets from the catalogue")


## Each "what if?" scenario starts on the game screen with its changes made,
## at its speed, and a body turned into a star is drawn as one.
func test_every_scenario_starts_on_the_game_screen() -> void:
	for scenario: Dictionary in NewSystem.scenarios():
		var simulation: Simulation = await _start({"scenario": scenario["id"]})
		assert_false(simulation.state.pristine, "%s: changed from the start" % scenario["id"])
		if scenario.has("speed"):
			assert_eq(simulation.clock.speed_index, simulation.clock.presets[scenario["speed"]], "%s: at its speed" % scenario["id"])
		assert_eq(simulation.timeline.snapshots.size(), 0, "%s: its changes are the start, not something to undo" % scenario["id"])
		if scenario["id"] == "jupiter_star":
			var jupiter: int = simulation.system.index_of(&"jupiter")
			var sprite: BodySprite = (_screen.get_node("View") as SpaceView).sprite(jupiter)
			assert_true(sprite.body().is_star(), "Jupiter is drawn as a star")
		_screen.queue_free()
		_screen = null
		await wait_frames(2)
