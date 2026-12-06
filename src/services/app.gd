extends Node

## Application shell: scene routing, window/preferences, global overlay,
## backdrop, toasts and the settings dialog. Screens never manipulate windows
## or files themselves.

const VERSION := "1.0.0"
const BASE_WINDOW_SIZE := Vector2i(1280, 720)
const MIN_WINDOW_SIZE := Vector2i(960, 540)

enum Screen {
	MENU,
	SETUP,
	BOARD,
	QUESTION,
	RESULTS,
	EDITOR,
}

const SETTINGS_DIALOG_SCENE := preload("res://src/ui/dialogs/settings_dialog.tscn")
const TOAST_SCENE := preload("res://src/ui/components/toast.tscn")

const SCENES := {
	Screen.MENU: preload("res://src/ui/screens/menu/menu.tscn"),
	Screen.SETUP: preload("res://src/ui/screens/team_setup/team_setup.tscn"),
	Screen.BOARD: preload("res://src/ui/screens/board/board.tscn"),
	Screen.QUESTION: preload("res://src/ui/screens/question/question_screen.tscn"),
	Screen.RESULTS: preload("res://src/ui/screens/results/results.tscn"),
	Screen.EDITOR: preload("res://src/ui/screens/editor/editor.tscn"),
}

var settings: AppSettings

var _backdrop_color: ColorRect
var _ui_layer: CanvasLayer
var _toast_layer: CanvasLayer
var _transition_layer: CanvasLayer
var _transition_rect: ColorRect
var _settings_dialog: Control
var _toast: Control
var _transitioning: bool = false
var _active_screen: int = -1
var _queued_screen: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings = Saves.settings
	get_window().title = "justgame"
	get_window().min_size = MIN_WINDOW_SIZE
	_build_backdrop()
	_build_overlays()
	_apply_settings(true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		var is_f11 := key_event.keycode == KEY_F11
		var is_alt_enter := key_event.keycode == KEY_ENTER and key_event.alt_pressed
		if is_f11 or is_alt_enter:
			set_fullscreen(not settings.fullscreen)
			get_viewport().set_input_as_handled()


func goto(screen: Screen) -> void:
	if not SCENES.has(screen):
		return
	if _transitioning:
		if int(screen) != _active_screen:
			_queued_screen = int(screen)
		return
	_transitioning = true
	_active_screen = int(screen)
	_queued_screen = -1
	_transition_rect.visible = true
	_transition_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_transition_rect.modulate.a = 0.0

	var fade_in := create_tween()
	fade_in.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	fade_in.tween_property(_transition_rect, "modulate:a", 1.0, 0.1)
	await fade_in.finished

	var target_screen: int = _active_screen
	var hops := 0
	while hops < 4:
		hops += 1
		get_tree().change_scene_to_packed(SCENES[target_screen])
		await get_tree().process_frame
		await get_tree().process_frame
		if _queued_screen == -1 or _queued_screen == target_screen:
			break
		target_screen = _queued_screen
		_active_screen = target_screen
		_queued_screen = -1

	var fade_out := create_tween()
	fade_out.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fade_out.tween_property(_transition_rect, "modulate:a", 0.0, 0.12)
	await fade_out.finished

	_transition_rect.visible = false
	_transition_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transitioning = false
	_active_screen = -1

	if _queued_screen != -1:
		var next_screen: Screen = _queued_screen as Screen
		_queued_screen = -1
		goto(next_screen)


func goto_menu() -> void:
	goto(Screen.MENU)


func goto_setup() -> void:
	goto(Screen.SETUP)


func goto_board() -> void:
	goto(Screen.BOARD)


func goto_question() -> void:
	goto(Screen.QUESTION)


func goto_results() -> void:
	goto(Screen.RESULTS)


func goto_editor() -> void:
	goto(Screen.EDITOR)


func open_settings() -> void:
	if _settings_dialog == null:
		_settings_dialog = SETTINGS_DIALOG_SCENE.instantiate()
		_ui_layer.add_child(_settings_dialog)
	_settings_dialog.open()


func toast(message: String, kind: int = AppToast.Kind.INFO) -> void:
	if _toast != null:
		_toast.show_message(message, kind)


func set_fullscreen(enabled: bool) -> void:
	settings.fullscreen = enabled
	_apply_window_mode(true)
	Saves.save_settings()


func set_ui_scale(value: float) -> void:
	settings.ui_scale = clampf(value, AppSettings.MIN_UI_SCALE, AppSettings.MAX_UI_SCALE)
	get_window().content_scale_factor = settings.ui_scale
	Saves.schedule_settings_save()


func set_background_color(color: Color) -> void:
	settings.background_color = color
	_backdrop_color.color = color
	RenderingServer.set_default_clear_color(color)
	Saves.schedule_settings_save()


func reset_settings() -> void:
	settings.reset()
	_apply_settings(true)
	Saves.save_settings()


func _apply_settings(initial: bool) -> void:
	_backdrop_color.color = settings.background_color
	RenderingServer.set_default_clear_color(settings.background_color)
	get_window().content_scale_factor = settings.ui_scale
	_apply_window_mode(initial)


func _apply_window_mode(fit_when_windowed: bool) -> void:
	var window := get_window()
	if settings.fullscreen:
		if window.mode != Window.MODE_FULLSCREEN:
			window.mode = Window.MODE_FULLSCREEN
	else:
		var was_fullscreen := window.mode == Window.MODE_FULLSCREEN
		if was_fullscreen:
			window.mode = Window.MODE_WINDOWED
		if was_fullscreen or fit_when_windowed:
			_fit_window_to_screen()


func _fit_window_to_screen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var max_size := Vector2i(int(usable.size.x * 0.9), int(usable.size.y * 0.9))
	if max_size.x <= 0 or max_size.y <= 0:
		return
	var target := BASE_WINDOW_SIZE
	var factor := minf(
		float(max_size.x) / float(target.x),
		float(max_size.y) / float(target.y)
	)
	if factor < 1.0:
		target = Vector2i(roundi(target.x * factor), roundi(target.y * factor))
	window.size = target
	window.position = Vector2i(
		usable.position.x + (usable.size.x - target.x) / 2,
		usable.position.y + (usable.size.y - target.y) / 2
	)


func _build_backdrop() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BackdropLayer"
	layer.layer = -100
	add_child(layer)

	_backdrop_color = ColorRect.new()
	_backdrop_color.name = "BackdropColor"
	_backdrop_color.color = settings.background_color
	_backdrop_color.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_backdrop_color)
	_backdrop_color.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 0.045), Color(0, 0, 0, 0.30)])

	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 512
	gradient_texture.height = 512
	gradient_texture.fill = GradientTexture2D.FILL_RADIAL
	gradient_texture.fill_from = Vector2(0.5, 0.12)
	gradient_texture.fill_to = Vector2(1.15, 1.15)

	var glow := TextureRect.new()
	glow.name = "BackdropGlow"
	glow.texture = gradient_texture
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(glow)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _build_overlays() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "UILayer"
	_ui_layer.layer = 800
	add_child(_ui_layer)

	_toast_layer = CanvasLayer.new()
	_toast_layer.name = "ToastLayer"
	_toast_layer.layer = 850
	add_child(_toast_layer)

	_toast = TOAST_SCENE.instantiate()
	_toast_layer.add_child(_toast)

	_transition_layer = CanvasLayer.new()
	_transition_layer.name = "TransitionLayer"
	_transition_layer.layer = 1000
	add_child(_transition_layer)

	_transition_rect = ColorRect.new()
	_transition_rect.name = "TransitionRect"
	_transition_rect.color = Color("#0b0d14")
	_transition_rect.modulate.a = 0.0
	_transition_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transition_rect.visible = false
	_transition_layer.add_child(_transition_rect)
	_transition_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
