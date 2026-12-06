extends Control

## Global settings overlay, instantiated and owned by App.

var _syncing: bool = false

@onready var _dim: ColorRect = %Dim
@onready var _panel: PanelContainer = %Panel
@onready var _fullscreen_toggle: CheckButton = %FullscreenToggle
@onready var _scale_slider: HSlider = %ScaleSlider
@onready var _scale_value: Label = %ScaleValue
@onready var _background_picker: ColorPickerButton = %BackgroundPicker
@onready var _reset_button: Button = %ResetButton
@onready var _done_button: Button = %DoneButton
@onready var _close_button: Button = %CloseButton


func _ready() -> void:
	visible = false
	_dim.gui_input.connect(_on_dim_input)
	_fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	_scale_slider.value_changed.connect(_on_scale_changed)
	_background_picker.color_changed.connect(_on_color_changed)
	_reset_button.pressed.connect(_on_reset_pressed)
	_done_button.pressed.connect(close)
	_close_button.pressed.connect(close)


func open() -> void:
	_sync_from_settings()
	visible = true
	modulate.a = 0.0
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "modulate:a", 1.0, 0.12)
	_done_button.grab_focus()


func close() -> void:
	visible = false


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _sync_from_settings() -> void:
	_syncing = true
	_fullscreen_toggle.set_pressed_no_signal(App.settings.fullscreen)
	_scale_slider.set_value_no_signal(App.settings.ui_scale)
	_scale_value.text = "%d%%" % roundi(App.settings.ui_scale * 100.0)
	_background_picker.color = App.settings.background_color
	_syncing = false


func _on_fullscreen_toggled(pressed: bool) -> void:
	if _syncing:
		return
	App.set_fullscreen(pressed)


func _on_scale_changed(value: float) -> void:
	if _syncing:
		return
	App.set_ui_scale(value)
	_scale_value.text = "%d%%" % roundi(value * 100.0)


func _on_color_changed(color: Color) -> void:
	if _syncing:
		return
	App.set_background_color(color)


func _on_reset_pressed() -> void:
	App.reset_settings()
	_sync_from_settings()
	App.toast("Настройки сброшены")


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			close()
