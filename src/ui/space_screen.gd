extends Node
## The game screen: a star system running through time, the space view, the
## big time counter, the god-powers toolbar and the power in use, inspect
## windows and the pause menu (Esc).
##
## Keys: Space pause, + and - speed, 1–0 speed presets, N jump to the next
## arrival of the news of a change, G follow the wave (smart time), Tab hide
## the interface, F1–F8 toolbar tabs; the view handles the camera keys.

const TITLE_SCENE: String = "res://scenes/main.tscn"
const SPEED_KEYS: String = "1234567890"

var simulation: Simulation
## The moment to start at (years since J2000.0); NAN means now.
var start_time: float = NAN
## The system to start with (see NewSystem); the Solar System by default.
var system_spec: Dictionary = {"preset": "solar_system"}

## Where this game started, for its system code: the spec (never a code) and
## the moment (years).
var _start_spec: Dictionary = {}
var _start_time: float = 0.0
## The settings the pause menu edits. Defaults to the App's.
var settings: GameSettings
## Smart time: following the newest front, with time running so it crosses
## the view in a few seconds and easing down as it reaches a body.
var smart_time: bool = false

var _windows: Array[InspectWindow] = []
var _menu_open: bool = false
var _was_paused: bool = false

@onready var _view: SpaceView = $View
@onready var _powers: PowerTool = $Powers
@onready var _overlays: OverlayView = $Overlays
@onready var _ui: CanvasLayer = $UI
@onready var _root: Control = $UI/Root
@onready var _counter: TimeCounter = $UI/Root/TimeCounter
@onready var _time_controls: TimeControls = $UI/Root/TimeControls
@onready var _status: Label = $UI/Root/Status
@onready var _window_layer: Control = $UI/Root/Windows
@onready var _toolbar: Toolbar = $UI/Root/Toolbar
@onready var _pause_menu: PauseMenu = $UI/Root/Center/PauseMenu
@onready var _settings_panel: SettingsPanel = $UI/Root/Center/SettingsPanel
@onready var _laws_panel: WorldLawsPanel = $UI/Root/Center/WorldLawsPanel
@onready var _notifications: NotificationFeed = $UI/Root/Notifications
@onready var _timeline_bar: TimelineBar = $UI/Root/TimelineBar


func _ready() -> void:
	if settings == null:
		settings = App.settings
	_root.theme = UiTheme.shared()
	var loaded: Dictionary = NewSystem.build(system_spec)
	var errors: PackedStringArray = loaded["errors"]
	for message: String in errors:
		push_error("New system: %s" % message)
	var t: float = float(loaded.get("start", start_time))
	if is_nan(t):
		t = Units.years_from_unix(Time.get_unix_time_from_system())
	_start_spec = loaded["spec"]
	_start_time = t
	simulation = Simulation.new(loaded["system"], SimClock.load_default(t))
	# A scenario's changes are where it starts, not something to undo.
	for message: String in NewSystem.apply_changes(simulation, loaded["changes"]):
		push_error("New system: %s" % message)
	simulation.change_log.clear()
	if not str(loaded["speed"]).is_empty():
		simulation.clock.use_preset(loaded["speed"])
	# A code's changes are made again, each at its moment.
	var replayed: String = SystemCode.replay(simulation, loaded.get("replay", []))
	if not replayed.is_empty():
		push_error("New system: %s" % tr(replayed))
	simulation.timeline = Timeline.new()
	_view.setup(simulation)
	_view.selection_changed.connect(_on_selection_changed)
	_powers.setup(simulation, _view)
	_overlays.setup(simulation, _view)
	for overlay: StringName in _toolbar.overlays:
		set_overlay(overlay, _toolbar.overlays[overlay])
	_toolbar.overlay_toggled.connect(set_overlay)
	_toolbar.laws_requested.connect(func() -> void: _laws_panel.open(simulation))
	_timeline_bar.simulation = simulation
	_timeline_bar.rewound.connect(_after_restore)
	_notifications.focus_requested.connect(func(body: int) -> void:
		_view.select(body)
		_view.follow(body))
	_toolbar.power_changed.connect(_powers.set_power)
	_powers.cancelled.connect(_toolbar.cancel_power)
	_powers.refused.connect(func(text: String) -> void: _notifications.push(text, -1))
	_powers.used.connect(func(power: Dictionary, body: int) -> void:
		var played: StringName = {"place": &"birth", "fling": &"kick", "delete": &"vanish"}.get(str(power.get("action", "")), &"")
		if played == &"vanish" and _is_stellar(body):
			played = &"vanish_star"
		if not played.is_empty():
			_view.effect(played, body))
	_counter.clock = simulation.clock
	_counter.simulation = simulation
	_counter.refresh()
	_time_controls.clock = simulation.clock
	_time_controls.changed.connect(_counter.refresh)
	_time_controls.next_arrival_requested.connect(jump_to_next_arrival)
	_time_controls.follow_wave_toggled.connect(set_smart_time)
	_pause_menu.resume_requested.connect(close_menu)
	_pause_menu.settings_requested.connect(_open_settings)
	_pause_menu.title_requested.connect(func() -> void: get_tree().change_scene_to_file(TITLE_SCENE))
	_pause_menu.copy_requested.connect(func() -> void:
		DisplayServer.clipboard_set(system_code())
		_notifications.push(tr("NOTE_CODE_COPIED"), -1))
	_settings_panel.closed.connect(func() -> void: _pause_menu.open())


func _process(delta: float) -> void:
	if not _menu_open:
		_steer_time(delta)
		simulation.advance(delta)
		simulation.timeline.tick(simulation, delta)
	_time_controls.news_travelling = not simulation.fronts.is_empty()
	_announce_events()
	_update_status()


## Turns what happened in the simulation into notices.
func _announce_events() -> void:
	var system: StarSystem = simulation.system
	for event: Dictionary in simulation.events:
		var body: int = event["body"]
		if event["kind"] == "impact" and simulation.state.p_kind[event["particle"]] == Gravity.ParticleKind.DEBRIS:
			continue
		if event["kind"] == "phase":
			# A star entering a new phase of its life.
			var phase: String = str(event["phase"]).to_upper()
			if phase == "WHITE_DWARF":
				_view.effect(&"birth", body)
			if TranslationServer.translate("NOTE_PHASE_" + phase) != "NOTE_PHASE_" + phase:
				_notifications.push(tr("NOTE_PHASE_" + phase) % Format.body_name(system.body(body)), body)
			continue
		_view.effect(_effect_for(event), body)
		if event["kind"] != "impact" and _view.followed == int(event["other"]):
			# The followed body was taken in or torn apart: follow what is left.
			_view.follow(body)
		var who: String = Format.body_name(system.body(body))
		match str(event["kind"]):
			"merge":
				_notifications.push(tr("NOTE_MERGE") % [who, Format.body_name(system.body(event["other"]))], body)
			"disrupt":
				_notifications.push(tr("NOTE_TORN") % [Format.body_name(system.body(event["other"])), who], body)
			"impact":
				var particle: int = event["particle"]
				var named: String = ""
				for key: String in simulation.particle_names:
					if simulation.particle_names[key] == particle:
						named = tr(key)
				if not named.is_empty():
					_notifications.push(tr("NOTE_IMPACT_NAMED") % [named, who], body)
				elif simulation.state.p_kind[particle] == Gravity.ParticleKind.COMET:
					_notifications.push(Format.tr_units("NOTE_IMPACT_COMET", who), body)
				else:
					# Many at once when a belt is stirred up: one line, counted.
					var key: String = "impact_%d" % body
					var hits: int = _notifications.count(key) + 1
					var text: String = Format.tr_units("NOTE_IMPACT", who) if hits == 1 else tr("NOTE_IMPACTS") % [Format.number(hits), who]
					_notifications.push(text, body, key)
	simulation.events.clear()


## The effect an event plays: a blast (in starlight when a star or a black
## hole is in it, the plasma explosion when two are), a body torn apart, or a
## small body's impact.
func _effect_for(event: Dictionary) -> StringName:
	match str(event["kind"]):
		"impact":
			return &"impact"
		"disrupt":
			return &"torn"
	var stellar: int = int(_is_stellar(event["body"])) + int(_is_stellar(event["other"]))
	return [&"merge", &"merge_star", &"star_collision"][stellar]


## Whether a body is a star or a black hole.
func _is_stellar(index: int) -> bool:
	var b: CelestialBody = simulation.system.body(index)
	return b.is_star() or b.kind == CelestialBody.Kind.BLACK_HOLE


## After going back in time: nothing travels any more, so smart time and
## the power in use stop.
func _after_restore() -> void:
	set_smart_time(false)
	_toolbar.cancel_power()
	_counter.refresh()


## Shows or hides a layer of the view (from the Tools tab).
func set_overlay(overlay: StringName, on: bool) -> void:
	_view.overlays[overlay] = on
	if overlay == &"ghosts":
		simulation.keep_alternative = on


## Runs time on to the moment the news of a change next reaches a body,
## and pauses there.
func jump_to_next_arrival() -> void:
	set_smart_time(false)
	simulation.jump_to_next_arrival()
	simulation.clock.paused = true
	_counter.refresh()


func set_smart_time(on: bool) -> void:
	smart_time = on and not simulation.fronts.is_empty()
	_time_controls.show_following(smart_time)
	if smart_time:
		simulation.clock.paused = false
		simulation.clock.steer(simulation.clock.speed())
		_view.follow(-1)
	else:
		simulation.clock.release()
	_counter.refresh()


func _steer_time(delta: float) -> void:
	if not smart_time:
		return
	var clock: SimClock = simulation.clock
	# Choosing a speed or pausing hands time back to the player; so does the
	# wave passing everything.
	if simulation.fronts.is_empty() or not clock.is_steered() or clock.paused:
		set_smart_time(false)
		return
	var front: WaveFront = simulation.fronts.back()
	var camera: SpaceCamera = _view.camera
	camera.look_at(front.origin_x, front.origin_y)
	var radius: float = front.radius_at(clock.time)
	var height: float = camera.viewport_size.y
	if radius > 0.0 and radius * camera.scale > 0.4 * height:
		camera.set_scale_now(0.4 * height / radius)
	var wanted: float = SmartTime.wave_speed(0.5 * height / camera.scale)
	var next: Dictionary = simulation.next_arrival(true)
	if not next.is_empty():
		wanted = minf(wanted, SmartTime.arrival_speed((float(next["time"]) - clock.time) * Units.YEAR_SECONDS))
	clock.steer(SmartTime.ease_towards(clock.speed(), wanted, delta))


func is_menu_open() -> bool:
	return _menu_open


## The code that makes this game's system again, with the player's changes.
func system_code() -> String:
	return SystemCode.encode(_start_spec, _start_time, simulation.change_log)


func open_menu() -> void:
	_menu_open = true
	_was_paused = simulation.clock.paused
	simulation.clock.paused = true
	_view.accepts_input = false
	_ui.visible = true
	_pause_menu.open()
	_counter.refresh()


func close_menu() -> void:
	_menu_open = false
	simulation.clock.paused = _was_paused
	_view.accepts_input = true
	_pause_menu.hide()
	_settings_panel.hide()
	_counter.refresh()


func inspect_windows() -> Array[InspectWindow]:
	return _windows


func _open_settings() -> void:
	_pause_menu.hide()
	_settings_panel.open(settings)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		if _menu_open:
			if not _settings_panel.visible:
				close_menu()
		else:
			open_menu()
		get_viewport().set_input_as_handled()
		return
	if _menu_open:
		return
	var clock: SimClock = simulation.clock
	if event.is_action_pressed(&"pause"):
		clock.toggle_pause()
	elif event.is_action_pressed(&"next_arrival"):
		jump_to_next_arrival()
	elif event.is_action_pressed(&"smart_time"):
		set_smart_time(not smart_time)
	elif event.is_action_pressed(&"undo"):
		if simulation.timeline.undo(simulation):
			_after_restore()
	elif event.is_action_pressed(&"speed_up", true):
		clock.faster()
		clock.paused = false
	elif event.is_action_pressed(&"speed_down", true):
		clock.slower()
		clock.paused = false
	elif event.is_action_pressed(&"toggle_ui"):
		_ui.visible = not _ui.visible
	else:
		for key: String in SPEED_KEYS:
			if event.is_action_pressed(StringName("speed_" + key)):
				clock.use_preset(key)
				_counter.refresh()
				get_viewport().set_input_as_handled()
				return
		for tab: int in _toolbar.tabs.size():
			if event.is_action_pressed(StringName("tab_%d" % (tab + 1))):
				_toolbar.select(tab)
				get_viewport().set_input_as_handled()
				return
		return
	_counter.refresh()
	get_viewport().set_input_as_handled()


## Clicking a body shows it in the unpinned window (opening one if needed);
## pinned windows stay as they are. Clicking empty space closes the unpinned one.
func _on_selection_changed(index: int) -> void:
	var current: InspectWindow = null
	for window: InspectWindow in _windows:
		if not window.pinned:
			current = window
	if index == -1:
		if current != null:
			current.close_window()
		return
	if current == null:
		current = InspectWindow.new()
		current.area = _window_area()
		_window_layer.add_child(current)
		current.closed.connect(_on_window_closed)
		current.position = Vector2(current.area.end.x - InspectWindow.WIDTH - 10 * _windows.size(), current.area.position.y + 10 * _windows.size())
		_windows.append(current)
	current.show_body(simulation, index)
	current.keep_clear_of(_view.screen_position(index))
	current.move_to_front()


## Inspect windows go below the time counter and above the timeline and
## the toolbar.
func _window_area() -> Rect2:
	var top: float = _time_controls.get_global_rect().end.y + 2.0
	var bottom: float = _timeline_bar.get_global_rect().position.y - 2.0
	return Rect2(6.0, top, _root.size.x - 12.0, bottom - top)


func _on_window_closed(window: InspectWindow) -> void:
	_windows.erase(window)
	if not window.pinned and _view.selected == window.body_index:
		_view.select(-1)


func _update_status() -> void:
	var parts: PackedStringArray = []
	if _view.followed != -1:
		parts.append(Format.tr_units("VIEW_FOLLOWING", Format.body_name(simulation.system.body(_view.followed))))
	if _view.true_scale:
		parts.append(tr("VIEW_TRUE_SCALE"))
	if smart_time:
		parts.append(tr("VIEW_FOLLOWING_WAVE"))
	_status.text = "  ·  ".join(parts)
