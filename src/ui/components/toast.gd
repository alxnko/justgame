class_name AppToast
extends Control

## Small top-center notification. App owns one instance and reuses it.

enum Kind {
	INFO,
	SUCCESS,
	ERROR,
}

const COLORS := {
	Kind.INFO: Color("#8fa2d6"),
	Kind.SUCCESS: Color("#3ddc97"),
	Kind.ERROR: Color("#ef5b6b"),
}

var _tween: Tween

@onready var _panel: PanelContainer = %Panel
@onready var _message: Label = %Message


func _ready() -> void:
	visible = false
	modulate.a = 0.0


func show_message(message: String, kind: int = Kind.INFO) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()

	var color: Color = COLORS.get(kind, COLORS[Kind.INFO])
	_message.text = message
	_message.add_theme_color_override("font_color", color)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#1b202e")
	panel_style.border_color = Color(color, 0.65)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(10)
	panel_style.content_margin_left = 20.0
	panel_style.content_margin_top = 11.0
	panel_style.content_margin_right = 20.0
	panel_style.content_margin_bottom = 11.0
	panel_style.shadow_color = Color(0, 0, 0, 0.3)
	panel_style.shadow_size = 14
	panel_style.shadow_offset = Vector2(0, 4)
	_panel.add_theme_stylebox_override("panel", panel_style)

	visible = true
	modulate.a = 0.0
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, 0.14)
	_tween.tween_interval(2.4)
	_tween.set_ease(Tween.EASE_IN)
	_tween.tween_property(self, "modulate:a", 0.0, 0.22)
	_tween.tween_callback(hide)
