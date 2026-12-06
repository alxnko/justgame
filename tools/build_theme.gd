extends SceneTree

## Builds the project's Theme resource from code so it stays reviewable and easy
## to regenerate: `godot --headless --path . --script res://tools/build_theme.gd`

const FONT_PATH := "res://assets/fonts/Ubuntu-Regular.ttf"
const OUTPUT_PATH := "res://src/ui/theme/ui_theme.tres"

const BG := Color("#141722")
const SURFACE := Color("#1c2130")
const SURFACE_ALT := Color("#202638")
const SURFACE_HOVER := Color("#293149")
const SURFACE_PRESSED := Color("#1a1f2d")
const SURFACE_DISABLED := Color("#181c28")
const INPUT_BG := Color("#151925")
const BORDER := Color("#303850")
const BORDER_DIM := Color("#252c3f")
const TEXT := Color("#eef1f8")
const TEXT_BRIGHT := Color("#ffffff")
const MUTED := Color("#9aa4bf")
const MUTED_DIM := Color("#6b7592")
const ACCENT := Color("#6c8cff")
const ACCENT_HOVER := Color("#86a0ff")
const ACCENT_PRESSED := Color("#5878e8")
const SUCCESS := Color("#3ddc97")
const SUCCESS_DARK := Color("#1d3a2e")
const SUCCESS_BORDER := Color("#2b7d5b")
const DANGER := Color("#ef5b6b")
const DANGER_DARK := Color("#351d25")
const DANGER_BORDER := Color("#7d3341")
const WARNING := Color("#ffc857")


func _init() -> void:
	var theme := Theme.new()
	var font: Font = load(FONT_PATH)
	if font == null:
		push_error("Не найден шрифт: %s" % FONT_PATH)
		quit(1)
		return

	var bold := FontVariation.new()
	bold.base_font = font
	bold.variation_embolden = 0.55

	theme.default_font = font
	theme.default_font_size = 18

	_build_labels(theme, bold)
	_build_buttons(theme, bold)
	_build_inputs(theme)
	_build_panels(theme)
	_build_tabs(theme, bold)
	_build_sliders(theme)
	_build_progress(theme)
	_build_popups(theme)
	_build_item_list(theme)
	_build_misc(theme, bold)

	var error := ResourceSaver.save(theme, OUTPUT_PATH)
	if error != OK:
		push_error("Не удалось сохранить тему: %s" % error_string(error))
		quit(1)
		return
	print("Тема сохранена: %s" % OUTPUT_PATH)
	quit()


func _build_labels(theme: Theme, bold: FontVariation) -> void:
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	_label_variant(theme, "DisplayLabel", bold, 46, TEXT_BRIGHT)
	_label_variant(theme, "TitleLabel", bold, 30, TEXT_BRIGHT)
	_label_variant(theme, "SubtitleLabel", null, 18, MUTED)
	_label_variant(theme, "CaptionLabel", null, 14, MUTED_DIM)
	_label_variant(theme, "MutedLabel", null, 16, MUTED)
	_label_variant(theme, "HintLabel", null, 14, MUTED_DIM)
	_label_variant(theme, "TeamNameLabel", bold, 24, TEXT)
	_label_variant(theme, "ScoreLabel", bold, 30, TEXT_BRIGHT)
	_label_variant(theme, "RankLabel", bold, 24, TEXT_BRIGHT)
	_label_variant(theme, "QuestionLabel", null, 26, TEXT_BRIGHT)
	_label_variant(theme, "FeedbackLabel", bold, 24, TEXT_BRIGHT)
	_label_variant(theme, "ValueLabel", bold, 22, WARNING)
	_label_variant(theme, "SuccessLabel", bold, 20, SUCCESS)
	_label_variant(theme, "DangerLabel", bold, 20, DANGER)
	_label_variant(theme, "DotLabel", null, 22, ACCENT)


func _label_variant(theme: Theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	if font != null:
		theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)


func _build_buttons(theme: Theme, bold: FontVariation) -> void:
	theme.set_font_size("font_size", "Button", 18)
	theme.set_font("font", "Button", bold)
	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", TEXT_BRIGHT)
	theme.set_color("font_pressed_color", "Button", TEXT_BRIGHT)
	theme.set_color("font_focus_color", "Button", TEXT_BRIGHT)
	theme.set_color("font_hover_pressed_color", "Button", TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "Button", MUTED_DIM)
	theme.set_color("font_outline_color", "Button", Color.TRANSPARENT)
	theme.set_constant("h_separation", "Button", 8)
	theme.set_constant("outline_size", "Button", 0)
	_stylebox(theme, "Button", "normal", _flat(SURFACE_ALT, BORDER, 1, 10, Vector4(18, 10, 18, 10)))
	_stylebox(theme, "Button", "hover", _flat(SURFACE_HOVER, Color("#46527a"), 1, 10, Vector4(18, 10, 18, 10)))
	_stylebox(theme, "Button", "pressed", _flat(SURFACE_PRESSED, BORDER, 1, 10, Vector4(18, 10, 18, 10)))
	_stylebox(theme, "Button", "disabled", _flat(SURFACE_DISABLED, BORDER_DIM, 1, 10, Vector4(18, 10, 18, 10)))
	_stylebox(theme, "Button", "focus", _focus_box(ACCENT, 10))

	_button_variant(theme, "PrimaryButton", bold, 19,
		_flat(ACCENT, Color.TRANSPARENT, 0, 10, Vector4(22, 11, 22, 11)),
		_flat(ACCENT_HOVER, Color.TRANSPARENT, 0, 10, Vector4(22, 11, 22, 11)),
		_flat(ACCENT_PRESSED, Color.TRANSPARENT, 0, 10, Vector4(22, 11, 22, 11)),
		_flat(Color("#3d4f9c"), Color.TRANSPARENT, 0, 10, Vector4(22, 11, 22, 11)),
		_focus_box(TEXT_BRIGHT, 10),
		TEXT_BRIGHT, TEXT_BRIGHT, TEXT_BRIGHT, Color("#aeb7d4"))

	_button_variant(theme, "GhostButton", bold, 17,
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8, Vector4(12, 8, 12, 8)),
		_flat(Color(1, 1, 1, 0.07), Color.TRANSPARENT, 0, 8, Vector4(12, 8, 12, 8)),
		_flat(Color(1, 1, 1, 0.12), Color.TRANSPARENT, 0, 8, Vector4(12, 8, 12, 8)),
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8, Vector4(12, 8, 12, 8)),
		_focus_box(ACCENT, 8),
		MUTED, TEXT_BRIGHT, TEXT_BRIGHT, MUTED_DIM)

	_button_variant(theme, "DangerButton", bold, 17,
		_flat(DANGER_DARK, DANGER_BORDER, 1, 10, Vector4(16, 9, 16, 9)),
		_flat(Color("#45242e"), DANGER, 1, 10, Vector4(16, 9, 16, 9)),
		_flat(Color("#2b161d"), DANGER_BORDER, 1, 10, Vector4(16, 9, 16, 9)),
		_flat(SURFACE_DISABLED, BORDER_DIM, 1, 10, Vector4(16, 9, 16, 9)),
		_focus_box(DANGER, 10),
		Color("#ffb5be"), TEXT_BRIGHT, TEXT_BRIGHT, MUTED_DIM)

	_button_variant(theme, "SuccessButton", bold, 19,
		_flat(SUCCESS_DARK, SUCCESS_BORDER, 1, 10, Vector4(20, 10, 20, 10)),
		_flat(Color("#255443"), SUCCESS, 1, 10, Vector4(20, 10, 20, 10)),
		_flat(Color("#173029"), SUCCESS_BORDER, 1, 10, Vector4(20, 10, 20, 10)),
		_flat(SURFACE_DISABLED, BORDER_DIM, 1, 10, Vector4(20, 10, 20, 10)),
		_focus_box(SUCCESS, 10),
		Color("#9af3c9"), TEXT_BRIGHT, TEXT_BRIGHT, MUTED_DIM)

	_button_variant(theme, "BoardButton", bold, 26,
		_flat(Color("#202637"), Color("#343e5b"), 1, 12, Vector4(12, 8, 12, 8)),
		_flat(Color("#293451"), ACCENT, 1, 12, Vector4(12, 8, 12, 8)),
		_flat(Color("#1a2030"), BORDER, 1, 12, Vector4(12, 8, 12, 8)),
		_flat(Color("#171b26"), Color("#242a3a"), 1, 12, Vector4(12, 8, 12, 8)),
		_focus_box(ACCENT, 12),
		Color("#eef1f8"), TEXT_BRIGHT, TEXT_BRIGHT, Color("#4c5570"))

	_button_variant(theme, "AnswerButton", bold, 20,
		_flat(Color("#1f2535"), Color("#313a55"), 1, 12, Vector4(18, 13, 18, 13)),
		_flat(Color("#28324c"), ACCENT, 1, 12, Vector4(18, 13, 18, 13)),
		_flat(Color("#1a2030"), BORDER, 1, 12, Vector4(18, 13, 18, 13)),
		_flat(Color("#181c28"), BORDER_DIM, 1, 12, Vector4(18, 13, 18, 13)),
		_focus_box(ACCENT, 12),
		TEXT, TEXT_BRIGHT, TEXT_BRIGHT, MUTED_DIM)

	_button_variant(theme, "AnswerCorrectButton", bold, 20,
		_flat(SUCCESS_DARK, SUCCESS, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(SUCCESS_DARK, SUCCESS, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(SUCCESS_DARK, SUCCESS, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(SUCCESS_DARK, SUCCESS, 2, 12, Vector4(18, 13, 18, 13)),
		_focus_box(SUCCESS, 12),
		Color("#9af3c9"), TEXT_BRIGHT, TEXT_BRIGHT, Color("#9af3c9"))

	_button_variant(theme, "AnswerWrongButton", bold, 20,
		_flat(DANGER_DARK, DANGER, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(DANGER_DARK, DANGER, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(DANGER_DARK, DANGER, 2, 12, Vector4(18, 13, 18, 13)),
		_flat(DANGER_DARK, DANGER, 2, 12, Vector4(18, 13, 18, 13)),
		_focus_box(DANGER, 12),
		Color("#ffb5be"), TEXT_BRIGHT, TEXT_BRIGHT, Color("#ffb5be"))

	_button_variant(theme, "IconButton", bold, 18,
		_flat(SURFACE_ALT, BORDER, 1, 8, Vector4(8, 6, 8, 6)),
		_flat(SURFACE_HOVER, ACCENT, 1, 8, Vector4(8, 6, 8, 6)),
		_flat(SURFACE_PRESSED, BORDER, 1, 8, Vector4(8, 6, 8, 6)),
		_flat(SURFACE_DISABLED, BORDER_DIM, 1, 8, Vector4(8, 6, 8, 6)),
		_focus_box(ACCENT, 8),
		MUTED, TEXT_BRIGHT, TEXT_BRIGHT, MUTED_DIM)


func _button_variant(theme: Theme, name: String, font: Font, size: int,
		normal: StyleBox, hover: StyleBox, pressed: StyleBox, disabled: StyleBox,
		focus: StyleBox, color: Color, hover_color: Color, pressed_color: Color, disabled_color: Color) -> void:
	theme.set_type_variation(name, "Button")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)
	theme.set_color("font_hover_color", name, hover_color)
	theme.set_color("font_pressed_color", name, pressed_color)
	theme.set_color("font_focus_color", name, hover_color)
	theme.set_color("font_hover_pressed_color", name, hover_color)
	theme.set_color("font_disabled_color", name, disabled_color)
	theme.set_stylebox("normal", name, normal)
	theme.set_stylebox("hover", name, hover)
	theme.set_stylebox("pressed", name, pressed)
	theme.set_stylebox("disabled", name, disabled)
	theme.set_stylebox("focus", name, focus)


func _build_inputs(theme: Theme) -> void:
	for type_name in ["LineEdit"]:
		theme.set_color("font_color", type_name, TEXT)
		theme.set_color("font_placeholder_color", type_name, Color(0.6, 0.64, 0.75, 0.6))
		theme.set_color("font_selected_color", type_name, TEXT_BRIGHT)
		theme.set_color("caret_color", type_name, ACCENT)
		theme.set_color("selection_color", type_name, Color(0.42, 0.55, 1.0, 0.35))
		theme.set_color("clear_button_color", type_name, MUTED)
		theme.set_color("clear_button_color_pressed", type_name, ACCENT)
		theme.set_font_size("font_size", type_name, 18)
		theme.set_stylebox("normal", type_name, _flat(INPUT_BG, BORDER, 1, 8, Vector4(12, 8, 12, 8)))
		theme.set_stylebox("focus", type_name, _flat(INPUT_BG, ACCENT, 2, 8, Vector4(11, 7, 11, 7)))
		theme.set_stylebox("read_only", type_name, _flat(Color("#11141d"), BORDER_DIM, 1, 8, Vector4(12, 8, 12, 8)))

	theme.set_color("font_color", "TextEdit", TEXT)
	theme.set_color("font_placeholder_color", "TextEdit", Color(0.6, 0.64, 0.75, 0.6))
	theme.set_color("font_selected_color", "TextEdit", TEXT_BRIGHT)
	theme.set_color("caret_color", "TextEdit", ACCENT)
	theme.set_color("selection_color", "TextEdit", Color(0.42, 0.55, 1.0, 0.35))
	theme.set_color("current_line_color", "TextEdit", Color(1, 1, 1, 0.03))
	theme.set_font_size("font_size", "TextEdit", 17)
	theme.set_stylebox("normal", "TextEdit", _flat(INPUT_BG, BORDER, 1, 8, Vector4(12, 10, 12, 10)))
	theme.set_stylebox("focus", "TextEdit", _flat(INPUT_BG, ACCENT, 2, 8, Vector4(11, 9, 11, 9)))
	theme.set_stylebox("read_only", "TextEdit", _flat(Color("#11141d"), BORDER_DIM, 1, 8, Vector4(12, 10, 12, 10)))
	theme.set_constant("line_separation", "TextEdit", 4)

	theme.set_font_size("font_size", "OptionButton", 17)
	theme.set_color("font_color", "OptionButton", TEXT)
	theme.set_color("font_hover_color", "OptionButton", TEXT_BRIGHT)
	theme.set_color("font_pressed_color", "OptionButton", TEXT_BRIGHT)
	theme.set_color("font_focus_color", "OptionButton", TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "OptionButton", MUTED_DIM)
	theme.set_stylebox("normal", "OptionButton", _flat(INPUT_BG, BORDER, 1, 8, Vector4(12, 7, 12, 7)))
	theme.set_stylebox("hover", "OptionButton", _flat(SURFACE_HOVER, Color("#46527a"), 1, 8, Vector4(12, 7, 12, 7)))
	theme.set_stylebox("pressed", "OptionButton", _flat(SURFACE_PRESSED, BORDER, 1, 8, Vector4(12, 7, 12, 7)))
	theme.set_stylebox("disabled", "OptionButton", _flat(SURFACE_DISABLED, BORDER_DIM, 1, 8, Vector4(12, 7, 12, 7)))
	theme.set_stylebox("focus", "OptionButton", _focus_box(ACCENT, 8))
	theme.set_constant("arrow_margin", "OptionButton", 10)
	theme.set_constant("h_separation", "OptionButton", 8)


func _build_panels(theme: Theme) -> void:
	theme.set_stylebox("panel", "PanelContainer", _flat(SURFACE, BORDER, 1, 14, Vector4(20, 20, 20, 20)))
	theme.set_stylebox("panel", "Panel", _flat(SURFACE, BORDER, 1, 14, Vector4(20, 20, 20, 20)))

	theme.set_type_variation("CardPanel", "PanelContainer")
	theme.set_stylebox("panel", "CardPanel", _flat(SURFACE, BORDER, 1, 16, Vector4(22, 22, 22, 22)))

	theme.set_type_variation("SoftPanel", "PanelContainer")
	theme.set_stylebox("panel", "SoftPanel", _flat(Color("#181c28"), BORDER_DIM, 1, 12, Vector4(16, 14, 16, 14)))

	theme.set_type_variation("AccentPanel", "PanelContainer")
	var accent_panel := _flat(Color("#1a2035"), Color("#34406a"), 1, 12, Vector4(16, 14, 16, 14))
	accent_panel.shadow_color = Color(0, 0, 0, 0.18)
	accent_panel.shadow_size = 10
	theme.set_stylebox("panel", "AccentPanel", accent_panel)

	theme.set_stylebox("panel", "TooltipPanel", _flat(Color("#242a3a"), BORDER, 1, 8, Vector4(10, 6, 10, 6)))
	theme.set_color("font_color", "TooltipLabel", TEXT)
	theme.set_font_size("font_size", "TooltipLabel", 14)


func _build_tabs(theme: Theme, bold: FontVariation) -> void:
	theme.set_font("font", "TabContainer", bold)
	theme.set_font_size("font_size", "TabContainer", 17)
	theme.set_color("font_selected_color", "TabContainer", TEXT_BRIGHT)
	theme.set_color("font_unselected_color", "TabContainer", MUTED)
	theme.set_color("font_hovered_color", "TabContainer", TEXT)
	theme.set_color("font_disabled_color", "TabContainer", MUTED_DIM)
	theme.set_stylebox("panel", "TabContainer", _flat(Color("#171b26"), BORDER, 1, 14, Vector4(16, 16, 16, 16)))
	theme.set_stylebox("tab_selected", "TabContainer", _tab_box(Color("#202638"), ACCENT, true))
	theme.set_stylebox("tab_unselected", "TabContainer", _tab_box(Color("#151925"), Color.TRANSPARENT, false))
	theme.set_stylebox("tab_hovered", "TabContainer", _tab_box(Color("#1d2333"), BORDER, false))
	theme.set_stylebox("tab_disabled", "TabContainer", _tab_box(Color("#141822"), Color.TRANSPARENT, false))
	theme.set_stylebox("tab_focus", "TabContainer", _focus_box(ACCENT, 8))
	theme.set_constant("side_margin", "TabContainer", 8)
	theme.set_constant("tab_separation", "TabContainer", 4)
	theme.set_constant("outline_size", "TabContainer", 0)

	theme.set_font("font", "TabBar", bold)
	theme.set_font_size("font_size", "TabBar", 17)
	theme.set_stylebox("tab_selected", "TabBar", _tab_box(Color("#202638"), ACCENT, true))
	theme.set_stylebox("tab_unselected", "TabBar", _tab_box(Color("#151925"), Color.TRANSPARENT, false))
	theme.set_stylebox("tab_hovered", "TabBar", _tab_box(Color("#1d2333"), BORDER, false))


func _build_sliders(theme: Theme) -> void:
	theme.set_stylebox("slider", "HSlider", _flat(Color("#2a3044"), Color.TRANSPARENT, 0, 4, Vector4(0, 4, 0, 4)))
	theme.set_stylebox("grabber_area", "HSlider", _flat(ACCENT, Color.TRANSPARENT, 0, 4, Vector4(0, 4, 0, 4)))
	theme.set_stylebox("grabber_area_highlight", "HSlider", _flat(ACCENT_HOVER, Color.TRANSPARENT, 0, 4, Vector4(0, 4, 0, 4)))
	theme.set_stylebox("slider", "VSlider", _flat(Color("#2a3044"), Color.TRANSPARENT, 0, 4, Vector4(4, 0, 4, 0)))
	theme.set_stylebox("grabber_area", "VSlider", _flat(ACCENT, Color.TRANSPARENT, 0, 4, Vector4(4, 0, 4, 0)))
	theme.set_stylebox("grabber_area_highlight", "VSlider", _flat(ACCENT_HOVER, Color.TRANSPARENT, 0, 4, Vector4(4, 0, 4, 0)))


func _build_progress(theme: Theme) -> void:
	theme.set_stylebox("background", "ProgressBar", _flat(Color("#171b26"), BORDER_DIM, 1, 7, Vector4(0, 4, 0, 4)))
	theme.set_stylebox("fill", "ProgressBar", _flat(ACCENT, Color.TRANSPARENT, 0, 7, Vector4(0, 4, 0, 4)))
	theme.set_color("font_color", "ProgressBar", MUTED)
	theme.set_font_size("font_size", "ProgressBar", 14)


func _build_popups(theme: Theme) -> void:
	theme.set_stylebox("panel", "PopupMenu", _flat(Color("#1b202e"), BORDER, 1, 10, Vector4(8, 8, 8, 8)))
	theme.set_stylebox("hover", "PopupMenu", _flat(Color("#2a3350"), Color.TRANSPARENT, 0, 6, Vector4(10, 6, 10, 6)))
	theme.set_stylebox("separator", "PopupMenu", _separator())
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_color("font_hover_color", "PopupMenu", TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "PopupMenu", MUTED_DIM)
	theme.set_color("font_accelerator_color", "PopupMenu", MUTED_DIM)
	theme.set_color("font_separator_color", "PopupMenu", MUTED)
	theme.set_font_size("font_size", "PopupMenu", 17)
	theme.set_font_size("font_separator_size", "PopupMenu", 14)
	theme.set_constant("v_separation", "PopupMenu", 6)
	theme.set_constant("item_start_padding", "PopupMenu", 12)
	theme.set_constant("item_end_padding", "PopupMenu", 12)
	theme.set_constant("icon_max_width", "PopupMenu", 24)

	theme.set_stylebox("panel", "PopupPanel", _flat(Color("#1b202e"), BORDER, 1, 10, Vector4(12, 12, 12, 12)))
	theme.set_stylebox("panel", "AcceptDialog", _flat(SURFACE, BORDER, 1, 12, Vector4(20, 18, 20, 18)))
	theme.set_constant("buttons_separation", "AcceptDialog", 10)
	theme.set_color("title_color", "Window", TEXT_BRIGHT)
	theme.set_stylebox("embedded_border", "Window", _flat(SURFACE, BORDER, 1, 12, Vector4(12, 34, 12, 12)))
	theme.set_stylebox("embedded_unfocused_border", "Window", _flat(SURFACE, BORDER_DIM, 1, 12, Vector4(12, 34, 12, 12)))


func _build_item_list(theme: Theme) -> void:
	theme.set_stylebox("panel", "ItemList", _flat(Color("#171b26"), BORDER, 1, 10, Vector4(6, 6, 6, 6)))
	theme.set_stylebox("focus", "ItemList", _focus_box(ACCENT, 10))
	theme.set_stylebox("selected", "ItemList", _flat(Color(0.42, 0.55, 1.0, 0.18), Color.TRANSPARENT, 0, 6, Vector4(8, 5, 8, 5)))
	theme.set_stylebox("selected_focus", "ItemList", _flat(Color(0.42, 0.55, 1.0, 0.3), Color.TRANSPARENT, 0, 6, Vector4(8, 5, 8, 5)))
	theme.set_stylebox("cursor", "ItemList", _focus_box(ACCENT, 6))
	theme.set_stylebox("cursor_unfocused", "ItemList", _focus_box(BORDER, 6))
	theme.set_color("font_color", "ItemList", TEXT)
	theme.set_color("font_selected_color", "ItemList", TEXT_BRIGHT)
	theme.set_color("guide_color", "ItemList", Color(1, 1, 1, 0.04))
	theme.set_font_size("font_size", "ItemList", 16)
	theme.set_constant("v_separation", "ItemList", 4)
	theme.set_constant("icon_margin", "ItemList", 6)
	theme.set_constant("line_separation", "ItemList", 2)


func _build_misc(theme: Theme, bold: FontVariation) -> void:
	theme.set_color("font_color", "CheckButton", TEXT)
	theme.set_color("font_hover_color", "CheckButton", TEXT_BRIGHT)
	theme.set_color("font_pressed_color", "CheckButton", TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "CheckButton", MUTED_DIM)
	theme.set_font("font", "CheckButton", bold)
	theme.set_font_size("font_size", "CheckButton", 17)
	theme.set_type_variation("FlatCheckButton", "CheckButton")
	theme.set_stylebox("normal", "FlatCheckButton", _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8, Vector4(8, 6, 8, 6)))
	theme.set_stylebox("hover", "FlatCheckButton", _flat(Color(1, 1, 1, 0.06), Color.TRANSPARENT, 0, 8, Vector4(8, 6, 8, 6)))
	theme.set_stylebox("pressed", "FlatCheckButton", _flat(Color(1, 1, 1, 0.1), Color.TRANSPARENT, 0, 8, Vector4(8, 6, 8, 6)))
	theme.set_stylebox("disabled", "FlatCheckButton", _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8, Vector4(8, 6, 8, 6)))
	theme.set_stylebox("focus", "FlatCheckButton", _focus_box(ACCENT, 8))

	theme.set_color("font_color", "ColorPickerButton", TEXT)
	theme.set_color("font_hover_color", "ColorPickerButton", TEXT_BRIGHT)
	theme.set_color("font_pressed_color", "ColorPickerButton", TEXT_BRIGHT)
	theme.set_font_size("font_size", "ColorPickerButton", 16)

	theme.set_stylebox("scroll", "VScrollBar", _flat(Color("#141822"), Color.TRANSPARENT, 0, 5, Vector4(3, 0, 3, 0)))
	theme.set_stylebox("grabber", "VScrollBar", _flat(Color("#343d58"), Color.TRANSPARENT, 0, 5, Vector4(3, 0, 3, 0)))
	theme.set_stylebox("grabber_highlight", "VScrollBar", _flat(Color("#46527a"), Color.TRANSPARENT, 0, 5, Vector4(3, 0, 3, 0)))
	theme.set_stylebox("grabber_pressed", "VScrollBar", _flat(ACCENT, Color.TRANSPARENT, 0, 5, Vector4(3, 0, 3, 0)))
	theme.set_stylebox("scroll", "HScrollBar", _flat(Color("#141822"), Color.TRANSPARENT, 0, 5, Vector4(0, 3, 0, 3)))
	theme.set_stylebox("grabber", "HScrollBar", _flat(Color("#343d58"), Color.TRANSPARENT, 0, 5, Vector4(0, 3, 0, 3)))
	theme.set_stylebox("grabber_highlight", "HScrollBar", _flat(Color("#46527a"), Color.TRANSPARENT, 0, 5, Vector4(0, 3, 0, 3)))
	theme.set_stylebox("grabber_pressed", "HScrollBar", _flat(ACCENT, Color.TRANSPARENT, 0, 5, Vector4(0, 3, 0, 3)))

	theme.set_color("font_color", "RichTextLabel", TEXT)
	theme.set_color("default_color", "RichTextLabel", TEXT)
	theme.set_color("selection_color", "RichTextLabel", Color(0.42, 0.55, 1.0, 0.35))
	theme.set_font_size("normal_font_size", "RichTextLabel", 18)


func _flat(bg: Color, border: Color, border_width: int, radius: int, margins: Vector4) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margins.x
	box.content_margin_top = margins.y
	box.content_margin_right = margins.z
	box.content_margin_bottom = margins.w
	box.anti_aliasing = true
	box.anti_aliasing_size = 1.0
	return box


func _focus_box(color: Color, radius: int) -> StyleBoxFlat:
	var box := _flat(Color.TRANSPARENT, color, 2, radius, Vector4(0, 0, 0, 0))
	box.draw_center = false
	box.expand_margin_left = 1.0
	box.expand_margin_top = 1.0
	box.expand_margin_right = 1.0
	box.expand_margin_bottom = 1.0
	return box


func _tab_box(bg: Color, border: Color, selected: bool) -> StyleBoxFlat:
	var box := _flat(bg, border, 2 if selected else 0, 8, Vector4(16, 8, 16, 8))
	box.corner_radius_bottom_left = 0
	box.corner_radius_bottom_right = 0
	if selected:
		box.border_width_left = 0
		box.border_width_right = 0
		box.border_width_bottom = 0
		box.border_width_top = 2
	return box


func _separator() -> StyleBoxLine:
	var line := StyleBoxLine.new()
	line.color = BORDER
	line.thickness = 1
	line.vertical = false
	return line


func _stylebox(theme: Theme, type_name: String, name: String, box: StyleBox) -> void:
	theme.set_stylebox(name, type_name, box)
