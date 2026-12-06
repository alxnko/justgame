extends Control

## Global Quiet Stage settings overlay, instantiated and owned by App.
## Strict presentation layer: delegates all persistence and window actions to App/Saves.

const ACCENT_SWATCHES: Array[Dictionary] = [
	{"name": "Янтарный", "color": Color("#F5B544")},
	{"name": "Изумрудный", "color": Color("#57C99B")},
	{"name": "Небесный", "color": Color("#7AA7FF")},
	{"name": "Коралловый", "color": Color("#F06A6A")},
	{"name": "Песочный", "color": Color("#D4A373")},
	{"name": "Грифельный", "color": Color("#94A3B8")},
]

const BACKGROUND_SWATCHES: Array[Dictionary] = [
	{"name": "Обсидиан", "color": Color("#0B0C0F")},
	{"name": "Графит", "color": Color("#141720")},
	{"name": "Эспрессо", "color": Color("#161210")},
	{"name": "Тёплая бумага", "color": Color("#F7F3EC")},
	{"name": "Алебастр", "color": Color("#F1F3F7")},
]

const IMAGE_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp", "bmp"]
const SWATCH_SIZE := Vector2(34, 34)

var _syncing: bool = false
var _dragging_scale: bool = false
var _previous_focus: Control = null
var _accent_buttons: Array[Button] = []
var _background_buttons: Array[Button] = []
var _file_dialog: FileDialog = null

@onready var _dim: ColorRect = %Dim
@onready var _panel: PanelContainer = %Panel
@onready var _close_button: Button = %CloseButton
@onready var _tabs: TabContainer = %Tabs
@onready var _done_button: Button = %DoneButton

# Tab 1: Appearance
@onready var _theme_mode_option: OptionButton = %ThemeModeOption
@onready var _accent_swatches: HBoxContainer = %AccentSwatches
@onready var _accent_picker: ColorPickerButton = %AccentPicker
@onready var _background_swatches: HBoxContainer = %BackgroundSwatches
@onready var _background_picker: ColorPickerButton = %BackgroundPicker
@onready var _bg_image_status: Label = %BgImageStatus
@onready var _bg_image_pick_button: Button = %BgImagePickButton
@onready var _bg_image_clear_button: Button = %BgImageClearButton
@onready var _bg_dim_row: HBoxContainer = %BgDimRow
@onready var _bg_dim_slider: HSlider = %BgDimSlider
@onready var _bg_dim_value: Label = %BgDimValue
@onready var _opacity_slider: HSlider = %OpacitySlider
@onready var _opacity_value: Label = %OpacityValue
@onready var _scale_slider: HSlider = %ScaleSlider
@onready var _scale_value: Label = %ScaleValue
@onready var _reduced_motion_toggle: CheckButton = %ReducedMotionToggle

# Tab 2: Display & Presenter
@onready var _fullscreen_toggle: CheckButton = %FullscreenToggle
@onready var _display_mode_option: OptionButton = %DisplayModeOption
@onready var _monitor_option: OptionButton = %MonitorOption
@onready var _single_monitor_hint: Label = %SingleMonitorHint
@onready var _presenter_fullscreen_toggle: CheckButton = %PresenterFullscreenToggle
@onready var _presenter_scale_slider: HSlider = %PresenterScaleSlider
@onready var _presenter_scale_value: Label = %PresenterScaleValue
@onready var _presenter_toggle_button: Button = %PresenterToggleButton
@onready var _presenter_status_label: Label = %PresenterStatusLabel

# Tab 3: Storage
@onready var _storage_mode_label: Label = %StorageModeLabel
@onready var _storage_path_edit: LineEdit = %StoragePathEdit
@onready var _open_folder_button: Button = %OpenFolderButton
@onready var _storage_stats_label: Label = %StorageStatsLabel
@onready var _reset_button: Button = %ResetButton


func _ready() -> void:
	visible = false
	_setup_tabs()
	_setup_options()
	_build_swatches()
	_connect_signals()
	_apply_palette(App.current_palette)
	_update_panel_bounds()


func _exit_tree() -> void:
	if App.settings_changed.is_connected(_on_app_settings_changed):
		App.settings_changed.disconnect(_on_app_settings_changed)
	if App.theme_changed.is_connected(_on_theme_changed):
		App.theme_changed.disconnect(_on_theme_changed)
	if App.files_dropped.is_connected(_on_files_dropped):
		App.files_dropped.disconnect(_on_files_dropped)


func open() -> void:
	var vp := get_viewport()
	if vp != null:
		var focus_owner := vp.gui_get_focus_owner()
		if focus_owner != null and not is_ancestor_of(focus_owner):
			_previous_focus = focus_owner

	_update_panel_bounds()
	_refresh_monitor_list()
	_refresh_storage_info()
	_sync_from_settings()
	_apply_palette(App.current_palette)

	visible = true
	if App.settings != null and App.settings.reduced_motion:
		modulate.a = 1.0
	else:
		modulate.a = 0.0
		var tween := DesignTokens.create_tween(self)
		tween.tween_property(self, "modulate:a", 1.0, DesignTokens.MOTION_HOVER)
	_done_button.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	_dragging_scale = false
	if _file_dialog != null and is_instance_valid(_file_dialog) and _file_dialog.visible:
		_file_dialog.hide()
	if (
		_previous_focus != null
		and is_instance_valid(_previous_focus)
		and _previous_focus.is_inside_tree()
		and _previous_focus.is_visible_in_tree()
	):
		_previous_focus.grab_focus()
	_previous_focus = null


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		if _has_open_popup():
			return
		close()
		get_viewport().set_input_as_handled()


func _has_open_popup() -> bool:
	if _accent_picker != null and _accent_picker.get_popup().visible:
		return true
	if _background_picker != null and _background_picker.get_popup().visible:
		return true
	if _theme_mode_option != null and _theme_mode_option.get_popup().visible:
		return true
	if _display_mode_option != null and _display_mode_option.get_popup().visible:
		return true
	if _monitor_option != null and _monitor_option.get_popup().visible:
		return true
	if _file_dialog != null and is_instance_valid(_file_dialog) and _file_dialog.visible:
		return true
	return false


func _setup_tabs() -> void:
	_tabs.set_tab_title(0, "ВНЕШНИЙ ВИД")
	_tabs.set_tab_title(1, "ЭКРАН И ВЕДУЩИЙ")
	_tabs.set_tab_title(2, "ХРАНИЛИЩЕ")


func _setup_options() -> void:
	_theme_mode_option.clear()
	_theme_mode_option.add_item("Авто (по фону)", 0)
	_theme_mode_option.set_item_metadata(0, AppSettings.THEME_MODE_AUTO)
	_theme_mode_option.add_item("Тёмная", 1)
	_theme_mode_option.set_item_metadata(1, AppSettings.THEME_MODE_DARK)
	_theme_mode_option.add_item("Светлая", 2)
	_theme_mode_option.set_item_metadata(2, AppSettings.THEME_MODE_LIGHT)

	_display_mode_option.clear()
	_display_mode_option.add_item("Один экран (общий)", 0)
	_display_mode_option.add_item("Ведущий + экран игроков", 1)


func _build_swatches() -> void:
	_accent_buttons.clear()
	for child in _accent_swatches.get_children():
		child.queue_free()
	for entry in ACCENT_SWATCHES:
		var color: Color = entry["color"]
		var label_name: String = str(entry["name"])
		var btn := _create_swatch_button(color, label_name)
		btn.pressed.connect(_on_accent_swatch_pressed.bind(color))
		_accent_swatches.add_child(btn)
		_accent_buttons.append(btn)

	_background_buttons.clear()
	for child in _background_swatches.get_children():
		child.queue_free()
	for entry in BACKGROUND_SWATCHES:
		var color: Color = entry["color"]
		var label_name: String = str(entry["name"])
		var btn := _create_swatch_button(color, label_name)
		btn.pressed.connect(_on_background_swatch_pressed.bind(color))
		_background_swatches.add_child(btn)
		_background_buttons.append(btn)


func _create_swatch_button(color: Color, tooltip: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = SWATCH_SIZE
	btn.tooltip_text = tooltip
	btn.text = ""
	btn.set_meta("swatch_color", color)
	return btn


func _connect_signals() -> void:
	resized.connect(_update_panel_bounds)
	_dim.gui_input.connect(_on_dim_input)
	_close_button.pressed.connect(close)
	_done_button.pressed.connect(close)
	_tabs.tab_changed.connect(_on_tab_changed)

	# Tab 1: Appearance
	_theme_mode_option.item_selected.connect(_on_theme_mode_selected)
	_accent_picker.color_changed.connect(_on_accent_color_changed)
	_background_picker.color_changed.connect(_on_background_color_changed)
	_bg_image_pick_button.pressed.connect(_on_bg_image_pick_pressed)
	_bg_image_clear_button.pressed.connect(_on_bg_image_clear_pressed)
	_bg_dim_slider.value_changed.connect(_on_bg_dim_changed)
	_opacity_slider.value_changed.connect(_on_opacity_changed)
	_scale_slider.drag_started.connect(_on_scale_drag_started)
	_scale_slider.drag_ended.connect(_on_scale_drag_ended)
	_scale_slider.value_changed.connect(_on_scale_value_changed)
	_reduced_motion_toggle.toggled.connect(_on_reduced_motion_toggled)

	# Tab 2: Display & Presenter
	_fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	_display_mode_option.item_selected.connect(_on_display_mode_selected)
	_monitor_option.item_selected.connect(_on_monitor_selected)
	_presenter_fullscreen_toggle.toggled.connect(_on_presenter_fullscreen_toggled)
	_presenter_scale_slider.value_changed.connect(_on_presenter_scale_changed)
	_presenter_toggle_button.pressed.connect(_on_presenter_toggle_pressed)

	# Tab 3: Storage
	_open_folder_button.pressed.connect(_on_open_folder_pressed)
	_reset_button.pressed.connect(_on_reset_pressed)

	# App signals
	App.settings_changed.connect(_on_app_settings_changed)
	App.theme_changed.connect(_on_theme_changed)
	App.files_dropped.connect(_on_files_dropped)


func _update_panel_bounds() -> void:
	if _panel == null:
		return
	var bounds := size
	if bounds.x <= 0.0 or bounds.y <= 0.0:
		bounds = get_viewport_rect().size
	var target_w := clampf(bounds.x - 48.0, 320.0, 680.0)
	var target_h := clampf(bounds.y - 40.0, 320.0, 600.0)
	_panel.custom_minimum_size = Vector2(target_w, target_h)


func _refresh_monitor_list() -> void:
	_monitor_option.clear()
	_monitor_option.add_item("Авто (второй монитор)", 0)
	_monitor_option.set_item_metadata(0, AppSettings.DEFAULT_PRESENTER_SCREEN)

	var monitors: Array[Dictionary] = App.get_monitor_list()
	for i in monitors.size():
		var info: Dictionary = monitors[i]
		var idx: int = int(info.get("index", i))
		var label_name: String = str(info.get("name", "Монитор %d" % (idx + 1)))
		_monitor_option.add_item(label_name, i + 1)
		_monitor_option.set_item_metadata(i + 1, idx)

	_single_monitor_hint.visible = monitors.size() <= 1


func _refresh_storage_info() -> void:
	if Saves.is_portable:
		_storage_mode_label.text = "Портативный режим (рядом с игрой)"
	else:
		_storage_mode_label.text = "Резервный каталог (user://)"
	_storage_path_edit.text = Saves.storage_path
	var quiz_count: int = Saves.list_quizzes().size()
	var cache_count: int = Saves.media_cache_size()
	_storage_stats_label.text = "Версия %s · Наборов викторин: %d · Кэш медиафайлов: %d" % [
		App.VERSION,
		quiz_count,
		cache_count,
	]


func _sync_from_settings() -> void:
	if App.settings == null:
		return
	_syncing = true

	var st: AppSettings = App.settings

	# Tab 1: Appearance
	_select_option_by_metadata(_theme_mode_option, st.theme_mode, 0)
	_accent_picker.color = st.accent_color
	_background_picker.color = st.background_color

	var has_bg_image := not st.background_image.strip_edges().is_empty()
	_bg_image_status.text = st.background_image if has_bg_image else "Не выбрано"
	_bg_image_clear_button.disabled = not has_bg_image

	_bg_dim_slider.set_value_no_signal(st.background_dim)
	_bg_dim_value.text = "%d%%" % roundi(st.background_dim * 100.0)
	_bg_dim_slider.editable = has_bg_image

	_opacity_slider.set_value_no_signal(st.panel_opacity)
	_opacity_value.text = "%d%%" % roundi(st.panel_opacity * 100.0)

	if not _dragging_scale:
		_scale_slider.set_value_no_signal(st.ui_scale)
		_scale_value.text = "%d%%" % roundi(st.ui_scale * 100.0)

	_reduced_motion_toggle.set_pressed_no_signal(st.reduced_motion)

	# Tab 2: Display & Presenter
	_fullscreen_toggle.set_pressed_no_signal(st.fullscreen)
	_display_mode_option.select(1 if st.presenter_enabled else 0)
	_select_option_by_metadata(_monitor_option, st.presenter_screen, 0)
	_presenter_fullscreen_toggle.set_pressed_no_signal(st.presenter_fullscreen)

	var presenter_scale: float = App.get_presenter_scale()
	_presenter_scale_slider.set_value_no_signal(presenter_scale)
	_presenter_scale_value.text = "%d%%" % roundi(presenter_scale * 100.0)

	if st.presenter_enabled:
		_presenter_toggle_button.text = "Закрыть экран игроков (F10)"
		_presenter_status_label.text = "Активен"
		_presenter_status_label.theme_type_variation = &"SuccessLabel"
	else:
		_presenter_toggle_button.text = "Открыть экран игроков (F10)"
		_presenter_status_label.text = "Выключен"
		_presenter_status_label.theme_type_variation = &"SmallLabel"

	_refresh_swatch_styles(App.current_palette)
	_syncing = false


func _select_option_by_metadata(option: OptionButton, target: Variant, fallback_index: int) -> void:
	for i in option.item_count:
		var meta: Variant = option.get_item_metadata(i)
		if meta == target:
			option.select(i)
			return
	if option.item_count > fallback_index:
		option.select(fallback_index)


func _apply_palette(palette: DesignPalette) -> void:
	var p := palette if palette != null else DesignPalette.dark_palette()
	if _dim != null:
		_dim.color = Color(0.0, 0.0, 0.0, 0.58) if p.dark else Color(0.082, 0.086, 0.102, 0.36)
	_refresh_swatch_styles(p)


func _refresh_swatch_styles(palette: DesignPalette) -> void:
	var p := palette if palette != null else DesignPalette.dark_palette()
	var current_accent: Color = App.settings.accent_color if App.settings != null else p.accent
	var current_bg: Color = App.settings.background_color if App.settings != null else p.bg

	for btn in _accent_buttons:
		var raw_color: Variant = btn.get_meta("swatch_color", Color.WHITE)
		var sw_color: Color = raw_color as Color
		var selected := _colors_close(sw_color, current_accent)
		_style_swatch_button(btn, sw_color, selected, p)

	for btn in _background_buttons:
		var raw_color: Variant = btn.get_meta("swatch_color", Color.BLACK)
		var sw_color: Color = raw_color as Color
		var selected := _colors_close(sw_color, current_bg)
		_style_swatch_button(btn, sw_color, selected, p)


func _style_swatch_button(btn: Button, fill: Color, selected: bool, p: DesignPalette) -> void:
	var border_color := p.text if selected else p.line
	var border_width := DesignTokens.BORDER_STRONG if selected else DesignTokens.BORDER_HAIRLINE
	var normal := _make_swatch_box(fill, border_color, border_width)
	var hover := _make_swatch_box(fill, p.accent, DesignTokens.BORDER_STRONG)
	var pressed := _make_swatch_box(fill, p.text, DesignTokens.BORDER_STRONG)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = p.focus
	focus.set_border_width_all(DesignTokens.BORDER_FOCUS)
	focus.set_corner_radius_all(DesignTokens.RADIUS_SM + DesignTokens.FOCUS_OFFSET)
	var offset := float(DesignTokens.FOCUS_OFFSET)
	focus.expand_margin_left = offset
	focus.expand_margin_top = offset
	focus.expand_margin_right = offset
	focus.expand_margin_bottom = offset

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", focus)


func _make_swatch_box(fill: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(DesignTokens.RADIUS_SM)
	box.anti_aliasing = true
	return box


func _colors_close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


# ---------------------------------------------------------------------------
# Tab 1 handlers: Appearance
# ---------------------------------------------------------------------------

func _on_theme_mode_selected(index: int) -> void:
	if _syncing:
		return
	var mode_meta: Variant = _theme_mode_option.get_item_metadata(index)
	App.set_theme_mode(str(mode_meta))


func _on_accent_swatch_pressed(color: Color) -> void:
	if _syncing:
		return
	App.set_accent_color(color)


func _on_accent_color_changed(color: Color) -> void:
	if _syncing:
		return
	App.set_accent_color(color)


func _on_background_swatch_pressed(color: Color) -> void:
	if _syncing:
		return
	App.set_background_color(color)


func _on_background_color_changed(color: Color) -> void:
	if _syncing:
		return
	App.set_background_color(color)


func _on_bg_image_pick_pressed() -> void:
	if _file_dialog == null or not is_instance_valid(_file_dialog):
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.use_native_dialog = true
		_file_dialog.transient = true
		_file_dialog.exclusive = true
		_file_dialog.title = "Выберите фоновое изображение"
		_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Изображения"])
		_file_dialog.file_selected.connect(_on_bg_file_selected)
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.6)


func _on_bg_file_selected(path: String) -> void:
	_import_background_path(path)


func _on_bg_image_clear_pressed() -> void:
	App.clear_background_image()
	App.toast("Фоновое изображение убрано")


func _on_bg_dim_changed(value: float) -> void:
	_bg_dim_value.text = "%d%%" % roundi(value * 100.0)
	if _syncing:
		return
	App.set_background_dim(value)


func _on_opacity_changed(value: float) -> void:
	_opacity_value.text = "%d%%" % roundi(value * 100.0)
	if _syncing:
		return
	App.set_panel_opacity(value)


func _on_scale_drag_started() -> void:
	_dragging_scale = true


func _on_scale_value_changed(value: float) -> void:
	_scale_value.text = "%d%%" % roundi(value * 100.0)
	if _syncing or _dragging_scale:
		return
	App.set_ui_scale(value)


func _on_scale_drag_ended(_value_changed: bool) -> void:
	_dragging_scale = false
	if _syncing:
		return
	App.set_ui_scale(_scale_slider.value)


func _on_reduced_motion_toggled(pressed: bool) -> void:
	if _syncing:
		return
	App.set_reduced_motion(pressed)


# ---------------------------------------------------------------------------
# Tab 2 handlers: Display & Presenter
# ---------------------------------------------------------------------------

func _on_fullscreen_toggled(pressed: bool) -> void:
	if _syncing:
		return
	App.set_fullscreen(pressed)


func _on_display_mode_selected(index: int) -> void:
	if _syncing:
		return
	App.set_presenter_enabled(index == 1)


func _on_monitor_selected(index: int) -> void:
	if _syncing:
		return
	var screen_meta: Variant = _monitor_option.get_item_metadata(index)
	App.set_presenter_screen(int(screen_meta))


func _on_presenter_fullscreen_toggled(pressed: bool) -> void:
	if _syncing:
		return
	App.set_presenter_fullscreen(pressed)


func _on_presenter_scale_changed(value: float) -> void:
	_presenter_scale_value.text = "%d%%" % roundi(value * 100.0)
	if _syncing:
		return
	App.set_presenter_scale(value)


func _on_presenter_toggle_pressed() -> void:
	App.toggle_presenter()


# ---------------------------------------------------------------------------
# Tab 3 handlers: Storage & Global
# ---------------------------------------------------------------------------

func _on_tab_changed(tab_index: int) -> void:
	if tab_index == 1:
		_refresh_monitor_list()
		_sync_from_settings()
	elif tab_index == 2:
		_refresh_storage_info()


func _on_open_folder_pressed() -> void:
	App.open_storage_folder()


func _on_reset_pressed() -> void:
	App.reset_settings()
	_refresh_storage_info()
	_sync_from_settings()
	App.toast("Настройки сброшены")


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			close()


func _on_app_settings_changed() -> void:
	if visible and not _syncing:
		_sync_from_settings()


func _on_theme_changed(palette: DesignPalette) -> void:
	_apply_palette(palette)


func _on_files_dropped(paths: PackedStringArray) -> void:
	if not visible or paths.is_empty():
		return
	for path in paths:
		var ext := path.get_extension().to_lower()
		if IMAGE_EXTENSIONS.has(ext):
			_import_background_path(path)
			return
	App.toast("Поддерживаются изображения PNG, JPEG, WebP и BMP", AppToast.Kind.ERROR)


func _import_background_path(path: String) -> void:
	var result: OperationResult = App.set_background_image_from_path(path)
	if result.ok:
		_sync_from_settings()
		App.toast("Фоновое изображение обновлено", AppToast.Kind.SUCCESS)
	else:
		App.toast(result.message, AppToast.Kind.ERROR)
