class_name RichContentView
extends VBoxContainer

## Renders inline rich text (plain text + `[[img:<file>|s|m|l]]` tokens) using
## Godot 4.7.2 safe primitives: strict single-image TextureRect fast path and
## non-BBCode RichTextLabel (via add_text + add_image) for text/mixed/multi-image.

enum SlotKind {
	QUESTION,
	ANSWER,
	OPTION,
	PREVIEW,
	HERO,
}

signal image_clicked(texture: Texture2D, filename: String)

const IMAGE_TOOLTIP := "Нажмите, чтобы увеличить"
const RESIZE_REBUILD_THRESHOLD := 4.0
## Smallest width a single inline image may claim before the slot is allowed to
## narrow further; the image itself then scales down to fit.
const IMAGE_MIN_WIDTH_FLOOR := 120.0

## Optional custom loader `func(quiz_id: String, filename: String) -> Texture2D`.
## Defaults to `/root/Saves.load_media_texture` when inside the scene tree.
var texture_loader: Callable = Callable()

var _quiz_id: String = ""
var _raw_text: String = ""
var _slot_kind: SlotKind = SlotKind.QUESTION
var _font_size: int = 24
var _align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER
var _interactive: bool = true
var _palette: DesignPalette = null
var _has_content: bool = false
var _last_built_width: float = -1.0
var _single_image_mode: bool = false
var _content_node: Control = null
var _loaded_textures: Dictionary = {}


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_constant_override("separation", DesignTokens.SPACE_8)


func _ready() -> void:
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)
	if _has_content and _content_node == null:
		_rebuild()


func set_content(
		quiz_id: String,
		raw_text: String,
		slot_kind: SlotKind = SlotKind.QUESTION,
		font_size: int = 24,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
		interactive: bool = true,
		palette: DesignPalette = null) -> void:
	_quiz_id = quiz_id
	_raw_text = raw_text
	_slot_kind = slot_kind
	_font_size = maxi(10, font_size)
	_align = align
	_interactive = interactive
	_palette = palette
	_has_content = true
	mouse_filter = Control.MOUSE_FILTER_PASS if _interactive else Control.MOUSE_FILTER_IGNORE
	_rebuild()


func get_content_node() -> Control:
	return _content_node


func is_single_image_mode() -> bool:
	return _single_image_mode


## Fits a texture to `target_h` while clamping width to `max_w` (aspect-preserved).
static func fit_image_size(tex: Texture2D, target_h: int, max_w: int) -> Vector2:
	if tex == null:
		return Vector2.ZERO
	var src: Vector2 = tex.get_size()
	if src.x <= 0.0 or src.y <= 0.0:
		return Vector2.ZERO
	var safe_h: float = float(maxi(1, target_h))
	var safe_max_w: float = float(maxi(1, max_w))
	var aspect: float = src.x / src.y
	var out_h: float = safe_h
	var out_w: float = out_h * aspect
	if out_w > safe_max_w:
		out_w = safe_max_w
		out_h = maxf(1.0, out_w / aspect)
	return Vector2(roundf(out_w), roundf(out_h))


## Computes slot-aware target height (px) for s/m/l size codes.
static func target_height_for(slot_kind: SlotKind, size_code: String, font_size: int) -> int:
	var fs: float = float(maxi(10, font_size))
	var s_h: int = maxi(24, roundi(fs * 1.35))
	var m_h: int = clampi(roundi(fs * 3.5), 64, 104)
	var l_h: int = 240
	var max_h: int = 260
	match slot_kind:
		SlotKind.HERO:
			s_h = maxi(28, roundi(fs * 1.35))
			m_h = clampi(roundi(fs * 3.5), 84, 140)
			l_h = 320
			max_h = 340
		SlotKind.ANSWER:
			l_h = 180
			max_h = 180
		SlotKind.OPTION:
			m_h = mini(m_h, 84)
			l_h = 120
			max_h = 120
		SlotKind.PREVIEW:
			m_h = mini(m_h, 96)
			l_h = 140
			max_h = 140
		_:
			pass
	var chosen: int = m_h
	match RichText.normalize_size(size_code):
		RichText.SIZE_SMALL:
			chosen = s_h
		RichText.SIZE_LARGE:
			chosen = l_h
		_:
			chosen = m_h
	return mini(chosen, max_h)


func _on_resized() -> void:
	if not _has_content:
		return
	var current_w: float = size.x
	if current_w <= 0.0:
		return
	if _last_built_width < 0.0 or absf(current_w - _last_built_width) > RESIZE_REBUILD_THRESHOLD:
		_rebuild()


func _rebuild() -> void:
	_clear_children()
	_loaded_textures.clear()
	_single_image_mode = false
	_content_node = null
	_last_built_width = size.x if size.x > 0.0 else -1.0

	if _raw_text.is_empty():
		return

	var active_palette: DesignPalette = _resolve_palette(_palette)
	var runs: Array[RichTextRun] = RichText.parse(_raw_text)
	var max_w: int = maxi(32, _available_width() - 4)

	var single_run: RichTextRun = _find_single_image_run(runs)
	if single_run != null:
		_single_image_mode = true
		_build_single_image(single_run, max_w, active_palette)
		return

	_build_rich_text(runs, max_w, active_palette)


func _build_single_image(run: RichTextRun, max_w: int, palette: DesignPalette) -> void:
	var tex: Texture2D = _load_texture(_quiz_id, run.file)
	if tex == null:
		var badge: PanelContainer = _build_missing_badge(run.file, palette)
		add_child(badge)
		_content_node = badge
		return

	_loaded_textures[run.file] = tex
	var target_h: int = target_height_for(_slot_kind, run.size, _font_size)
	var fitted: Vector2 = fit_image_size(tex, target_h, max_w)

	var rect := TextureRect.new()
	rect.name = "SingleImage"
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	## Container children clamp their parent: a 600 px minimum here would make
	## the slot unable to narrow, so the resize path could never re-fit the
	## image. Keep a small floor and let the rect fill the slot width instead.
	rect.custom_minimum_size = Vector2(minf(maxf(1.0, fitted.x), IMAGE_MIN_WIDTH_FLOOR), maxf(1.0, fitted.y))
	rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rect.focus_mode = Control.FOCUS_NONE

	if _interactive:
		rect.mouse_filter = Control.MOUSE_FILTER_STOP
		rect.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		rect.tooltip_text = IMAGE_TOOLTIP
		rect.gui_input.connect(_on_single_image_gui_input.bind(rect, tex, run.file))
	else:
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.mouse_default_cursor_shape = Control.CURSOR_ARROW
		rect.tooltip_text = ""

	add_child(rect)
	_content_node = rect


func _build_rich_text(runs: Array[RichTextRun], max_w: int, palette: DesignPalette) -> void:
	var rtl := RichTextLabel.new()
	rtl.name = "RichText"
	rtl.theme_type_variation = _rich_variation_for_slot(_slot_kind)
	rtl.bbcode_enabled = false
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.horizontal_alignment = _align
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rtl.focus_mode = Control.FOCUS_NONE
	rtl.mouse_filter = Control.MOUSE_FILTER_PASS if _interactive else Control.MOUSE_FILTER_IGNORE
	rtl.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rtl.selection_enabled = false
	rtl.meta_underlined = false

	rtl.add_theme_font_size_override("normal_font_size", _font_size)
	rtl.add_theme_font_size_override("bold_font_size", _font_size)
	rtl.add_theme_font_size_override("italics_font_size", _font_size)
	rtl.add_theme_font_size_override("bold_italics_font_size", _font_size)
	rtl.add_theme_font_size_override("mono_font_size", _font_size)
	var line_ratio: float = DesignTokens.LINE_HEIGHT_TIGHT if _slot_kind == SlotKind.HERO else DesignTokens.LINE_HEIGHT_QUESTION
	rtl.add_theme_constant_override("line_separation", DesignTokens.line_spacing_px(_font_size, line_ratio))
	var ink: Color = palette.muted if _slot_kind == SlotKind.PREVIEW else palette.text
	rtl.add_theme_color_override("default_color", ink)

	var badge_bg := Color(palette.sunken.r, palette.sunken.g, palette.sunken.b, 0.92)
	for run in runs:
		if run.is_text():
			rtl.add_text(run.text)
			continue
		var tex: Texture2D = _load_texture(_quiz_id, run.file)
		if tex != null:
			_loaded_textures[run.file] = tex
			var target_h: int = target_height_for(_slot_kind, run.size, _font_size)
			var fitted: Vector2 = fit_image_size(tex, target_h, max_w)
			var tooltip: String = IMAGE_TOOLTIP if _interactive else ""
			if _interactive:
				rtl.push_meta(run.file, RichTextLabel.META_UNDERLINE_NEVER, IMAGE_TOOLTIP)
			rtl.add_image(
				tex,
				int(fitted.x),
				int(fitted.y),
				Color.WHITE,
				INLINE_ALIGNMENT_CENTER,
				Rect2(),
				"",
				false,
				tooltip,
				RichTextLabel.IMAGE_UNIT_PIXEL,
				RichTextLabel.IMAGE_UNIT_PIXEL,
				run.file
			)
			if _interactive:
				rtl.pop()
		else:
			rtl.push_bgcolor(badge_bg)
			rtl.push_color(palette.muted)
			rtl.add_text(" [нет изображения: %s] " % run.file)
			rtl.pop()
			rtl.pop()

	if _interactive:
		rtl.meta_clicked.connect(_on_meta_clicked)

	add_child(rtl)
	_content_node = rtl


func _build_missing_badge(filename: String, palette: DesignPalette) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "MissingImageBadge"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = _shrink_flag_for_align(_align)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var box := StyleBoxFlat.new()
	box.bg_color = Color(palette.sunken.r, palette.sunken.g, palette.sunken.b, palette.surface.a)
	box.border_color = Color(palette.line.r, palette.line.g, palette.line.b, 0.85)
	box.set_border_width_all(DesignTokens.BORDER_HAIRLINE)
	box.set_corner_radius_all(DesignTokens.RADIUS_SM)
	box.content_margin_left = float(DesignTokens.SPACE_12)
	box.content_margin_top = float(DesignTokens.SPACE_8)
	box.content_margin_right = float(DesignTokens.SPACE_12)
	box.content_margin_bottom = float(DesignTokens.SPACE_8)
	box.anti_aliasing = true
	panel.add_theme_stylebox_override("panel", box)

	var label := Label.new()
	label.name = "MissingImageLabel"
	label.theme_type_variation = &"HintLabel"
	label.text = "[нет изображения: %s]" % filename
	label.add_theme_color_override("font_color", palette.muted)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return panel


func _on_single_image_gui_input(event: InputEvent, rect: TextureRect, tex: Texture2D, filename: String) -> void:
	if not _interactive:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			image_clicked.emit(tex, filename)
			rect.accept_event()


func _on_meta_clicked(meta: Variant) -> void:
	if not _interactive:
		return
	var filename: String = str(meta)
	if not _loaded_textures.has(filename):
		return
	var raw_tex: Variant = _loaded_textures[filename]
	if raw_tex is Texture2D:
		image_clicked.emit(raw_tex as Texture2D, filename)


func _load_texture(quiz_id: String, filename: String) -> Texture2D:
	if filename.is_empty():
		return null
	if texture_loader.is_valid():
		var loaded: Variant = texture_loader.call(quiz_id, filename)
		return loaded as Texture2D if loaded is Texture2D else null
	if is_inside_tree():
		var saves_node: Node = get_node_or_null("/root/Saves")
		if saves_node != null and saves_node.has_method("load_media_texture"):
			var loaded: Variant = saves_node.call("load_media_texture", quiz_id, filename)
			return loaded as Texture2D if loaded is Texture2D else null
	return null


func _available_width() -> int:
	if size.x > 16.0:
		return int(floorf(size.x))
	if custom_minimum_size.x > 16.0:
		return int(floorf(custom_minimum_size.x))
	match _slot_kind:
		SlotKind.OPTION:
			return 360
		SlotKind.PREVIEW:
			return 480
		SlotKind.HERO:
			return 1280
		_:
			return 720


func _clear_children() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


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


static func _find_single_image_run(runs: Array[RichTextRun]) -> RichTextRun:
	var found: RichTextRun = null
	var image_count: int = 0
	for run in runs:
		if run.is_image():
			image_count += 1
			if image_count > 1:
				return null
			found = run
		elif not run.text.strip_edges().is_empty():
			return null
	return found if image_count == 1 else null


static func _rich_variation_for_slot(slot_kind: SlotKind) -> StringName:
	match slot_kind:
		SlotKind.HERO:
			return &"RichHeroLabel"
		SlotKind.ANSWER:
			return &"RichAnswerLabel"
		SlotKind.OPTION:
			return &"RichOptionLabel"
		SlotKind.PREVIEW:
			return &"RichPreviewLabel"
		_:
			return &"RichQuestionLabel"


static func _shrink_flag_for_align(align: HorizontalAlignment) -> Control.SizeFlags:
	match align:
		HORIZONTAL_ALIGNMENT_LEFT:
			return Control.SIZE_SHRINK_BEGIN
		HORIZONTAL_ALIGNMENT_RIGHT:
			return Control.SIZE_SHRINK_END
		_:
			return Control.SIZE_SHRINK_CENTER
