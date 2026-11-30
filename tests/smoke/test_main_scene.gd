extends TestCase
## The title screen starts, draws a sky, and its menu and settings screen
## work with the keyboard, with no errors along the way.

const MAIN_SCENE: String = "res://scenes/main.tscn"
const SETTINGS_PATH: String = "user://test_title_settings.cfg"

var _main: Node
var _settings: GameSettings


func before_each() -> void:
	_remove_settings_file()
	_settings = GameSettings.new(SETTINGS_PATH)
	_settings.locale = "en"
	_settings.apply()
	_main = (load(MAIN_SCENE) as PackedScene).instantiate()
	_main.set(&"settings", _settings)
	tree.root.add_child(_main)
	await wait_frames(1)


func after_each() -> void:
	TranslationServer.set_locale("en")
	_main.queue_free()
	await wait_frames(2)
	_remove_settings_file()


func test_sky_is_generated() -> void:
	var sky: StarfieldBackground = _main.get_node("Sky")
	var ready: bool = await wait_until(func() -> bool: return not sky.is_generating(), 10.0)
	assert_true(ready, "sky generated within 10 s")
	await wait_frames(2)
	assert_eq(sky.sky_seed, 7, "default seed")


func test_new_sky_request_while_generating_uses_the_latest_seed() -> void:
	var sky: StarfieldBackground = _main.get_node("Sky")
	var seeds: Array[int] = []
	sky.sky_ready.connect(func(sky_seed: int) -> void: seeds.append(sky_seed))
	sky.generate(11)
	sky.generate(12)
	var done: bool = await wait_until(func() -> bool: return seeds.has(12) and not sky.is_generating(), 20.0)
	assert_true(done, "latest sky generated")
	assert_false(seeds.has(11), "the superseded seed is skipped")


func test_menu_offers_new_system_settings_and_quit() -> void:
	var new_system: Button = _main.get_node("UI/Root/Center/Menu/NewSystem")
	var settings: Button = _main.get_node("UI/Root/Center/Menu/Settings")
	var quit: Button = _main.get_node("UI/Root/Center/Menu/Quit")
	assert_false(new_system.disabled, "new system enabled")
	assert_false(settings.disabled, "settings enabled")
	assert_false(quit.disabled, "quit enabled")
	assert_true(new_system.has_focus(), "keyboard starts on New system")
	assert_true(new_system.pressed.is_connected(Callable(_main, &"start_new_system")), "New system opens the space scene")


## New system opens a dialog listing the real systems; picking one and
## pressing Start asks for it, and Esc goes back to the menu.
func test_new_system_offers_the_real_systems() -> void:
	_main.call(&"start_new_system")
	await wait_frames(1)
	var dialog: NewSystemDialog = _main.get_node("UI/Root/Center/NewSystemDialog")
	assert_true(dialog.visible, "the dialog opens")
	assert_false((_main.get_node("UI/Root/Center/Menu") as Control).visible, "in place of the menu")
	var names: PackedStringArray = dialog.choice_names()
	assert_eq(names.size(), NewSystem.preset_ids().size(), "every real system: %s" % names)
	assert_true(names.has("TRAPPIST-1") and names.has("Solar System"), "by name: %s" % names)
	var asked: Array[Dictionary] = []
	dialog.started.connect(func(spec: Dictionary) -> void: asked.append(spec))
	dialog.choose(NewSystem.preset_ids().find("trappist_1"))
	assert_true(dialog.about_text().to_lower().contains("seven"), "it says what TRAPPIST-1 is: %s" % dialog.about_text())
	dialog.start()
	assert_eq(asked, [{"preset": "trappist_1"}] as Array[Dictionary], "Start asks for that system")
	dialog.select_tab(1)
	assert_eq(dialog.choice_names().size(), NewSystem.scenario_ids().size(), "the what-if tab lists the scenarios: %s" % dialog.choice_names())
	dialog.choose(NewSystem.scenario_ids().find("sun_vanishes"))
	assert_true(dialog.about_text().contains("8 minutes"), "it says what happens: %s" % dialog.about_text())
	dialog.start()
	assert_eq(asked[-1], {"scenario": "sun_vanishes"}, "and starts it")
	var escape: InputEventAction = InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	tree.root.push_input(escape)
	await wait_frames(1)
	assert_false(dialog.visible, "Esc closes it")
	assert_true((_main.get_node("UI/Root/Center/Menu") as Control).visible, "back to the menu")


## The Random tab: requirements on rows, a seed, a load meter that says
## what could not be made, and Start asks for exactly that system.
func test_the_random_tab_makes_a_system_to_order() -> void:
	_main.call(&"start_new_system")
	await wait_frames(1)
	var dialog: NewSystemDialog = _main.get_node("UI/Root/Center/NewSystemDialog")
	dialog.select_tab(2)
	dialog.set_seed(4242)
	dialog.set_requirement(&"stars", 2)
	dialog.set_requirement(&"planets", 5)
	dialog.set_requirement(&"habitable", 1)
	assert_true(dialog.load_text().contains("%"), "a load meter: %s" % dialog.load_text())
	var asked: Array[Dictionary] = []
	dialog.started.connect(func(spec: Dictionary) -> void: asked.append(spec))
	dialog.start()
	var settings: Dictionary = asked[0]["random"]
	assert_eq(int(settings["seed"]), 4242, "with the seed")
	assert_eq(int(settings["stars"]), 2, "two stars")
	assert_eq(int(settings["planets"]), 5, "five planets")
	assert_true(bool(settings["habitable"]), "one in the habitable zone")
	dialog.set_requirement(&"planets", 12)
	dialog.set_requirement(&"stars", 4)
	assert_true(dialog.load_text().length() > 12, "what could not be made is said: %s" % dialog.load_text())


## The Code tab: a pasted code is read at once (what system, how many
## changes) and Start asks for it; anything else is refused with a reason.
func test_the_code_tab_starts_a_pasted_code() -> void:
	_main.call(&"start_new_system")
	await wait_frames(1)
	var dialog: NewSystemDialog = _main.get_node("UI/Root/Center/NewSystemDialog")
	dialog.select_tab(3)
	var asked: Array[Dictionary] = []
	dialog.started.connect(func(spec: Dictionary) -> void: asked.append(spec))
	dialog.set_code("not a code")
	assert_true(dialog.code_status().contains("not a system code"), "refused: %s" % dialog.code_status())
	dialog.start()
	assert_true(asked.is_empty(), "and nothing starts")
	var code: String = SystemCode.encode({"preset": "sirius"}, 26.9, [] as Array[Dictionary])
	dialog.set_code(code)
	assert_true(dialog.code_status().contains("Sirius"), "read: %s" % dialog.code_status())
	dialog.start()
	assert_eq(asked, [{"code": code}] as Array[Dictionary], "Start asks for it")


func test_settings_open_and_close_with_escape() -> void:
	_main.call(&"open_settings")
	await wait_frames(1)
	var panel: SettingsPanel = _main.get_node("UI/Root/Center/SettingsPanel")
	assert_true(panel.visible, "settings shown")
	assert_false((_main.get_node("UI/Root/Center/Menu") as Control).visible, "menu hidden")
	assert_eq(panel.rows().size(), 4, "language, display, vsync, updates")
	assert_true(panel.rows()[0].has_focus(), "first row focused")

	_press(&"ui_cancel")
	await wait_frames(1)
	assert_false(panel.visible, "Esc closes the settings")
	assert_true((_main.get_node("UI/Root/Center/Menu") as Control).visible, "menu back")
	assert_true((_main.get_node("UI/Root/Center/Menu/Settings") as Button).has_focus(), "focus back on Settings")


func test_language_row_switches_language_and_saves() -> void:
	_main.call(&"open_settings")
	await wait_frames(1)
	var language: SettingRow = (_main.get_node("UI/Root/Center/SettingsPanel") as SettingsPanel).rows()[0]
	assert_eq(language.value_text(), "English")
	language.step(1)
	await wait_frames(1)
	assert_eq(TranslationServer.get_locale(), "pt_PT")
	assert_eq(language.value_text(), "Português")
	assert_eq(tr("MENU_SETTINGS"), "Definições")
	var saved: GameSettings = GameSettings.new(SETTINGS_PATH)
	saved.read()
	assert_eq(saved.locale, "pt_PT", "choice saved")


func test_keyboard_changes_the_focused_setting() -> void:
	_main.call(&"open_settings")
	await wait_frames(1)
	var vsync: SettingRow = (_main.get_node("UI/Root/Center/SettingsPanel") as SettingsPanel).rows()[2]
	vsync.grab_focus()
	assert_true(_settings.vsync, "vsync on by default")
	_press(&"ui_right")
	await wait_frames(1)
	assert_false(_settings.vsync, "right arrow switched vsync off")
	assert_eq(vsync.value_text(), "VSYNC_OFF")
	_press(&"ui_left")
	await wait_frames(1)
	assert_true(_settings.vsync, "left arrow switched it back on")


func test_rows_follow_changes_made_elsewhere() -> void:
	_main.call(&"open_settings")
	await wait_frames(1)
	var display: SettingRow = (_main.get_node("UI/Root/Center/SettingsPanel") as SettingsPanel).rows()[1]
	assert_eq(display.value_text(), "DISPLAY_WINDOWED")
	_settings.change(&"fullscreen", true)
	assert_eq(display.value_text(), "DISPLAY_FULLSCREEN", "F11 shows up in the open settings")


func _press(action: StringName) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	tree.root.push_input(event)


func _remove_settings_file() -> void:
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))


func test_no_update_check_when_not_an_exported_game() -> void:
	var notice: UpdateNotice = _main.get_node("UI/Root/UpdateNotice")
	assert_false(notice.visible, "running from the editor or the tests, the game does not update itself")
	assert_eq(notice.updater.state, Updater.State.DISABLED)


func test_a_newer_build_is_offered_on_the_title_screen() -> void:
	var notice: UpdateNotice = _main.get_node("UI/Root/UpdateNotice")
	var updater: Updater = notice.updater
	updater.channel = UpdateChecker.Channel.TESTING
	updater.current_version = "0.2.0-dev.1"
	var reply: String = JSON.stringify([{
		"tag_name": "v0.2.0-dev.7", "draft": false, "prerelease": true, "body": "", "html_url": "https://example.org/r",
		"assets": [
			{"name": "PixelSpaceSandbox-v0.2.0-dev.7%s" % UpdateChecker.asset_suffix(), "size": 10, "browser_download_url": "https://example.org/a.zip"},
			{"name": "PixelSpaceSandbox-v0.2.0-dev.7%s.sha256" % UpdateChecker.asset_suffix(), "size": 10, "browser_download_url": "https://example.org/a.zip.sha256"},
		],
	}])
	updater.handle_releases(HTTPRequest.RESULT_SUCCESS, 200, reply)
	await wait_frames(1)
	assert_eq(updater.state, Updater.State.AVAILABLE)
	assert_true(notice.visible, "the notice shows")
	assert_true(notice.text().contains("0.2.0-dev.7"), "naming the new version: %s" % notice.text())
	assert_true(notice.action_button().visible, "with a button to update")
	updater.handle_releases(HTTPRequest.RESULT_CANT_CONNECT, 0, "")
	await wait_frames(1)
	assert_eq(updater.state, Updater.State.FAILED, "no connection")
	assert_true(notice.text().contains("no connection"), "is said plainly: %s" % notice.text())
	updater.handle_releases(HTTPRequest.RESULT_SUCCESS, 200, "[]")
	await wait_frames(1)
	assert_eq(updater.state, Updater.State.UP_TO_DATE)


## Changing the update channel while a new version downloads (the title
## screen checks again then) does not cut the download short.
func test_a_check_does_not_interrupt_a_download() -> void:
	var updater: Updater = (_main.get_node("UI/Root/UpdateNotice") as UpdateNotice).updater
	updater.channel = UpdateChecker.Channel.TESTING
	for busy: Updater.State in [Updater.State.DOWNLOADING, Updater.State.INSTALLING, Updater.State.RESTARTING]:
		updater.state = busy
		updater.check()
		assert_eq(updater.state, busy, "still %s" % Updater.State.keys()[busy])
	updater.state = Updater.State.DISABLED


## The longest update message, with its button, fits on screen in both
## languages without running into the version line.
func test_an_update_failure_fits_beside_the_version() -> void:
	var notice: UpdateNotice = _main.get_node("UI/Root/UpdateNotice")
	var version: Label = _main.get_node("UI/Root/VersionLabel")
	var updater: Updater = notice.updater
	updater.release = {"version": "0.2.0-dev.17", "page_url": "https://example.org/r"}
	updater.error_key = "UPDATE_ERROR_INSTALL"
	updater.state = Updater.State.FAILED
	var screen: Rect2 = Rect2(Vector2.ZERO, (_main.get_node("UI/Root") as Control).size)
	for locale: String in ["en", "pt_PT"]:
		TranslationServer.set_locale(locale)
		updater.state_changed.emit()
		await wait_frames(2)
		assert_true(notice.action_button().visible, "%s: with the button to the release page" % locale)
		var rect: Rect2 = notice.get_global_rect().merge(notice.action_button().get_global_rect())
		assert_true(screen.encloses(rect), "%s: on screen at %s" % [locale, rect])
		var text_width: float = version.get_theme_font(&"font").get_string_size(version.text, HORIZONTAL_ALIGNMENT_LEFT, -1, version.get_theme_font_size(&"font_size")).x
		var version_rect: Rect2 = Rect2(version.get_global_rect().end - Vector2(text_width, version.size.y), Vector2(text_width, version.size.y))
		assert_false(rect.intersects(version_rect), "%s: clear of the version (%s, %s)" % [locale, rect, version_rect])
		assert_true(notice.text().contains(tr("UPDATE_ERROR_INSTALL")), notice.text())
