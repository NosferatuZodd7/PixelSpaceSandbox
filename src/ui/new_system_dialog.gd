class_name NewSystemDialog
extends PanelContainer
## The new system dialog on the title screen. Tabs: the real systems and the
## "what if?" scenarios (from data/new_system.json), each a list, with a few
## words about the one chosen; and a random system, from a seed and the
## player's requirements, with a meter of the load it would put on the
## simulation and what could not be made; and a pasted system code, read at
## once. Start begins. Mouse: click to
## choose, double-click or Start to begin. Keyboard: the arrows choose, Enter
## begins, Esc goes back.

## The player asked to start this system (a NewSystem spec).
signal started(spec: Dictionary)
## The player left the dialog without starting.
signal closed

const LIST_WIDTH: int = 150
const ABOUT_WIDTH: int = 230
## As wide as the widest tab, so switching tabs does not resize the dialog.
const WIDTH: int = 460
## The random tab's requirements: [setting, name key, values (-1: at random)].
const REQUIREMENTS: Array[Array] = [
	[&"stars", "GEN_STARS", [-1, 1, 2, 3, 4]],
	[&"planets", "GEN_PLANETS", [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12]],
	[&"moons", "GEN_MOONS", [-1, 0, 1, 2, 3, 5, 10, 20, 30]],
	[&"comets", "GEN_COMETS", [-1, 0, 1, 2, 3, 5, 10]],
	[&"inner_belt", "GEN_INNER_BELT", [-1, 0, 1]],
	[&"kuiper_belt", "GEN_KUIPER_BELT", [-1, 0, 1]],
	[&"oort_cloud", "GEN_OORT_CLOUD", [-1, 0, 1]],
	[&"habitable", "GEN_HABITABLE", [0, 1]],
]
## Load from this share on is shown as high.
const HIGH_LOAD: float = 0.7

## Per tab: {"name_key", "choices": [{"spec", "name_key", "about_key"}]}.
var _tabs: Array[Dictionary] = []
var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _buttons: Array[Button] = []
var _chosen: int = -1
var _list: VBoxContainer
var _about: Label
var _choices: HBoxContainer
var _random: VBoxContainer
var _settings: Dictionary = {}
var _setting_rows: Array[SettingRow] = []
var _seed_edit: LineEdit
var _load: Label
var _code: VBoxContainer
var _code_edit: LineEdit
var _code_status: Label
var _code_ok: bool = false


func _ready() -> void:
	var real: Array[Dictionary] = []
	for id: String in NewSystem.preset_ids():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(NewSystem.PRESET_PATH % id))
		var fields: Dictionary = data if data is Dictionary else {}
		real.append({"spec": {"preset": id}, "name_key": fields.get("name_key", id), "about_key": fields.get("about_key", "")})
	var what_if: Array[Dictionary] = []
	for scenario: Dictionary in NewSystem.scenarios():
		what_if.append({"spec": {"scenario": scenario["id"]}, "name_key": scenario["name_key"], "about_key": scenario["about_key"]})
	_tabs = [
		{"name_key": "NEW_SYSTEM_TAB_REAL", "choices": real},
		{"name_key": "NEW_SYSTEM_TAB_WHAT_IF", "choices": what_if},
		{"name_key": "NEW_SYSTEM_TAB_RANDOM", "choices": [] as Array[Dictionary]},
		{"name_key": "NEW_SYSTEM_TAB_CODE", "choices": [] as Array[Dictionary]},
	]
	var dice: RandomNumberGenerator = RandomNumberGenerator.new()
	_settings["seed"] = dice.randi_range(1, 999999)
	for requirement: Array in REQUIREMENTS:
		_settings[requirement[0]] = requirement[2][0]

	custom_minimum_size = Vector2(WIDTH, 0)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 4)
	add_child(column)
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override(&"separation", 2)
	column.add_child(tab_row)
	var tab_group: ButtonGroup = ButtonGroup.new()
	for index: int in _tabs.size():
		var tab: Button = Button.new()
		tab.text = _tabs[index]["name_key"]
		tab.theme_type_variation = &"TabButton"
		tab.toggle_mode = true
		tab.button_group = tab_group
		tab.pressed.connect(select_tab.bind(index))
		tab_row.add_child(tab)
		_tab_buttons.append(tab)
	_choices = HBoxContainer.new()
	_choices.add_theme_constant_override(&"separation", 8)
	column.add_child(_choices)
	_list = VBoxContainer.new()
	_list.custom_minimum_size = Vector2(LIST_WIDTH, 0)
	_list.add_theme_constant_override(&"separation", 0)
	_choices.add_child(_list)
	_about = Label.new()
	_about.custom_minimum_size = Vector2(ABOUT_WIDTH, 0)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_choices.add_child(_about)
	_build_random(column)
	_build_code(column)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 6)
	column.add_child(row)
	var back: Button = Button.new()
	back.text = "MENU_BACK"
	back.custom_minimum_size = Vector2(80, 0)
	back.pressed.connect(close)
	row.add_child(back)
	var go: Button = Button.new()
	go.text = "NEW_SYSTEM_START"
	go.custom_minimum_size = Vector2(80, 0)
	go.pressed.connect(start)
	row.add_child(go)
	select_tab(0)
	hide()


## Shows the dialog with the chosen system focused.
func open() -> void:
	show()
	if _buttons.is_empty():
		_setting_rows[0].grab_focus()
	else:
		_buttons[_chosen].grab_focus()


func close() -> void:
	hide()
	closed.emit()


## Shows a tab's list, with its first system chosen.
func select_tab(index: int) -> void:
	_tab = index
	_tab_buttons[index].button_pressed = true
	for button: Button in _buttons:
		_list.remove_child(button)
		button.queue_free()
	_buttons.clear()
	var group: ButtonGroup = ButtonGroup.new()
	var choices: Array[Dictionary] = _tabs[index]["choices"]
	for i: int in choices.size():
		_add_choice(i, choices[i]["name_key"], group)
	_choices.visible = not choices.is_empty()
	_random.visible = index == 2
	_code.visible = index == 3
	if not choices.is_empty():
		choose(0)


func choose(index: int) -> void:
	_chosen = index
	_buttons[index].button_pressed = true
	_about.text = _tabs[_tab]["choices"][index]["about_key"]


func start() -> void:
	if _code.visible:
		if _code_ok:
			started.emit({"code": _code_edit.text})
	elif _random.visible:
		started.emit({"random": _settings.duplicate()})
	else:
		started.emit(_tabs[_tab]["choices"][_chosen]["spec"])


func set_seed(value: int) -> void:
	_settings["seed"] = value
	_seed_edit.text = str(value)
	_refresh_load()


## Sets a requirement of the random tab to a value (-1: at random).
func set_requirement(setting: StringName, value: int) -> void:
	_settings[setting] = value
	for row: SettingRow in _setting_rows:
		row.refresh()
	_refresh_load()


## Puts a code in the Code tab (as if pasted) and reads it.
func set_code(text: String) -> void:
	_code_edit.text = text
	_read_code()


## What the Code tab says about the code in it.
func code_status() -> String:
	return _code_status.text


## The load meter's line, as the player reads it.
func load_text() -> String:
	return _load.text


## The systems on offer in the tab shown, as the player reads them.
func choice_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for button: Button in _buttons:
		names.append(tr(button.text))
	return names


func about_text() -> String:
	return tr(_about.text)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _build_random(column: VBoxContainer) -> void:
	_random = VBoxContainer.new()
	_random.add_theme_constant_override(&"separation", 3)
	column.add_child(_random)
	var seed_row: HBoxContainer = HBoxContainer.new()
	seed_row.add_theme_constant_override(&"separation", 6)
	_random.add_child(seed_row)
	var seed_label: Label = Label.new()
	seed_label.text = "GEN_SEED"
	seed_row.add_child(seed_label)
	_seed_edit = LineEdit.new()
	_seed_edit.custom_minimum_size = Vector2(80, 0)
	_seed_edit.max_length = 9
	_seed_edit.text = str(_settings["seed"])
	_seed_edit.text_changed.connect(func(text: String) -> void:
		_settings["seed"] = int(text) if text.is_valid_int() else 0
		_refresh_load())
	seed_row.add_child(_seed_edit)
	var new_seed: Button = Button.new()
	new_seed.text = "GEN_NEW_SEED"
	new_seed.pressed.connect(func() -> void: set_seed(RandomNumberGenerator.new().randi_range(1, 999999)))
	seed_row.add_child(new_seed)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 2)
	_random.add_child(grid)
	for requirement: Array in REQUIREMENTS:
		var setting: StringName = requirement[0]
		var values: Array = requirement[2]
		var names: PackedStringArray = []
		for value: int in values:
			if value == -1:
				names.append("GEN_RANDOM")
			elif values.size() <= 3:
				names.append("GEN_YES" if value == 1 else "GEN_NO")
			else:
				names.append(str(value))
		var row: SettingRow = SettingRow.new()
		grid.add_child(row)
		row.setup(requirement[1], names, true,
			func() -> int: return values.find(_settings[setting]),
			func(index: int) -> void:
				_settings[setting] = values[index]
				_refresh_load(), 64)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_setting_rows.append(row)
	_load = Label.new()
	_load.custom_minimum_size = Vector2(ABOUT_WIDTH, 0)
	_load.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_load.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_random.add_child(_load)
	_refresh_load()


func _build_code(column: VBoxContainer) -> void:
	_code = VBoxContainer.new()
	_code.add_theme_constant_override(&"separation", 4)
	column.add_child(_code)
	var hint: Label = Label.new()
	hint.text = "CODE_HINT"
	hint.custom_minimum_size = Vector2(LIST_WIDTH + 8 + ABOUT_WIDTH, 0)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_code.add_child(hint)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	_code.add_child(row)
	_code_edit = LineEdit.new()
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_changed.connect(func(_text: String) -> void: _read_code())
	row.add_child(_code_edit)
	var paste: Button = Button.new()
	paste.text = "CODE_PASTE"
	paste.pressed.connect(func() -> void: set_code(DisplayServer.clipboard_get()))
	row.add_child(paste)
	_code_status = Label.new()
	_code_status.custom_minimum_size = Vector2(LIST_WIDTH + 8 + ABOUT_WIDTH, 0)
	_code_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_code_status.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_code.add_child(_code_status)


## What system the code in the Code tab makes, with how many changes, or
## why it is not a code.
func _read_code() -> void:
	_code_ok = false
	if _code_edit.text.strip_edges().is_empty():
		_code_status.text = ""
		return
	var decoded: Dictionary = SystemCode.decode(_code_edit.text)
	var built: Dictionary = {} if decoded.has("error") else NewSystem.build(decoded["spec"])
	if decoded.has("error") or not (built["errors"] as PackedStringArray).is_empty():
		_code_status.text = tr(decoded.get("error", "CODE_ERROR_BROKEN"))
		_code_status.theme_type_variation = &"KeyLabel"
		return
	_code_ok = true
	var system: StarSystem = built["system"]
	_code_status.text = tr("CODE_READY") % [tr(system.name_key), (decoded["changes"] as Array).size()]
	_code_status.theme_type_variation = &""


## The load the random system would put on the simulation, and what of the
## request could not be made.
func _refresh_load() -> void:
	var made: Dictionary = SystemGenerator.generate(_settings, NewSystem.limits())
	var load: float = float(made["cost"])
	var parts: PackedStringArray = [Format.tr_units("GEN_LOAD", "%d%%" % roundi(load * 100.0))]
	var said: PackedStringArray = []
	for warning: String in made["warnings"]:
		if not said.has(warning):
			said.append(warning)
			parts.append(tr(warning))
	_load.text = "  ·  ".join(parts)
	_load.theme_type_variation = &"KeyLabel" if load >= HIGH_LOAD or not said.is_empty() else &"DimLabel"


func _add_choice(index: int, name_key: String, group: ButtonGroup) -> void:
	var button: Button = Button.new()
	button.text = name_key
	button.toggle_mode = true
	button.button_group = group
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_entered.connect(choose.bind(index))
	button.pressed.connect(choose.bind(index))
	button.gui_input.connect(func(event: InputEvent) -> void:
		var click: InputEventMouseButton = event as InputEventMouseButton
		if (click != null and click.double_click) or event.is_action_pressed(&"ui_accept"):
			choose(index)
			start()
			button.accept_event())
	_list.add_child(button)
	_buttons.append(button)
