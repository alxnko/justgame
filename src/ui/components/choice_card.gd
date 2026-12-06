class_name ChoiceCard
extends PanelContainer

## Choice-mode option card built on the Godot 4.7 safe sibling pattern:
## PanelContainer(StyleBoxEmpty) > [HitButton (Button), ContentMargin > Row(IndexLabel, RichContentView, StatusIcon)].
## Never nests rich content as a child of Button (Button ignores child min sizes).

enum ResultState {
	NORMAL,
	CORRECT,
	WRONG,
	DISABLED,
}

signal chosen(index: int)

const ICON_CHECK: Texture2D = preload("res://assets/icons/check.svg")
const ICON_X: Texture2D = preload("res://assets/icons/x.svg")
const OPTION_KEYS: Array[String] = ["A", "B", "C", "D", "E", "F"]

var _option_index: int = 0
var _presenter_mode: bool = false
var _interactive: bool = true
var _result_state: ResultState = ResultState.NORMAL
var _palette: DesignPalette = null

var _hit_button: Button = null
var _content_margin: MarginContainer = null
var _row: HBoxContainer = null
var _index_label: Label = null
var _content_view: RichContentView = null
var _status_icon: TextureRect = null


func _init() -> void:
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ensure_ui()


func _ready() -> void:
	_ensure_ui()


func set_option(
		index: int,
		quiz_id: String,
		raw_text: String,
		font_size: int = 20,
		presenter_mode: bool = false,
		palette: DesignPalette = null) -> void:
	_ensure_ui()
	_option_index = index
	_presenter_mode = presenter_mode
	_palette = palette
	_interactive = not presenter_mode

	_index_label.text = OPTION_KEYS[index] if index >= 0 and index < OPTION_KEYS.size() else str(index + 1)
	_content_view.set_content(
		quiz_id,
		raw_text,
		RichContentView.SlotKind.OPTION,
		font_size,
		HORIZONTAL_ALIGNMENT_LEFT,
		false,
		palette
	)
	set_result_state(ResultState.NORMAL, palette)
	set_interactive(not presenter_mode)


func set_result_state(state: ResultState, palette: DesignPalette = null) -> void:
	_ensure_ui()
	_result_state = state
	if palette != null:
		_palette = palette
	var active_palette: DesignPalette = _resolve_palette(_palette)

	match state:
		ResultState.CORRECT:
			_hit_button.theme_type_variation = &"AnswerCorrectButton"
			_hit_button.disabled = false
			_hit_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_hit_button.focus_mode = Control.FOCUS_NONE
			_status_icon.texture = ICON_CHECK
			_status_icon.modulate = active_palette.success
			_status_icon.visible = true
			_index_label.add_theme_color_override("font_color", active_palette.success)
			_content_view.modulate.a = 1.0
		ResultState.WRONG:
			_hit_button.theme_type_variation = &"AnswerWrongButton"
			_hit_button.disabled = false
			_hit_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_hit_button.focus_mode = Control.FOCUS_NONE
			_status_icon.texture = ICON_X
			_status_icon.modulate = active_palette.danger
			_status_icon.visible = true
			_index_label.add_theme_color_override("font_color", active_palette.danger)
			_content_view.modulate.a = 1.0
		ResultState.DISABLED:
			_hit_button.theme_type_variation = &"AnswerButton"
			_hit_button.disabled = true
			_hit_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_hit_button.focus_mode = Control.FOCUS_NONE
			_status_icon.visible = false
			_index_label.add_theme_color_override("font_color", Color(active_palette.muted, DesignTokens.OPACITY_DISABLED))
			_content_view.modulate.a = DesignTokens.OPACITY_DISABLED
		_:
			_hit_button.theme_type_variation = &"AnswerButton"
			_status_icon.visible = false
			_index_label.add_theme_color_override("font_color", active_palette.accent)
			_content_view.modulate.a = 1.0
			_sync_button_interactivity()


func set_interactive(enabled: bool) -> void:
	_ensure_ui()
	_interactive = enabled and (not _presenter_mode)
	_sync_button_interactivity()


func set_texture_loader(loader: Callable) -> void:
	_ensure_ui()
	_content_view.texture_loader = loader


func grab_card_focus() -> void:
	_ensure_ui()
	if _interactive and not _presenter_mode and _result_state == ResultState.NORMAL:
		_hit_button.grab_focus()


func get_hit_button() -> Button:
	_ensure_ui()
	return _hit_button


func get_content_view() -> RichContentView:
	_ensure_ui()
	return _content_view


func get_status_icon() -> TextureRect:
	_ensure_ui()
	return _status_icon


func get_result_state() -> ResultState:
	return _result_state


func _ensure_ui() -> void:
	if _hit_button != null:
		return

	_hit_button = Button.new()
	_hit_button.name = "HitButton"
	_hit_button.theme_type_variation = &"AnswerButton"
	_hit_button.text = ""
	_hit_button.custom_minimum_size = Vector2(0.0, 62.0)
	_hit_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hit_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hit_button.pressed.connect(_on_hit_pressed)
	add_child(_hit_button)

	_content_margin = MarginContainer.new()
	_content_margin.name = "ContentMargin"
	_content_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_margin.add_theme_constant_override("margin_left", DesignTokens.SPACE_20)
	_content_margin.add_theme_constant_override("margin_top", DesignTokens.SPACE_16)
	_content_margin.add_theme_constant_override("margin_right", DesignTokens.SPACE_20)
	_content_margin.add_theme_constant_override("margin_bottom", DesignTokens.SPACE_16)
	add_child(_content_margin)

	_row = HBoxContainer.new()
	_row.name = "Row"
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_row.add_theme_constant_override("separation", DesignTokens.SPACE_12)
	_content_margin.add_child(_row)

	_index_label = Label.new()
	_index_label.name = "IndexLabel"
	_index_label.theme_type_variation = &"ValueLabel"
	_index_label.text = "A"
	_index_label.custom_minimum_size = Vector2(28.0, 0.0)
	_index_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_index_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_index_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_index_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(_index_label)

	_content_view = RichContentView.new()
	_content_view.name = "ContentView"
	_content_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(_content_view)

	_status_icon = TextureRect.new()
	_status_icon.name = "StatusIcon"
	_status_icon.custom_minimum_size = Vector2(float(DesignTokens.ICON_SIZE_MD), float(DesignTokens.ICON_SIZE_MD))
	_status_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_status_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_status_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_icon.visible = false
	_row.add_child(_status_icon)


func _sync_button_interactivity() -> void:
	if _result_state != ResultState.NORMAL:
		_hit_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hit_button.focus_mode = Control.FOCUS_NONE
		return
	if _presenter_mode:
		_hit_button.disabled = false
		_hit_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hit_button.focus_mode = Control.FOCUS_NONE
		return
	_hit_button.disabled = not _interactive
	_hit_button.mouse_filter = Control.MOUSE_FILTER_STOP if _interactive else Control.MOUSE_FILTER_IGNORE
	_hit_button.focus_mode = Control.FOCUS_ALL if _interactive else Control.FOCUS_NONE


func _on_hit_pressed() -> void:
	if not _interactive or _presenter_mode or _result_state != ResultState.NORMAL:
		return
	chosen.emit(_option_index)


func _resolve_palette(explicit: DesignPalette) -> DesignPalette:
	if explicit != null:
		return explicit
	if is_inside_tree():
		var app_node: Node = get_node_or_null("/root/App")
		if app_node != null:
			var app_palette: Variant = app_node.get("palette")
			if app_palette is DesignPalette:
				return app_palette as DesignPalette
			var app_settings: Variant = app_node.get("settings")
			if app_settings is AppSettings:
				var st: AppSettings = app_settings as AppSettings
				return DesignPalette.palette_for(st.theme_mode, st.background_color, st.accent_color, st.panel_opacity)
		var saves_node: Node = get_node_or_null("/root/Saves")
		if saves_node != null:
			var saves_settings: Variant = saves_node.get("settings")
			if saves_settings is AppSettings:
				var st: AppSettings = saves_settings as AppSettings
				return DesignPalette.palette_for(st.theme_mode, st.background_color, st.accent_color, st.panel_opacity)
	return DesignPalette.dark_palette()
