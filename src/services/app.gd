extends Node

## Application shell: scene routing, adaptive theming, backdrop image/dimming,
## window geometry memory, drag-and-drop, global hotkeys, toasts, and settings.
## Screens never manipulate windows or files directly.

signal screen_changed(screen: Screen)
signal theme_changed(palette: DesignPalette)
signal settings_changed()
signal files_dropped(paths: PackedStringArray)
signal presenter_toggle_requested()

const VERSION := "1.0.0"
const BASE_WINDOW_SIZE := Vector2i(1280, 720)
const MIN_WINDOW_SIZE := Vector2i(960, 540)
const THEME_REBUILD_DEBOUNCE_SEC := 0.06
const WINDOW_GEOMETRY_DEBOUNCE_SEC := 0.5
const REDUCED_MOTION_FADE_SEC := 0.02
const FADE_IN_SEC := 0.10
const FADE_OUT_SEC := 0.12
const DEFAULT_PRESENTER_SCALE := 1.2
const MIN_PRESENTER_SCALE := 0.8
const MAX_PRESENTER_SCALE := 2.0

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
var current_palette: DesignPalette = DesignPalette.dark_palette()
var presenter_service: Node = null

var _backdrop_color: ColorRect
var _backdrop_image: TextureRect
var _backdrop_dim: ColorRect
var _backdrop_vignette: TextureRect
var _ui_layer: CanvasLayer
var _toast_layer: CanvasLayer
var _transition_layer: CanvasLayer
var _transition_rect: ColorRect
var _settings_dialog: Control
var _active_lightbox: Control
var _toast: Control
var _theme_rebuild_timer: Timer
var _window_geometry_timer: Timer
var _transitioning: bool = false
var _suppress_geometry_capture: bool = false
var _current_screen: Screen = Screen.MENU
var _active_screen: int = -1
var _queued_screen: int = -1
var _presenter_scale_fallback: float = DEFAULT_PRESENTER_SCALE


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings = Saves.settings
	var window := get_window()
	window.title = "justgame"
	window.min_size = MIN_WINDOW_SIZE

	_build_timers()
	_build_backdrop()
	_build_overlays()
	_build_presenter()
	_connect_window_signals()
	_apply_settings(true)
	_hint_second_screen.call_deferred()


## Suggests the audience window when a second display is present, without
## turning it on: the host decides, and the state is never persisted.
func _hint_second_screen() -> void:
	if DisplayServer.get_screen_count() > 1:
		toast("Подключён второй экран: F10 откроет экран зрителей")


## The presenter service owns its own native Window and subscribes to App and
## GameState signals itself. App only has to create it; creation must happen
## before _apply_settings so an enabled presenter restores with the right theme.
func _build_presenter() -> void:
	if presenter_service != null and is_instance_valid(presenter_service):
		return
	presenter_service = PresentationService.new()
	presenter_service.name = "PresentationService"
	add_child(presenter_service)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_capture_window_geometry(true)


func _input(event: InputEvent) -> void:
	if _transitioning:
		if (
			event is InputEventKey
			or event is InputEventMouseButton
			or event is InputEventJoypadButton
			or event is InputEventJoypadMotion
			or event is InputEventScreenTouch
		):
			get_viewport().set_input_as_handled()
			return


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		var is_f11 := key_event.keycode == KEY_F11
		var is_alt_enter := key_event.keycode == KEY_ENTER and key_event.alt_pressed
		if is_f11 or is_alt_enter:
			set_fullscreen(not settings.fullscreen)
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_F10:
			toggle_presenter()
			get_viewport().set_input_as_handled()
			return


func is_transitioning() -> bool:
	return _transitioning


func is_settings_open() -> bool:
	return _settings_dialog != null and is_instance_valid(_settings_dialog) and _settings_dialog.visible


func get_active_screen() -> Screen:
	return _current_screen


func register_lightbox(lightbox: Control) -> void:
	_active_lightbox = lightbox


func close_lightbox() -> void:
	if _active_lightbox != null and is_instance_valid(_active_lightbox):
		if _active_lightbox.visible:
			if _active_lightbox.has_method("close"):
				_active_lightbox.call("close")
			else:
				_active_lightbox.visible = false
	for node in get_tree().get_nodes_in_group("lightbox"):
		if node is Control and (node as Control).visible:
			if node.has_method("close"):
				node.call("close")
			else:
				(node as Control).visible = false


func goto(screen: Screen) -> void:
	if not SCENES.has(screen):
		return
	if _transitioning:
		if int(screen) != _active_screen:
			_queued_screen = int(screen)
		return

	close_settings()
	close_lightbox()

	_transitioning = true
	_active_screen = int(screen)
	_queued_screen = -1
	_transition_rect.color = current_palette.bg
	_transition_rect.visible = true
	_transition_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_transition_rect.modulate.a = 0.0

	var reduced := settings != null and settings.reduced_motion
	var in_duration := REDUCED_MOTION_FADE_SEC if reduced else FADE_IN_SEC
	var out_duration := REDUCED_MOTION_FADE_SEC if reduced else FADE_OUT_SEC

	var fade_in := DesignTokens.create_tween(self)
	fade_in.tween_property(_transition_rect, "modulate:a", 1.0, in_duration)
	await fade_in.finished

	var target_screen: int = _active_screen
	var hops := 0
	while hops < 4:
		hops += 1
		get_tree().change_scene_to_packed(SCENES[target_screen])
		_current_screen = target_screen as Screen
		await get_tree().process_frame
		await get_tree().process_frame
		screen_changed.emit(_current_screen)
		if _queued_screen == -1 or _queued_screen == target_screen:
			break
		target_screen = _queued_screen
		_active_screen = target_screen
		_queued_screen = -1

	var fade_out := DesignTokens.create_tween(self)
	fade_out.tween_property(_transition_rect, "modulate:a", 0.0, out_duration)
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
	if _settings_dialog == null or not is_instance_valid(_settings_dialog):
		_settings_dialog = SETTINGS_DIALOG_SCENE.instantiate()
		_ui_layer.add_child(_settings_dialog)
	_settings_dialog.call("open")


func close_settings() -> void:
	if _settings_dialog != null and is_instance_valid(_settings_dialog) and _settings_dialog.visible:
		_settings_dialog.call("close")


func toast(message: String, kind: int = AppToast.Kind.INFO) -> void:
	if _toast != null and is_instance_valid(_toast):
		_toast.call("show_message", message, kind)


func set_fullscreen(enabled: bool) -> void:
	if not enabled and settings.fullscreen:
		# Leaving fullscreen will restore saved windowed geometry.
		pass
	elif enabled and not settings.fullscreen:
		_capture_window_geometry(false)
	settings.fullscreen = enabled
	_apply_window_mode(true)
	Saves.save_settings()
	settings_changed.emit()


func set_ui_scale(value: float) -> void:
	settings.ui_scale = clampf(value, AppSettings.MIN_UI_SCALE, AppSettings.MAX_UI_SCALE)
	get_window().content_scale_factor = settings.ui_scale
	Saves.schedule_settings_save()
	settings_changed.emit()


func set_theme_mode(mode: String) -> void:
	var cleaned := mode.strip_edges().to_lower()
	match cleaned:
		AppSettings.THEME_MODE_AUTO, AppSettings.THEME_MODE_DARK, AppSettings.THEME_MODE_LIGHT:
			settings.theme_mode = cleaned
		_:
			settings.theme_mode = AppSettings.DEFAULT_THEME_MODE
	_rebuild_theme_now()
	Saves.save_settings()
	settings_changed.emit()


func set_accent_color(color: Color) -> void:
	settings.accent_color = Color(color.r, color.g, color.b, 1.0)
	_schedule_theme_rebuild()
	Saves.schedule_settings_save()
	settings_changed.emit()


func set_panel_opacity(value: float) -> void:
	settings.panel_opacity = clampf(value, AppSettings.MIN_PANEL_OPACITY, AppSettings.MAX_PANEL_OPACITY)
	_schedule_theme_rebuild()
	Saves.schedule_settings_save()
	settings_changed.emit()


func set_background_color(color: Color) -> void:
	settings.background_color = Color(color.r, color.g, color.b, 1.0)
	var preview_palette := _resolve_palette()
	_backdrop_color.color = preview_palette.bg
	RenderingServer.set_default_clear_color(preview_palette.bg)
	_schedule_theme_rebuild()
	Saves.schedule_settings_save()
	settings_changed.emit()


func set_background_image_from_path(source_path: String) -> OperationResult:
	var previous: String = settings.background_image
	var result: OperationResult = Saves.import_background(source_path)
	if not result.ok:
		return result
	var filename: String = str(result.data)
	settings.background_image = filename
	_apply_backdrop_image()
	_rebuild_theme_now()
	Saves.save_settings()
	## Content-addressed backgrounds would otherwise pile up on every change.
	if not previous.is_empty() and previous != filename:
		Saves.delete_background(previous)
	settings_changed.emit()
	return result


func clear_background_image() -> void:
	var previous: String = settings.background_image
	settings.background_image = ""
	_apply_backdrop_image()
	_apply_backdrop_appearance()
	Saves.save_settings()
	if not previous.is_empty():
		Saves.delete_background(previous)
	settings_changed.emit()


func set_background_dim(value: float) -> void:
	settings.background_dim = clampf(value, AppSettings.MIN_BACKGROUND_DIM, AppSettings.MAX_BACKGROUND_DIM)
	_apply_backdrop_appearance()
	Saves.schedule_settings_save()
	settings_changed.emit()


func set_reduced_motion(enabled: bool) -> void:
	settings.reduced_motion = enabled
	Saves.save_settings()
	settings_changed.emit()


func set_presenter_enabled(enabled: bool) -> void:
	settings.presenter_enabled = enabled
	## Runtime only: the audience window is never restored from settings on the
	## next launch. Placement preferences (screen, scale) are still remembered.
	presenter_toggle_requested.emit()
	settings_changed.emit()


func toggle_presenter() -> void:
	## Base the toggle on what is actually on screen: the window can be opened
	## automatically without flipping presenter_enabled, and F10 must close it
	## on the first press.
	var open_now := false
	if presenter_service != null and is_instance_valid(presenter_service):
		if presenter_service.has_method("is_open"):
			open_now = bool(presenter_service.call("is_open"))
	set_presenter_enabled(not open_now)


func set_presenter_screen(screen_index: int) -> void:
	settings.presenter_screen = clampi(
		screen_index,
		AppSettings.DEFAULT_PRESENTER_SCREEN,
		AppSettings.MAX_PRESENTER_SCREEN
	)
	Saves.save_settings()
	settings_changed.emit()


func set_presenter_fullscreen(enabled: bool) -> void:
	settings.presenter_fullscreen = enabled
	Saves.save_settings()
	settings_changed.emit()


func set_presenter_scale(value: float) -> void:
	var clamped := clampf(value, MIN_PRESENTER_SCALE, MAX_PRESENTER_SCALE)
	_presenter_scale_fallback = clamped
	if settings != null and "presenter_scale" in settings:
		settings.set("presenter_scale", clamped)
	Saves.schedule_settings_save()
	settings_changed.emit()


func get_presenter_scale() -> float:
	if settings != null and "presenter_scale" in settings:
		var raw: Variant = settings.get("presenter_scale")
		if typeof(raw) == TYPE_FLOAT or typeof(raw) == TYPE_INT:
			return clampf(float(raw), MIN_PRESENTER_SCALE, MAX_PRESENTER_SCALE)
	return _presenter_scale_fallback


func reset_settings() -> void:
	var was_presenter := settings.presenter_enabled
	_presenter_scale_fallback = DEFAULT_PRESENTER_SCALE
	settings.reset()
	_apply_settings(true)
	Saves.save_settings()
	if was_presenter != settings.presenter_enabled:
		presenter_toggle_requested.emit()
	settings_changed.emit()


func open_storage_folder() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var path: String = Saves.storage_path
	if not path.is_empty():
		OS.shell_open(path)


func get_monitor_list() -> Array[Dictionary]:
	var monitors: Array[Dictionary] = []
	var count: int = DisplayServer.get_screen_count()
	for i in count:
		var scr_size: Vector2i = DisplayServer.screen_get_size(i)
		var scr_pos: Vector2i = DisplayServer.screen_get_position(i)
		monitors.append({
			"index": i,
			"name": "Монитор %d (%d×%d)" % [i + 1, scr_size.x, scr_size.y],
			"size": scr_size,
			"position": scr_pos,
		})
	return monitors


func _apply_settings(initial: bool) -> void:
	get_window().content_scale_factor = settings.ui_scale
	_apply_backdrop_image()
	_rebuild_theme_now()
	_apply_window_mode(initial)


func _resolve_palette() -> DesignPalette:
	if settings == null:
		return DesignPalette.dark_palette()
	return DesignPalette.palette_for(
		settings.theme_mode,
		settings.background_color,
		settings.accent_color,
		settings.panel_opacity
	)


func _schedule_theme_rebuild() -> void:
	if _theme_rebuild_timer != null and is_instance_valid(_theme_rebuild_timer) and is_inside_tree():
		_theme_rebuild_timer.start(THEME_REBUILD_DEBOUNCE_SEC)
	else:
		_rebuild_theme_now()


func _rebuild_theme_now() -> void:
	if _theme_rebuild_timer != null and is_instance_valid(_theme_rebuild_timer):
		_theme_rebuild_timer.stop()
	current_palette = _resolve_palette()
	var built_theme: Theme = ThemeFactory.build(current_palette)
	var window := get_window()
	if window != null:
		window.theme = built_theme
	_apply_backdrop_appearance()
	if _transition_rect != null:
		_transition_rect.color = current_palette.bg
	RenderingServer.set_default_clear_color(current_palette.bg)
	theme_changed.emit(current_palette)


func _apply_backdrop_image() -> void:
	if _backdrop_image == null:
		return
	var filename: String = settings.background_image.strip_edges() if settings != null else ""
	if filename.is_empty():
		_backdrop_image.texture = null
		_backdrop_image.visible = false
		return
	var tex: Texture2D = Saves.load_background_texture(filename)
	if tex != null:
		_backdrop_image.texture = tex
		_backdrop_image.visible = true
	else:
		_backdrop_image.texture = null
		_backdrop_image.visible = false


func _apply_backdrop_appearance() -> void:
	if _backdrop_color != null:
		_backdrop_color.color = current_palette.bg

	var has_image := _backdrop_image != null and _backdrop_image.visible and _backdrop_image.texture != null
	if _backdrop_dim != null:
		if has_image:
			## A photo behind text needs a real scrim: the user slider can only
			## make it darker, never bright enough to hurt readability.
			var requested_dim := settings.background_dim if settings != null else AppSettings.DEFAULT_BACKGROUND_DIM
			var dim_alpha := clampf(
				maxf(requested_dim, 0.5),
				AppSettings.MIN_BACKGROUND_DIM,
				AppSettings.MAX_BACKGROUND_DIM
			)
			if current_palette.dark:
				_backdrop_dim.color = Color(0.0, 0.0, 0.0, dim_alpha)
			else:
				_backdrop_dim.color = Color(1.0, 1.0, 1.0, dim_alpha * 0.85)
			_backdrop_dim.visible = true
		else:
			_backdrop_dim.color = Color(0.0, 0.0, 0.0, 0.0)
			_backdrop_dim.visible = false

	if _backdrop_vignette != null:
		_backdrop_vignette.visible = (not has_image) and current_palette.dark


func _apply_window_mode(restore_when_windowed: bool) -> void:
	var window := get_window()
	if settings.fullscreen:
		if window.mode != Window.MODE_FULLSCREEN:
			_suppress_geometry_capture = true
			window.mode = Window.MODE_FULLSCREEN
			call_deferred("_end_suppress_geometry_capture")
	else:
		var was_fullscreen := window.mode == Window.MODE_FULLSCREEN
		if was_fullscreen:
			_suppress_geometry_capture = true
			window.mode = Window.MODE_WINDOWED
			call_deferred("_end_suppress_geometry_capture")
		if was_fullscreen or restore_when_windowed:
			_restore_window_geometry()


func _restore_window_geometry() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	if window == null:
		return

	var saved_size := settings.window_size
	var saved_pos := settings.window_position
	var has_saved_pos := saved_pos != AppSettings.DEFAULT_WINDOW_POSITION

	var screen_idx := -1
	if has_saved_pos:
		var center_pt := saved_pos + saved_size / 2
		screen_idx = _find_screen_for_point(center_pt)
		if screen_idx == -1:
			screen_idx = _find_screen_for_point(saved_pos)

	if screen_idx == -1:
		_fit_window_to_screen(saved_size)
		return

	var usable := DisplayServer.screen_get_usable_rect(screen_idx)
	if usable.size.x <= 0 or usable.size.y <= 0:
		_fit_window_to_screen(saved_size)
		return

	var target_size := Vector2i(
		clampi(saved_size.x, MIN_WINDOW_SIZE.x, maxi(MIN_WINDOW_SIZE.x, usable.size.x)),
		clampi(saved_size.y, MIN_WINDOW_SIZE.y, maxi(MIN_WINDOW_SIZE.y, usable.size.y))
	)
	var max_x := maxi(usable.position.x, usable.position.x + usable.size.x - target_size.x)
	var max_y := maxi(usable.position.y, usable.position.y + usable.size.y - target_size.y)
	var target_pos := Vector2i(
		clampi(saved_pos.x, usable.position.x, max_x),
		clampi(saved_pos.y, usable.position.y, max_y)
	)

	_suppress_geometry_capture = true
	window.size = target_size
	window.position = target_pos
	call_deferred("_end_suppress_geometry_capture")


func _find_screen_for_point(point: Vector2i) -> int:
	var count := DisplayServer.get_screen_count()
	for i in count:
		var usable := DisplayServer.screen_get_usable_rect(i)
		if usable.has_point(point):
			return i
	return -1


func _fit_window_to_screen(preferred_size: Vector2i = BASE_WINDOW_SIZE) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var max_size := Vector2i(int(usable.size.x * 0.9), int(usable.size.y * 0.9))
	if max_size.x <= 0 or max_size.y <= 0:
		return
	var target := preferred_size
	if target.x < MIN_WINDOW_SIZE.x or target.y < MIN_WINDOW_SIZE.y:
		target = BASE_WINDOW_SIZE
	var factor := minf(
		float(max_size.x) / float(target.x),
		float(max_size.y) / float(target.y)
	)
	if factor < 1.0:
		target = Vector2i(roundi(target.x * factor), roundi(target.y * factor))
	_suppress_geometry_capture = true
	window.size = target
	window.position = Vector2i(
		usable.position.x + (usable.size.x - target.x) / 2,
		usable.position.y + (usable.size.y - target.y) / 2
	)
	call_deferred("_end_suppress_geometry_capture")


func _end_suppress_geometry_capture() -> void:
	_suppress_geometry_capture = false


func _on_window_geometry_changed() -> void:
	if DisplayServer.get_name() == "headless" or _suppress_geometry_capture:
		return
	if settings == null or settings.fullscreen:
		return
	var window := get_window()
	if window == null or window.mode != Window.MODE_WINDOWED:
		return
	if _window_geometry_timer != null and is_instance_valid(_window_geometry_timer):
		_window_geometry_timer.start(WINDOW_GEOMETRY_DEBOUNCE_SEC)


func _on_window_geometry_timeout() -> void:
	_capture_window_geometry(false)


func _capture_window_geometry(flush_immediately: bool) -> void:
	if DisplayServer.get_name() == "headless" or _suppress_geometry_capture:
		return
	if settings == null or settings.fullscreen:
		return
	var window := get_window()
	if window == null or window.mode != Window.MODE_WINDOWED:
		return
	var win_size := window.size
	var win_pos := window.position
	if win_size.x < MIN_WINDOW_SIZE.x or win_size.y < MIN_WINDOW_SIZE.y:
		return
	var clamped_size := Vector2i(
		clampi(win_size.x, AppSettings.MIN_WINDOW_SIZE.x, AppSettings.MAX_WINDOW_SIZE.x),
		clampi(win_size.y, AppSettings.MIN_WINDOW_SIZE.y, AppSettings.MAX_WINDOW_SIZE.y)
	)
	var clamped_pos := Vector2i(
		clampi(win_pos.x, -AppSettings.MAX_WINDOW_COORD, AppSettings.MAX_WINDOW_COORD),
		clampi(win_pos.y, -AppSettings.MAX_WINDOW_COORD, AppSettings.MAX_WINDOW_COORD)
	)
	if settings.window_size != clamped_size or settings.window_position != clamped_pos:
		settings.window_size = clamped_size
		settings.window_position = clamped_pos
		if flush_immediately:
			Saves.save_settings()
		else:
			Saves.schedule_settings_save()


func _connect_window_signals() -> void:
	var window := get_window()
	if window == null:
		return
	window.size_changed.connect(_on_window_geometry_changed)
	window.focus_exited.connect(_on_window_geometry_changed)
	window.files_dropped.connect(_on_window_files_dropped)


func _on_window_files_dropped(paths: PackedStringArray) -> void:
	if paths.is_empty():
		return
	files_dropped.emit(paths)


func _build_timers() -> void:
	_theme_rebuild_timer = Timer.new()
	_theme_rebuild_timer.name = "ThemeRebuildTimer"
	_theme_rebuild_timer.one_shot = true
	_theme_rebuild_timer.wait_time = THEME_REBUILD_DEBOUNCE_SEC
	_theme_rebuild_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_theme_rebuild_timer.timeout.connect(_rebuild_theme_now)
	add_child(_theme_rebuild_timer)

	_window_geometry_timer = Timer.new()
	_window_geometry_timer.name = "WindowGeometryTimer"
	_window_geometry_timer.one_shot = true
	_window_geometry_timer.wait_time = WINDOW_GEOMETRY_DEBOUNCE_SEC
	_window_geometry_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_window_geometry_timer.timeout.connect(_on_window_geometry_timeout)
	add_child(_window_geometry_timer)


func _build_backdrop() -> void:
	var layer := CanvasLayer.new()
	layer.name = "BackdropLayer"
	layer.layer = -100
	add_child(layer)

	_backdrop_color = ColorRect.new()
	_backdrop_color.name = "BackdropColor"
	_backdrop_color.color = current_palette.bg
	_backdrop_color.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_backdrop_color)
	_backdrop_color.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_backdrop_image = TextureRect.new()
	_backdrop_image.name = "BackdropImage"
	_backdrop_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_backdrop_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_image.visible = false
	layer.add_child(_backdrop_image)
	_backdrop_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_backdrop_dim = ColorRect.new()
	_backdrop_dim.name = "BackdropDim"
	_backdrop_dim.color = Color(0.0, 0.0, 0.0, 0.0)
	_backdrop_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_dim.visible = false
	layer.add_child(_backdrop_dim)
	_backdrop_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	gradient.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.02), Color(0.0, 0.0, 0.0, 0.16)])

	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.width = 512
	gradient_texture.height = 512
	gradient_texture.fill = GradientTexture2D.FILL_RADIAL
	gradient_texture.fill_from = Vector2(0.5, 0.18)
	gradient_texture.fill_to = Vector2(1.15, 1.15)

	_backdrop_vignette = TextureRect.new()
	_backdrop_vignette.name = "BackdropVignette"
	_backdrop_vignette.texture = gradient_texture
	_backdrop_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	_backdrop_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_backdrop_vignette)
	_backdrop_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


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
	_transition_rect.color = current_palette.bg
	_transition_rect.modulate.a = 0.0
	_transition_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transition_rect.visible = false
	_transition_layer.add_child(_transition_rect)
	_transition_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
