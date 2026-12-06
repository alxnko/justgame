class_name ImageLightbox
extends Control

## Full-viewport modal lightbox for enlarging inline quiz images.
## Dismisses cleanly on Esc, Close button, or clicking outside the image.

signal closed

var _previous_focus: Control = null
var _tween: Tween = null

@onready var _scrim: ColorRect = %Scrim
@onready var _caption: Label = %Caption
@onready var _close_button: Button = %CloseButton
@onready var _image_view: TextureRect = %ImageView


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_image_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_image_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_close_button.pressed.connect(close)
	_scrim.gui_input.connect(_on_scrim_gui_input)
	_image_view.gui_input.connect(_on_image_gui_input)


func open(texture: Texture2D, caption: String = "") -> void:
	if texture == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()

	_previous_focus = null
	if is_inside_tree() and get_viewport() != null:
		var owner_ctrl: Control = get_viewport().gui_get_focus_owner()
		if owner_ctrl != null and is_instance_valid(owner_ctrl) and not is_ancestor_of(owner_ctrl):
			_previous_focus = owner_ctrl

	_image_view.texture = texture
	_caption.text = caption
	visible = true

	if is_inside_tree():
		_close_button.grab_focus()
		if _is_reduced_motion():
			modulate.a = 1.0
		else:
			modulate.a = 0.0
			_tween = DesignTokens.create_tween(self)
			_tween.tween_property(self, "modulate:a", 1.0, DesignTokens.MOTION_SCREEN)
	else:
		modulate.a = 1.0


func close() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var was_open: bool = visible
	visible = false
	modulate.a = 1.0
	_image_view.texture = null

	if _previous_focus != null and is_instance_valid(_previous_focus):
		if _previous_focus.is_inside_tree() and _previous_focus.is_visible_in_tree():
			_previous_focus.grab_focus()
	_previous_focus = null

	if was_open:
		closed.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_ESCAPE or event.is_action_pressed("ui_cancel"):
				close()
				if get_viewport() != null:
					get_viewport().set_input_as_handled()


func _on_scrim_gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			close()
			_scrim.accept_event()


func _on_image_gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var img_rect: Rect2 = _rendered_image_rect()
			if not img_rect.has_point(mb.position):
				close()
			_image_view.accept_event()


func _rendered_image_rect() -> Rect2:
	var box_size: Vector2 = _image_view.size
	if _image_view.texture == null or box_size.x <= 0.0 or box_size.y <= 0.0:
		return Rect2()
	var tex_size: Vector2 = _image_view.texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return Rect2()
	var scale_factor: float = minf(box_size.x / tex_size.x, box_size.y / tex_size.y)
	var drawn_size: Vector2 = tex_size * scale_factor
	var origin: Vector2 = (box_size - drawn_size) * 0.5
	return Rect2(origin, drawn_size)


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
