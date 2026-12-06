class_name PresentationService
extends Node

## Owns the native audience Window and its independent theme/content scale.
## The operator Window is never moved, resized or restyled by this service.
##
## Public API for App:
##   open(screen_index = -1, fullscreen = true) — create/show the audience view.
##       -1 selects the first monitor other than the operator monitor.
##   close() — hide the audience Window without destroying its state.
##   toggle() — toggle using the most recent screen/fullscreen arguments.
##   is_open() -> bool — whether the native audience Window is visible.
##   sync_from_state() — immediately mirror GameState into the audience view.
##
## A one-monitor system, or a target shared with the operator, always gets a
## windowed preview so the host controls remain reachable. Window close requests
## are routed back through App.set_presenter_enabled(false) when App is present.

const PRESENTER_SCENE: PackedScene = preload("res://src/ui/presenter/presenter.tscn")
const BASE_WINDOW_SIZE := Vector2i(1280, 720)
const MIN_WINDOW_SIZE := Vector2i(960, 540)
const PREVIEW_SCREEN_FRACTION := 0.86

var _window: Window = null
var _presenter: PresenterView = null
var _app: Node = null
var _requested_screen: int = AppSettings.DEFAULT_PRESENTER_SCREEN
var _requested_fullscreen: bool = true
var _host_screen: int = -1
var _content_scale: float = AppSettings.DEFAULT_PRESENTER_SCALE
var _palette: DesignPalette = DesignPalette.dark_palette()
var _display_timer: Timer = null
var _last_screen_count: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_app = get_node_or_null("/root/App")
	_connect_app_signals()
	_read_app_screen()
	_read_app_scale()
	_read_app_palette()
	_start_display_monitor()
	_connect_state_signals()


## The audience window is a session action, not a startup preference: it opens
## when a game starts on a second display, and the host can toggle it with F10.
func _connect_state_signals() -> void:
	var state: Node = get_node_or_null("/root/GameState")
	if state != null and not state.is_connected("session_started", _on_session_started):
		state.connect("session_started", _on_session_started)


func _on_session_started(_session: GameSession) -> void:
	_auto_open_if_needed()


func _session_active() -> bool:
	var state: Node = get_node_or_null("/root/GameState")
	if state == null:
		return false
	if state.has_method("has_active_session"):
		return bool(state.call("has_active_session"))
	return state.get("session") != null


func open(screen_index: int = AppSettings.DEFAULT_PRESENTER_SCREEN, fullscreen: bool = true) -> void:
	_requested_screen = screen_index
	_requested_fullscreen = fullscreen
	_ensure_window()
	_window.visible = true
	_read_app_scale()
	_read_app_palette()
	_apply_window_placement()
	_presenter.set_host_screen(_host_screen)
	_apply_background()
	_window.visible = true
	## The presenter scene may not be ready yet (opened mid-question), so sync
	## once more after it has entered the tree.
	_presenter.sync_from_state.call_deferred()
	_presenter.sync_from_state()


func close() -> void:
	if _window != null and is_instance_valid(_window):
		_window.visible = false


func toggle() -> void:
	if is_open():
		close()
	else:
		open(_requested_screen, _requested_fullscreen)


func is_open() -> bool:
	return _window != null and is_instance_valid(_window) and _window.visible


func sync_from_state() -> void:
	if _presenter != null and is_instance_valid(_presenter):
		_presenter.sync_from_state()


func _ensure_window() -> void:
	if _window != null and is_instance_valid(_window):
		return

	_window = Window.new()
	_window.name = "PresentationWindow"
	_window.title = "justgame — экран зрителей"
	_window.visible = false
	_window.min_size = MIN_WINDOW_SIZE
	_window.size = BASE_WINDOW_SIZE
	_window.content_scale_size = BASE_WINDOW_SIZE
	_window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	_window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	_window.content_scale_factor = _content_scale
	_window.disable_3d = true
	_window.set_flag(Window.FLAG_NO_FOCUS, true)
	_window.close_requested.connect(_on_window_close_requested)
	add_child(_window)

	_presenter = PRESENTER_SCENE.instantiate() as PresenterView
	_window.add_child(_presenter)
	_presenter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_presenter.set_host_screen(_host_screen)
	_apply_background()
	_apply_palette()


func _apply_window_placement() -> void:
	if _window == null or not is_instance_valid(_window):
		return

	_window.mode = Window.MODE_WINDOWED
	if DisplayServer.get_name() == "headless":
		_window.size = BASE_WINDOW_SIZE
		_window.position = Vector2i.ZERO
		return

	var screen_count: int = DisplayServer.get_screen_count()
	if screen_count <= 0:
		_window.size = BASE_WINDOW_SIZE
		return

	var operator_screen: int = DisplayServer.window_get_current_screen()
	var target_screen: int = _resolve_target_screen(screen_count, operator_screen)
	var shared_with_operator: bool = target_screen == operator_screen
	var use_fullscreen: bool = _requested_fullscreen and screen_count > 1 and not shared_with_operator

	_window.current_screen = target_screen
	if use_fullscreen:
		## A child Window enters real fullscreen inconsistently when it is still
		## hidden or flagged no-focus, so cover the whole screen borderless: no
		## title bar, no taskbar, exact screen size. Order matters: screen first,
		## then geometry, then mode, or Windows re-centres the window.
		_window.borderless = true
		_window.current_screen = target_screen
		_window.mode = Window.MODE_WINDOWED
		_window.position = DisplayServer.screen_get_position(target_screen)
		_window.size = DisplayServer.screen_get_size(target_screen)
		## Without this the Windows taskbar still paints over the borderless window.
		_window.set_flag(Window.FLAG_ALWAYS_ON_TOP, true)
		return

	_window.borderless = false
	_window.set_flag(Window.FLAG_ALWAYS_ON_TOP, false)

	var usable: Rect2i = DisplayServer.screen_get_usable_rect(target_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		usable = Rect2i(DisplayServer.screen_get_position(target_screen), DisplayServer.screen_get_size(target_screen))
	var preview_size := _preview_size(usable.size, screen_count == 1 or shared_with_operator)
	_window.size = preview_size
	_window.position = usable.position + (usable.size - preview_size) / 2


func _resolve_target_screen(screen_count: int, operator_screen: int) -> int:
	if _requested_screen >= 0 and _requested_screen < screen_count:
		return _requested_screen
	if screen_count > 1:
		for index in screen_count:
			if index != operator_screen:
				return index
	return clampi(operator_screen, 0, screen_count - 1)


func _preview_size(available: Vector2i, compact_preview: bool) -> Vector2i:
	var desired := Vector2(BASE_WINDOW_SIZE)
	if compact_preview:
		desired *= PREVIEW_SCREEN_FRACTION
	var minimum := Vector2(MIN_WINDOW_SIZE)
	var fitted := Vector2(
		clampf(desired.x, minf(minimum.x, float(available.x)), float(maxi(1, available.x))),
		clampf(desired.y, minf(minimum.y, float(available.y)), float(maxi(1, available.y)))
	)
	return Vector2i(roundi(fitted.x), roundi(fitted.y))


func _connect_app_signals() -> void:
	if _app == null:
		return
	_connect_app_signal(&"presenter_toggle_requested", _on_presenter_toggle_requested)
	_connect_app_signal(&"settings_changed", _on_app_settings_changed)
	_connect_app_signal(&"theme_changed", _on_app_theme_changed)
	_connect_app_signal(&"screen_changed", _on_host_screen_changed)


func _connect_app_signal(signal_name: StringName, callback: Callable) -> void:
	if _app != null and not _app.is_connected(signal_name, callback):
		_app.connect(signal_name, callback)


## Pure decision used by the runtime and by the gate suite: the audience window
## should appear by itself only while a game is running and a second display is
## present. Nothing about it is persisted.
static func should_auto_open(screen_count: int, session_active: bool) -> bool:
	return session_active and screen_count > 1


## Opens the audience window automatically only while a game is running and a
## second display exists. Nothing about this is persisted.
func _auto_open_if_needed() -> void:
	if is_open():
		return
	var state_active := _session_active()
	if not should_auto_open(DisplayServer.get_screen_count(), state_active):
		return
	var settings: AppSettings = _app_settings()
	if settings == null:
		return
	open(settings.presenter_screen, settings.presenter_fullscreen)


## Cheap poll: a display plugged in or removed mid-session should open or close
## the audience window without the host touching settings.
func _start_display_monitor() -> void:
	if _display_timer != null and is_instance_valid(_display_timer):
		return
	_display_timer = Timer.new()
	_display_timer.name = "DisplayMonitor"
	_display_timer.wait_time = 1.5
	_display_timer.one_shot = false
	_display_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_display_timer.timeout.connect(_on_display_tick)
	add_child(_display_timer)
	_display_timer.start()


func _on_display_tick() -> void:
	var screens := DisplayServer.get_screen_count()
	if screens == _last_screen_count:
		return
	_last_screen_count = screens
	## Re-place an open window first: a full-screen borderless window on a
	## removed monitor must become a preview, and a preview must full-screen a
	## newly connected one.
	if is_open():
		_apply_window_placement()
	if screens > 1:
		if _session_active():
			_auto_open_if_needed()
		return
	var settings: AppSettings = _app_settings()
	## On a single display an automatic window is pointless; a manual one stays
	## as a windowed preview so the host can rehearse.
	if is_open() and settings != null and not settings.presenter_enabled:
		close()


func _open_from_settings() -> void:
	if not _presenter_enabled_in_settings():
		return
	var settings: AppSettings = _app_settings()
	if settings != null:
		open(settings.presenter_screen, settings.presenter_fullscreen)
	else:
		open()


func _on_presenter_toggle_requested() -> void:
	if _presenter_enabled_in_settings():
		_open_from_settings()
	else:
		close()


func _on_app_settings_changed() -> void:
	_read_app_scale()
	_read_app_palette()
	if not is_open():
		return
	var settings: AppSettings = _app_settings()
	if settings != null:
		_requested_screen = settings.presenter_screen
		_requested_fullscreen = settings.presenter_fullscreen
	_apply_window_placement()
	_apply_background()
	sync_from_state()


func _on_app_theme_changed(palette: DesignPalette) -> void:
	_palette = palette if palette != null else DesignPalette.dark_palette()
	_apply_palette()


func _on_host_screen_changed(screen: int) -> void:
	_host_screen = screen
	if _presenter != null and is_instance_valid(_presenter):
		_presenter.set_host_screen(screen)


func _on_window_close_requested() -> void:
	close()
	if _app != null and _app.has_method("set_presenter_enabled"):
		_app.call("set_presenter_enabled", false)


func _read_app_screen() -> void:
	## App.Screen values intentionally match the presenter stage constants
	## (BOARD=2, QUESTION=3, RESULTS=4), so the operator screen tells the
	## audience view which stage to show when it is opened mid-game.
	if _app != null and _app.has_method("get_active_screen"):
		_host_screen = int(_app.call("get_active_screen"))


func _read_app_scale() -> void:
	if _app != null and _app.has_method("get_presenter_scale"):
		_content_scale = clampf(
			float(_app.call("get_presenter_scale")),
			AppSettings.MIN_PRESENTER_SCALE,
			AppSettings.MAX_PRESENTER_SCALE
		)
	else:
		var settings: AppSettings = _app_settings()
		if settings != null:
			_content_scale = clampf(
				settings.presenter_scale,
				AppSettings.MIN_PRESENTER_SCALE,
				AppSettings.MAX_PRESENTER_SCALE
			)
	if _window != null and is_instance_valid(_window):
		_window.content_scale_factor = _content_scale


func _read_app_palette() -> void:
	if _app != null:
		var raw_palette: Variant = _app.get("current_palette")
		if raw_palette is DesignPalette:
			_palette = raw_palette as DesignPalette
		else:
			_palette = DesignPalette.palette_for()
	else:
		_palette = DesignPalette.dark_palette()
	_apply_palette()


func _apply_background() -> void:
	if _presenter == null or not is_instance_valid(_presenter):
		return
	if not _presenter.has_method("set_background"):
		return
	var settings: AppSettings = _app_settings()
	var texture: Texture2D = null
	var dim := 0.5
	if settings != null and not settings.background_image.strip_edges().is_empty():
		var saves: Node = get_node_or_null("/root/Saves")
		if saves != null and saves.has_method("load_background_texture"):
			texture = saves.call("load_background_texture", settings.background_image) as Texture2D
		dim = maxf(settings.background_dim, 0.5)
	_presenter.call("set_background", texture, dim)
func _apply_palette() -> void:
	if _window != null and is_instance_valid(_window):
		_window.theme = ThemeFactory.build(_palette)
	if _presenter != null and is_instance_valid(_presenter):
		_presenter.apply_palette(_palette)


func _app_settings() -> AppSettings:
	if _app == null:
		return null
	var raw_settings: Variant = _app.get("settings")
	return raw_settings as AppSettings if raw_settings is AppSettings else null


func _presenter_enabled_in_settings() -> bool:
	var settings: AppSettings = _app_settings()
	return settings != null and settings.presenter_enabled
