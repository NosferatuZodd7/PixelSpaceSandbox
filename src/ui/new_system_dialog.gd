class_name NewSystemDialog
extends PanelContainer
## The new system dialog on the title screen. Tabs: the real systems and the
## "what if?" scenarios (from data/new_system.json), each a list, with a few
## words about the one chosen, and Start. Mouse: click to choose,
## double-click or Start to begin. Keyboard: the arrows choose, Enter
## begins, Esc goes back.

## The player asked to start this system (a NewSystem spec).
signal started(spec: Dictionary)
## The player left the dialog without starting.
signal closed

const LIST_WIDTH: int = 150
const ABOUT_WIDTH: int = 230

## Per tab: {"name_key", "choices": [{"spec", "name_key", "about_key"}]}.
var _tabs: Array[Dictionary] = []
var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _buttons: Array[Button] = []
var _chosen: int = -1
var _list: VBoxContainer
var _about: Label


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
	]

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
	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override(&"separation", 8)
	column.add_child(body)
	_list = VBoxContainer.new()
	_list.custom_minimum_size = Vector2(LIST_WIDTH, 0)
	_list.add_theme_constant_override(&"separation", 0)
	body.add_child(_list)
	_about = Label.new()
	_about.custom_minimum_size = Vector2(ABOUT_WIDTH, 0)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(_about)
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
	choose(0)


func choose(index: int) -> void:
	_chosen = index
	_buttons[index].button_pressed = true
	_about.text = _tabs[_tab]["choices"][index]["about_key"]


func start() -> void:
	started.emit(_tabs[_tab]["choices"][_chosen]["spec"])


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
