class_name AppConfirmDialog
extends Control

## Quiet Stage modal confirmation dialog with dimmed scrim, DialogPanel surface,
## wrapped Russian copy, Esc cancellation, and focus save/restore.

signal confirmed
signal cancelled

const MIN_DIALOG_WIDTH := 360.0
const MAX_DIALOG_WIDTH := 520.0

var _previous_focus: Control = null
var _tween: Tween = null

@onready var _scrim: ColorRect = %Scrim
@onready var _dialog_panel: PanelContainer = %DialogPanel
@onready var _title_label: Label = %TitleLabel
@onready var _close_button: Button = %CloseButton
@onready var _body_label: Label = %BodyLabel
@onready var _cancel_button: Button = %CancelButton
@onready var _confirm_button: Button = %ConfirmButton


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_button.pressed.connect(_on_confirm_pressed)
	_cancel_button.pressed.connect(_on_cancel_pressed)
	_close_button.pressed.connect(_on_cancel_pressed)
	_scrim.gui_input.connect(_on_scrim_gui_input)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func ask(
		title: String,
		body: String,
		confirm_text: String = "Подтвердить",
		cancel_text: String = "Отмена",
		danger_action: bool = false) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()

	var palette: DesignPalette = _resolve_palette()
	_scrim.color = Color(0.0, 0.0, 0.0, 0.64) if palette.dark else Color(0.08, 0.09, 0.10, 0.36)

	_title_label.text = title
	_body_label.text = body
	_body_label.visible = not body.strip_edges().is_empty()
	_confirm_button.text = confirm_text
	_cancel_button.text = cancel_text
	_confirm_button.theme_type_variation = &"DangerButton" if danger_action else &"PrimaryButton"

	_apply_dialog_width()

	_previous_focus = null
	if is_inside_tree() and get_viewport() != null:
		var owner_ctrl: Control = get_viewport().gui_get_focus_owner()
		if owner_ctrl != null and is_instance_valid(owner_ctrl) and not is_ancestor_of(owner_ctrl):
			_previous_focus = owner_ctrl

	visible = true

	if is_inside_tree():
		if danger_action:
			_cancel_button.grab_focus()
		else:
			_confirm_button.grab_focus()
		if _is_reduced_motion():
			modulate.a = 1.0
		else:
			modulate.a = 0.0
			_tween = DesignTokens.create_tween(self)
			_tween.tween_property(self, "modulate:a", 1.0, DesignTokens.MOTION_SCREEN)
	else:
		modulate.a = 1.0


func close(emit_cancel: bool = false) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var was_open: bool = visible
	visible = false
	modulate.a = 1.0

	if _previous_focus != null and is_instance_valid(_previous_focus):
		if _previous_focus.is_inside_tree() and _previous_focus.is_visible_in_tree():
			_previous_focus.grab_focus()
	_previous_focus = null

	if was_open and emit_cancel:
		cancelled.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_ESCAPE or event.is_action_pressed("ui_cancel"):
				_on_cancel_pressed()
				if get_viewport() != null:
					get_viewport().set_input_as_handled()


func _on_confirm_pressed() -> void:
	if not visible:
		return
	close(false)
	confirmed.emit()


func _on_cancel_pressed() -> void:
	if not visible:
		return
	close(true)


func _on_scrim_gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_on_cancel_pressed()
			_scrim.accept_event()


func _on_resized() -> void:
	if visible:
		_apply_dialog_width()


func _apply_dialog_width() -> void:
	var available_w: float = size.x
	if available_w <= 0.0 and is_inside_tree() and get_viewport() != null:
		available_w = get_viewport().get_visible_rect().size.x
	var target_w: float = MAX_DIALOG_WIDTH
	if available_w > 120.0:
		target_w = minf(MAX_DIALOG_WIDTH, available_w - 48.0)
	## The clamp used to be a no-op (max(min(MIN, target), target) == target).
	## Grow to the design minimum only when the viewport can actually hold it.
	target_w = maxf(target_w, minf(MIN_DIALOG_WIDTH, maxf(0.0, available_w - 48.0)))
	_dialog_panel.custom_minimum_size = Vector2(target_w, 0.0)


func _resolve_palette() -> DesignPalette:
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


func _is_reduced_motion() -> bool:
	if not is_inside_tree():
		return false
	var app_node: Node = get_node_or_null("/root/App")
	if app_node != null:
		var st: Variant = app_node.get("settings")
		if st is AppSettings:
			return (st as AppSettings).reduced_motion
	var saves_node: Node = get_node_or_null("/root/Saves")
	if saves_node != null:
		var st: Variant = saves_node.get("settings")
		if st is AppSettings:
			return (st as AppSettings).reduced_motion
	return false
