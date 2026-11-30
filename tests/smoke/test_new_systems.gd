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


## A random system starts on the game screen, framed, as the generator made it.
func test_a_random_system_starts() -> void:
	var simulation: Simulation = await _start({"random": {"seed": 77, "stars": 2, "planets": 4}})
	var stars: int = 0
	for b: CelestialBody in simulation.system.bodies:
		if b.is_star():
			stars += 1
	assert_eq(stars, 2, "two stars")
	var view: SpaceView = _screen.get_node("View")
	assert_almost_eq(view.camera.scale, 180.0 / simulation.system.view_au, 1e-6, "framed")


## A pasted code starts the system with the player's changes made again,
## and the game's own code of it holds them too.
func test_a_system_code_starts_the_same_system() -> void:
	var played: Simulation = Simulation.new(NewSystem.build({"preset": "trappist_1"})["system"], SimClock.load_default(26.9))
	played.max_usec_per_frame = 1 << 30
	played.advance(1.0 / 60.0)
	played.remove_body(played.system.index_of(&"trappist_1e"), "FRONT_REMOVED")
	played.set_gravity_scale(0.5)
	var code: String = SystemCode.encode({"preset": "trappist_1"}, 26.9, played.change_log)
	var simulation: Simulation = await _start({"code": code})
	assert_eq(simulation.system.name_key, "PRESET_TRAPPIST_1", "the system of the code")
	assert_false(simulation.is_present(simulation.system.index_of(&"trappist_1e")), "with TRAPPIST-1 e removed")
	assert_eq(simulation.state.g_scale, 0.5, "and gravity halved")
	var again: Dictionary = SystemCode.decode(_screen.call(&"system_code"))
	assert_eq(again["spec"], {"preset": "trappist_1"}, "its own code names the system")
	assert_eq((again["changes"] as Array).size(), 2, "and holds both changes")
