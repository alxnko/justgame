class_name ThemeFactory
extends RefCounted

## Builds and caches Godot Theme resources for the "Quiet Stage" design system.
##
## Pure factory with zero autoload or file-I/O dependencies. Screens and tools
## obtain themes via `ThemeFactory.build(palette)`, `ThemeFactory.build_default()`,
## or `ThemeFactory.build_for_settings(settings)`.

const FONT_PATH := "res://assets/fonts/GolosText-Variable.ttf"
const TAG_WGHT_FALLBACK := 2003265652 # "wght" OpenType tag
const TAG_TNUM_FALLBACK := 1953396077 # "tnum" OpenType tag

static var _base_font: FontFile = null
static var _font_cache: Dictionary = {}
static var _theme_cache: Dictionary = {}


static func build_default() -> Theme:
	return build(DesignPalette.dark_palette())


static func build(palette: DesignPalette) -> Theme:
	var active_palette := palette if palette != null else DesignPalette.dark_palette()
	var key := active_palette.cache_key()
	if _theme_cache.has(key):
		var cached: Theme = _theme_cache[key]
		if cached != null:
			return cached

	var base := _load_base_font()
	var theme := Theme.new()
	if base == null:
		push_error("ThemeFactory: missing primary font at %s" % FONT_PATH)
		return theme

	var fonts := _create_font_set()
	theme.default_font = fonts["regular"]
	theme.default_font_size = DesignTokens.TYPE_BODY

	_build_labels(theme, active_palette, fonts)
	_build_rich_text(theme, active_palette, fonts)
	_build_buttons(theme, active_palette, fonts)
	_build_inputs(theme, active_palette, fonts)
	_build_panels(theme, active_palette)
	_build_tabs(theme, active_palette, fonts)
	_build_sliders(theme, active_palette)
	_build_progress(theme, active_palette, fonts)
	_build_popups(theme, active_palette, fonts)
	_build_item_list(theme, active_palette, fonts)
	_build_misc(theme, active_palette, fonts)

	_theme_cache[key] = theme
	return theme


## Builds a Theme from an AppSettings instance, a Dictionary, or null.
## Reads optional fields (`theme_mode`, `background_color`/`background`,
## `accent_color`/`accent`, `panel_opacity`/`opacity`) safely so callers work
## before and after settings schema expansions.
static func build_for_settings(settings: Variant) -> Theme:
	if settings == null:
		return build_default()

	var mode := DesignPalette.MODE_AUTO
	var background := Color(0, 0, 0, 0)
	var accent := Color(0, 0, 0, 0)
	var opacity := 1.0

	var raw_mode: Variant = _read_setting(settings, ["theme_mode", "mode"])
	if typeof(raw_mode) == TYPE_STRING and not str(raw_mode).is_empty():
		mode = str(raw_mode)

	var raw_bg: Variant = _read_setting(settings, ["background_color", "background"])
	background = _coerce_optional_color(raw_bg)

	var raw_accent: Variant = _read_setting(settings, ["accent_color", "accent"])
	accent = _coerce_optional_color(raw_accent)

	var raw_opacity: Variant = _read_setting(settings, ["panel_opacity", "opacity"])
	if typeof(raw_opacity) == TYPE_FLOAT or typeof(raw_opacity) == TYPE_INT:
		opacity = clampf(float(raw_opacity), 0.0, 1.0)

	var palette := DesignPalette.palette_for(mode, background, accent, opacity)
	return build(palette)


static func clear_cache() -> void:
	_theme_cache.clear()
	_font_cache.clear()


## Creates (and caches) a FontVariation on GolosText-Variable.ttf using integer
## OpenType tags so Godot 4.7 applies real variable-font weight outlines.
static func make_font(
		weight: int = DesignTokens.WEIGHT_REGULAR,
		tracking_px: int = 0,
		tabular: bool = false,
		italic: bool = false) -> FontVariation:
	var clamped_weight := clampi(weight, DesignTokens.WEIGHT_REGULAR, DesignTokens.WEIGHT_BLACK)
	var key := "%d|%d|%d|%d" % [clamped_weight, tracking_px, int(tabular), int(italic)]
	if _font_cache.has(key):
		var cached: FontVariation = _font_cache[key]
		if cached != null:
			return cached

	var fv := FontVariation.new()
	fv.base_font = _load_base_font()
	var wght_tag := _ot_tag("wght", TAG_WGHT_FALLBACK)
	fv.variation_opentype = {wght_tag: clamped_weight}
	if tabular:
		var tnum_tag := _ot_tag("tnum", TAG_TNUM_FALLBACK)
		fv.opentype_features = {tnum_tag: 1}
	if tracking_px != 0:
		fv.spacing_glyph = tracking_px
	if italic:
		# Subtle 10-degree editorial oblique transform (Golos Text has no italic axis).
		fv.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.18, 1.0), Vector2.ZERO)

	_font_cache[key] = fv
	return fv


## Helper for screens building dynamic choice cards without hardcoding colours.
## Supported states: "normal", "hover", "selected", "correct", "wrong", "disabled".
static func choice_card_style(palette: DesignPalette, state: String = "normal") -> StyleBoxFlat:
	var p := palette if palette != null else DesignPalette.dark_palette()
	var r := DesignTokens.RADIUS_LG
	var pad := DesignTokens.margins_xy(DesignTokens.SPACE_20, DesignTokens.SPACE_16)
	var pad_strong := DesignTokens.margins_xy(DesignTokens.SPACE_20 - 1, DesignTokens.SPACE_16 - 1)
	match state:
		"hover":
			return _flat(_raised_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, r, pad)
		"selected":
			return _flat(_tinted_surface(p, p.accent, 0.12), p.accent, DesignTokens.BORDER_STRONG, r, pad_strong)
		"correct":
			return _flat(_tinted_surface(p, p.success, 0.14), p.success, DesignTokens.BORDER_STRONG, r, pad_strong)
		"wrong":
			return _flat(_tinted_surface(p, p.danger, 0.14), p.danger, DesignTokens.BORDER_STRONG, r, pad_strong)
		"disabled":
			return _flat(
				_with_alpha(p.surface, p.surface.a * DesignTokens.OPACITY_DISABLED),
				_with_alpha(p.line, DesignTokens.OPACITY_DISABLED),
				DesignTokens.BORDER_HAIRLINE,
				r,
				pad
			)
		_:
			return _flat(p.raised, p.line, DesignTokens.BORDER_HAIRLINE, r, pad)


static func _load_base_font() -> FontFile:
	if _base_font == null:
		var loaded: Resource = load(FONT_PATH)
		if loaded is FontFile:
			_base_font = loaded as FontFile
	return _base_font


static func _ot_tag(name: String, fallback: int) -> int:
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		var tag := ts.name_to_tag(name)
		if tag != 0:
			return tag
	return fallback


static func _create_font_set() -> Dictionary:
	return {
		"regular": make_font(DesignTokens.WEIGHT_REGULAR),
		"medium": make_font(DesignTokens.WEIGHT_MEDIUM),
		"semibold": make_font(DesignTokens.WEIGHT_SEMIBOLD),
		"bold": make_font(DesignTokens.WEIGHT_BOLD),
		"extrabold": make_font(DesignTokens.WEIGHT_EXTRABOLD),
		"black": make_font(DesignTokens.WEIGHT_BLACK),
		"italic": make_font(DesignTokens.WEIGHT_REGULAR, 0, false, true),
		"bold_italic": make_font(DesignTokens.WEIGHT_BOLD, 0, false, true),
		"regular_tnum": make_font(DesignTokens.WEIGHT_REGULAR, 0, true),
		"semibold_tnum": make_font(DesignTokens.WEIGHT_SEMIBOLD, 0, true),
		"bold_tnum": make_font(DesignTokens.WEIGHT_BOLD, 0, true),
		"title": make_font(
			DesignTokens.WEIGHT_BOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_TITLE, DesignTokens.TRACKING_DISPLAY_EM)
		),
		"display": make_font(
			DesignTokens.WEIGHT_BOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_DISPLAY, DesignTokens.TRACKING_DISPLAY_EM)
		),
		"hero": make_font(
			DesignTokens.WEIGHT_BOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_HERO, DesignTokens.TRACKING_DISPLAY_EM)
		),
		"hero_bold": make_font(
			DesignTokens.WEIGHT_EXTRABOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_HERO, DesignTokens.TRACKING_DISPLAY_EM)
		),
		"metric": make_font(
			DesignTokens.WEIGHT_BOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_METRIC, DesignTokens.TRACKING_DISPLAY_EM),
			true
		),
		"mega": make_font(
			DesignTokens.WEIGHT_EXTRABOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_MEGA, DesignTokens.TRACKING_DISPLAY_EM),
			true
		),
		"caption": make_font(
			DesignTokens.WEIGHT_SEMIBOLD,
			1
		),
		"eyebrow": make_font(
			DesignTokens.WEIGHT_SEMIBOLD,
			DesignTokens.tracking_px(DesignTokens.TYPE_LABEL, DesignTokens.TRACKING_EYEBROW_EM)
		),
	}


static func _build_labels(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	theme.set_font("font", "Label", fonts["regular"])
	theme.set_font_size("font_size", "Label", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "Label", p.text)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	theme.set_constant("line_spacing", "Label", DesignTokens.line_spacing_px(DesignTokens.TYPE_BODY))

	# --- Existing variations preserved (exact names) ---
	_label_variant(theme, "DisplayLabel", fonts["display"], DesignTokens.TYPE_DISPLAY, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_DISPLAY, DesignTokens.LINE_HEIGHT_TIGHT))
	_label_variant(theme, "TitleLabel", fonts["title"], DesignTokens.TYPE_TITLE, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_TITLE, DesignTokens.LINE_HEIGHT_TIGHT))
	_label_variant(theme, "SubtitleLabel", fonts["medium"], DesignTokens.TYPE_SUBTITLE, p.muted, DesignTokens.line_spacing_px(DesignTokens.TYPE_SUBTITLE, DesignTokens.LINE_HEIGHT_QUESTION))
	_label_variant(theme, "CaptionLabel", fonts["caption"], DesignTokens.TYPE_CAPTION, p.muted, 2)
	_label_variant(theme, "MutedLabel", fonts["regular"], DesignTokens.TYPE_BODY, p.muted, DesignTokens.line_spacing_px(DesignTokens.TYPE_BODY))
	_label_variant(theme, "HintLabel", fonts["regular"], DesignTokens.TYPE_SMALL, p.muted, DesignTokens.line_spacing_px(DesignTokens.TYPE_SMALL))
	_label_variant(theme, "TeamNameLabel", fonts["semibold"], DesignTokens.TYPE_SUBTITLE, p.text, 2)
	_label_variant(theme, "ScoreLabel", fonts["bold_tnum"], DesignTokens.TYPE_TITLE, p.text, 0)
	_label_variant(theme, "RankLabel", fonts["bold_tnum"], DesignTokens.TYPE_SUBTITLE, p.muted, 0)
	_label_variant(theme, "QuestionLabel", fonts["medium"], DesignTokens.TYPE_TITLE, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_TITLE, DesignTokens.LINE_HEIGHT_QUESTION))
	_label_variant(theme, "FeedbackLabel", fonts["semibold"], DesignTokens.TYPE_SUBTITLE, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_SUBTITLE, DesignTokens.LINE_HEIGHT_QUESTION))
	_label_variant(theme, "ValueLabel", fonts["bold_tnum"], DesignTokens.TYPE_LEAD, p.accent, 0)
	_label_variant(theme, "SuccessLabel", fonts["semibold"], DesignTokens.TYPE_LEAD, p.success, 2)
	_label_variant(theme, "DangerLabel", fonts["semibold"], DesignTokens.TYPE_LEAD, p.danger, 2)
	_label_variant(theme, "DotLabel", fonts["regular"], DesignTokens.TYPE_LEAD, p.accent, 0)

	# --- Quiet Stage scale & semantic extensions ---
	_label_variant(theme, "MicroLabel", fonts["medium"], DesignTokens.TYPE_MICRO, p.muted, 1)
	_label_variant(theme, "EyebrowLabel", fonts["eyebrow"], DesignTokens.TYPE_LABEL, p.muted, 2)
	_label_variant(theme, "SmallLabel", fonts["regular"], DesignTokens.TYPE_SMALL, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_SMALL))
	_label_variant(theme, "LeadLabel", fonts["regular"], DesignTokens.TYPE_LEAD, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_LEAD))
	_label_variant(theme, "HeroLabel", fonts["hero"], DesignTokens.TYPE_HERO, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_HERO, DesignTokens.LINE_HEIGHT_TIGHT))
	_label_variant(theme, "MetricLabel", fonts["metric"], DesignTokens.TYPE_METRIC, p.text, 0)
	_label_variant(theme, "MegaLabel", fonts["mega"], DesignTokens.TYPE_MEGA, p.text, 0)
	_label_variant(theme, "AccentLabel", fonts["semibold"], DesignTokens.TYPE_BODY, p.accent, 2)
	_label_variant(theme, "WarningLabel", fonts["semibold"], DesignTokens.TYPE_BODY, p.warning, 2)
	_label_variant(theme, "InfoLabel", fonts["medium"], DesignTokens.TYPE_BODY, p.info, 2)
	_label_variant(theme, "BoardHeaderLabel", fonts["semibold"], DesignTokens.TYPE_SMALL, p.text, 2)


static func _label_variant(
		theme: Theme,
		variant_name: String,
		font: Font,
		size: int,
		color: Color,
		line_spacing: int) -> void:
	theme.set_type_variation(variant_name, "Label")
	theme.set_font("font", variant_name, font)
	theme.set_font_size("font_size", variant_name, size)
	theme.set_color("font_color", variant_name, color)
	theme.set_constant("line_spacing", variant_name, line_spacing)


static func _build_rich_text(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	var sel := _with_alpha(p.accent, 0.28)
	theme.set_color("default_color", "RichTextLabel", p.text)
	theme.set_color("font_selected_color", "RichTextLabel", p.text)
	theme.set_color("selection_color", "RichTextLabel", sel)
	theme.set_color("font_shadow_color", "RichTextLabel", Color(0, 0, 0, 0))
	theme.set_font("normal_font", "RichTextLabel", fonts["regular"])
	theme.set_font("bold_font", "RichTextLabel", fonts["bold"])
	theme.set_font("italics_font", "RichTextLabel", fonts["italic"])
	theme.set_font("bold_italics_font", "RichTextLabel", fonts["bold_italic"])
	theme.set_font("mono_font", "RichTextLabel", fonts["regular_tnum"])
	_set_rich_sizes(theme, "RichTextLabel", DesignTokens.TYPE_BODY)
	theme.set_constant("line_separation", "RichTextLabel", DesignTokens.line_spacing_px(DesignTokens.TYPE_BODY))

	_rich_variant(theme, "RichBodyLabel", fonts["regular"], fonts["bold"], fonts["italic"], fonts["bold_italic"], fonts["regular_tnum"], DesignTokens.TYPE_BODY, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_BODY))
	_rich_variant(theme, "RichQuestionLabel", fonts["medium"], fonts["bold"], fonts["italic"], fonts["bold_italic"], fonts["regular_tnum"], DesignTokens.TYPE_TITLE, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_TITLE, DesignTokens.LINE_HEIGHT_QUESTION))
	_rich_variant(theme, "RichAnswerLabel", fonts["semibold"], fonts["extrabold"], fonts["italic"], fonts["bold_italic"], fonts["semibold_tnum"], DesignTokens.TYPE_SUBTITLE, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_SUBTITLE, DesignTokens.LINE_HEIGHT_QUESTION))
	_rich_variant(theme, "RichOptionLabel", fonts["medium"], fonts["bold"], fonts["italic"], fonts["bold_italic"], fonts["regular_tnum"], DesignTokens.TYPE_LEAD, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_LEAD, DesignTokens.LINE_HEIGHT_QUESTION))
	_rich_variant(theme, "RichPreviewLabel", fonts["regular"], fonts["semibold"], fonts["italic"], fonts["bold_italic"], fonts["regular_tnum"], DesignTokens.TYPE_SMALL, p.muted, DesignTokens.line_spacing_px(DesignTokens.TYPE_SMALL))
	_rich_variant(theme, "RichHeroLabel", fonts["hero"], fonts["hero_bold"], fonts["italic"], fonts["bold_italic"], fonts["metric"], DesignTokens.TYPE_HERO, p.text, DesignTokens.line_spacing_px(DesignTokens.TYPE_HERO, DesignTokens.LINE_HEIGHT_TIGHT))


static func _rich_variant(
		theme: Theme,
		variant_name: String,
		normal_font: Font,
		bold_font: Font,
		italic_font: Font,
		bold_italic_font: Font,
		mono_font: Font,
		size: int,
		color: Color,
		line_sep: int) -> void:
	theme.set_type_variation(variant_name, "RichTextLabel")
	theme.set_color("default_color", variant_name, color)
	theme.set_font("normal_font", variant_name, normal_font)
	theme.set_font("bold_font", variant_name, bold_font)
	theme.set_font("italics_font", variant_name, italic_font)
	theme.set_font("bold_italics_font", variant_name, bold_italic_font)
	theme.set_font("mono_font", variant_name, mono_font)
	_set_rich_sizes(theme, variant_name, size)
	theme.set_constant("line_separation", variant_name, line_sep)


static func _set_rich_sizes(theme: Theme, type_name: String, size: int) -> void:
	theme.set_font_size("normal_font_size", type_name, size)
	theme.set_font_size("bold_font_size", type_name, size)
	theme.set_font_size("italics_font_size", type_name, size)
	theme.set_font_size("bold_italics_font_size", type_name, size)
	theme.set_font_size("mono_font_size", type_name, size)


static func _build_buttons(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	# 16px Golos Text line height = 20px; 12px top + 12px bottom = 44px hit height.
	var std_pad := DesignTokens.margins_xy(DesignTokens.BUTTON_PAD_X, DesignTokens.SPACE_12)
	var ghost_pad := DesignTokens.margins_xy(DesignTokens.SPACE_16, DesignTokens.SPACE_12)
	var icon_pad := DesignTokens.margins_all(10)
	var r_lg := DesignTokens.RADIUS_LG
	var r_md := DesignTokens.RADIUS_MD

	var sec_normal := _flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, r_lg, std_pad)
	var sec_hover := _flat(_surface_hover(p), _line_hover(p), DesignTokens.BORDER_HAIRLINE, r_lg, std_pad)
	var sec_pressed := _flat(_surface_pressed(p), p.line, DesignTokens.BORDER_HAIRLINE, r_lg, std_pad)
	var sec_disabled := _flat(
		_with_alpha(p.surface, p.surface.a * DesignTokens.OPACITY_DISABLED),
		_with_alpha(p.line, DesignTokens.OPACITY_DISABLED),
		DesignTokens.BORDER_HAIRLINE,
		r_lg,
		std_pad
	)
	var std_focus := _focus_box(p.focus, r_lg)
	var text_disabled := _with_alpha(p.text, DesignTokens.OPACITY_DISABLED)

	# Default Button == SecondaryButton
	theme.set_font("font", "Button", fonts["semibold"])
	theme.set_font_size("font_size", "Button", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "Button", p.text)
	theme.set_color("font_hover_color", "Button", p.text)
	theme.set_color("font_pressed_color", "Button", p.text)
	theme.set_color("font_focus_color", "Button", p.text)
	theme.set_color("font_hover_pressed_color", "Button", p.text)
	theme.set_color("font_disabled_color", "Button", text_disabled)
	theme.set_color("font_outline_color", "Button", Color.TRANSPARENT)
	theme.set_color("icon_normal_color", "Button", p.text)
	theme.set_color("icon_hover_color", "Button", p.text)
	theme.set_color("icon_pressed_color", "Button", p.text)
	theme.set_color("icon_focus_color", "Button", p.text)
	theme.set_color("icon_disabled_color", "Button", text_disabled)
	theme.set_constant("h_separation", "Button", DesignTokens.SPACE_8)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_stylebox("normal", "Button", sec_normal)
	theme.set_stylebox("hover", "Button", sec_hover)
	theme.set_stylebox("pressed", "Button", sec_pressed)
	theme.set_stylebox("disabled", "Button", sec_disabled)
	theme.set_stylebox("focus", "Button", std_focus)

	# SecondaryButton (explicit variation)
	_button_variant(
		theme, "SecondaryButton", fonts["semibold"], DesignTokens.TYPE_BODY,
		sec_normal, sec_hover, sec_pressed, sec_disabled, std_focus,
		p.text, p.text, p.text, text_disabled
	)

	# PrimaryButton: amber fill, accent_ink text, 12 radius, 44 height, 20 horizontal
	# Hover +6% lightness, pressed -6%, disabled 40%, focus 2px accent ring offset 2px
	var pri_hover := _shift_lightness(p.accent, 0.06)
	var pri_pressed := _shift_lightness(p.accent, -0.06)
	var pri_disabled_bg := _with_alpha(p.accent, DesignTokens.OPACITY_DISABLED)
	var pri_disabled_ink := _with_alpha(p.accent_ink, DesignTokens.OPACITY_DISABLED)
	_button_variant(
		theme, "PrimaryButton", fonts["semibold"], DesignTokens.TYPE_BODY,
		_flat(p.accent, Color.TRANSPARENT, 0, r_lg, std_pad),
		_flat(pri_hover, Color.TRANSPARENT, 0, r_lg, std_pad),
		_flat(pri_pressed, Color.TRANSPARENT, 0, r_lg, std_pad),
		_flat(pri_disabled_bg, Color.TRANSPARENT, 0, r_lg, std_pad),
		std_focus,
		p.accent_ink, p.accent_ink, p.accent_ink, pri_disabled_ink
	)

	# GhostButton: transparent rest, subtle ink wash hover/pressed
	var ghost_disabled := _with_alpha(p.muted, DesignTokens.OPACITY_DISABLED)
	_button_variant(
		theme, "GhostButton", fonts["medium"], DesignTokens.TYPE_BODY,
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(_with_alpha(p.text, 0.06), Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(_with_alpha(p.text, 0.11), Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, r_lg, ghost_pad),
		std_focus,
		p.muted, p.text, p.text, ghost_disabled
	)

	# DangerButton: transparent red text, red 10% hover, 18% pressed
	_button_variant(
		theme, "DangerButton", fonts["semibold"], DesignTokens.TYPE_BODY,
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(_with_alpha(p.danger, 0.10), Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(_with_alpha(p.danger, 0.18), Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, r_lg, ghost_pad),
		_focus_box(p.danger, r_lg),
		p.danger, p.danger, p.danger, _with_alpha(p.danger, DesignTokens.OPACITY_DISABLED)
	)

	# SuccessButton: quiet tonal success fill & hairline
	_button_variant(
		theme, "SuccessButton", fonts["semibold"], DesignTokens.TYPE_BODY,
		_flat(_with_alpha(p.success, 0.14), _with_alpha(p.success, 0.45), DesignTokens.BORDER_HAIRLINE, r_lg, std_pad),
		_flat(_with_alpha(p.success, 0.22), p.success, DesignTokens.BORDER_HAIRLINE, r_lg, std_pad),
		_flat(_with_alpha(p.success, 0.30), p.success, DesignTokens.BORDER_HAIRLINE, r_lg, std_pad),
		_flat(_with_alpha(p.success, 0.06), _with_alpha(p.success, 0.20), DesignTokens.BORDER_HAIRLINE, r_lg, std_pad),
		_focus_box(p.success, r_lg),
		p.success, p.success, p.success, _with_alpha(p.success, DesignTokens.OPACITY_DISABLED)
	)

	# IconButton: minimum 44x44 hit target
	_button_variant(
		theme, "IconButton", fonts["medium"], DesignTokens.TYPE_BODY,
		_flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, r_md, icon_pad),
		_flat(_surface_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, r_md, icon_pad),
		_flat(_surface_pressed(p), p.line, DesignTokens.BORDER_HAIRLINE, r_md, icon_pad),
		_flat(
			_with_alpha(p.surface, p.surface.a * DesignTokens.OPACITY_DISABLED),
			_with_alpha(p.line, DesignTokens.OPACITY_DISABLED),
			DesignTokens.BORDER_HAIRLINE,
			r_md,
			icon_pad
		),
		_focus_box(p.focus, r_md),
		p.muted, p.text, p.text, ghost_disabled
	)

	# BoardButton: 10 radius, raised surface, 1px line, hover accent line, 32 bold tabular
	# Disabled 25%; answered variant 35%.
	var board_pad := DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8)
	var board_disabled_box := _flat(
		_with_alpha(p.raised, p.raised.a * DesignTokens.OPACITY_BOARD_DISABLED),
		_with_alpha(p.line, DesignTokens.OPACITY_BOARD_DISABLED),
		DesignTokens.BORDER_HAIRLINE,
		r_md,
		board_pad
	)
	var board_disabled_ink := _with_alpha(p.text, DesignTokens.OPACITY_BOARD_DISABLED)
	_button_variant(
		theme, "BoardButton", fonts["bold_tnum"], DesignTokens.TYPE_BOARD_VALUE,
		_flat(p.raised, p.line, DesignTokens.BORDER_HAIRLINE, r_md, board_pad),
		_flat(_raised_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, r_md, board_pad),
		_flat(_surface_pressed(p), p.accent, DesignTokens.BORDER_HAIRLINE, r_md, board_pad),
		board_disabled_box,
		_focus_box(p.focus, r_md),
		p.text, p.accent, p.accent, board_disabled_ink
	)

	var answered_box := _flat(
		_with_alpha(p.raised, p.raised.a * DesignTokens.OPACITY_BOARD_ANSWERED),
		_with_alpha(p.line, DesignTokens.OPACITY_BOARD_ANSWERED),
		DesignTokens.BORDER_HAIRLINE,
		r_md,
		board_pad
	)
	var answered_ink := _with_alpha(p.text, DesignTokens.OPACITY_BOARD_ANSWERED)
	_button_variant(
		theme, "BoardButtonAnswered", fonts["bold_tnum"], DesignTokens.TYPE_BOARD_VALUE,
		answered_box, answered_box, answered_box, answered_box,
		_focus_box(p.focus, r_md),
		answered_ink, answered_ink, answered_ink, answered_ink
	)

	# AnswerButton + AnswerCorrectButton + AnswerWrongButton (preserved for question screen)
	var ans_pad := DesignTokens.margins_xy(DesignTokens.SPACE_20, DesignTokens.SPACE_16)
	var ans_pad_strong := DesignTokens.margins_xy(DesignTokens.SPACE_20 - 1, DesignTokens.SPACE_16 - 1)
	_button_variant(
		theme, "AnswerButton", fonts["medium"], DesignTokens.TYPE_LEAD,
		_flat(p.raised, p.line, DesignTokens.BORDER_HAIRLINE, r_lg, ans_pad),
		_flat(_raised_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, r_lg, ans_pad),
		_flat(_surface_pressed(p), p.accent, DesignTokens.BORDER_HAIRLINE, r_lg, ans_pad),
		_flat(
			_with_alpha(p.surface, p.surface.a * DesignTokens.OPACITY_DISABLED),
			_with_alpha(p.line, DesignTokens.OPACITY_DISABLED),
			DesignTokens.BORDER_HAIRLINE,
			r_lg,
			ans_pad
		),
		std_focus,
		p.text, p.text, p.text, text_disabled
	)

	var ans_correct := _flat(_tinted_surface(p, p.success, 0.14), p.success, DesignTokens.BORDER_STRONG, r_lg, ans_pad_strong)
	_button_variant(
		theme, "AnswerCorrectButton", fonts["semibold"], DesignTokens.TYPE_LEAD,
		ans_correct, ans_correct, ans_correct, ans_correct,
		_focus_box(p.success, r_lg),
		p.success, p.success, p.success, p.success
	)

	var ans_wrong := _flat(_tinted_surface(p, p.danger, 0.14), p.danger, DesignTokens.BORDER_STRONG, r_lg, ans_pad_strong)
	_button_variant(
		theme, "AnswerWrongButton", fonts["semibold"], DesignTokens.TYPE_LEAD,
		ans_wrong, ans_wrong, ans_wrong, ans_wrong,
		_focus_box(p.danger, r_lg),
		p.danger, p.danger, p.danger, p.danger
	)


static func _button_variant(
		theme: Theme,
		variant_name: String,
		font: Font,
		size: int,
		normal: StyleBox,
		hover: StyleBox,
		pressed: StyleBox,
		disabled: StyleBox,
		focus: StyleBox,
		color: Color,
		hover_color: Color,
		pressed_color: Color,
		disabled_color: Color) -> void:
	theme.set_type_variation(variant_name, "Button")
	theme.set_font("font", variant_name, font)
	theme.set_font_size("font_size", variant_name, size)
	theme.set_color("font_color", variant_name, color)
	theme.set_color("font_hover_color", variant_name, hover_color)
	theme.set_color("font_pressed_color", variant_name, pressed_color)
	theme.set_color("font_focus_color", variant_name, hover_color)
	theme.set_color("font_hover_pressed_color", variant_name, pressed_color)
	theme.set_color("font_disabled_color", variant_name, disabled_color)
	theme.set_color("icon_normal_color", variant_name, color)
	theme.set_color("icon_hover_color", variant_name, hover_color)
	theme.set_color("icon_pressed_color", variant_name, pressed_color)
	theme.set_color("icon_focus_color", variant_name, hover_color)
	theme.set_color("icon_disabled_color", variant_name, disabled_color)
	theme.set_stylebox("normal", variant_name, normal)
	theme.set_stylebox("hover", variant_name, hover)
	theme.set_stylebox("pressed", variant_name, pressed)
	theme.set_stylebox("disabled", variant_name, disabled)
	theme.set_stylebox("focus", variant_name, focus)


static func _build_inputs(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	# Sunken surface, 1px line, 12 radius, 44 height (20px font + 12 top + 12 bottom), accent focus.
	var r := DesignTokens.RADIUS_LG
	var input_pad := DesignTokens.margins_xy(14, DesignTokens.SPACE_12)
	var text_pad := DesignTokens.margins_xy(14, DesignTokens.SPACE_12)
	var sel := _with_alpha(p.accent, 0.28)
	var placeholder := p.faint
	var ro_bg := _with_alpha(p.sunken, 0.65)
	var ro_line := _with_alpha(p.line, 0.60)

	theme.set_font("font", "LineEdit", fonts["regular"])
	theme.set_font_size("font_size", "LineEdit", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "LineEdit", p.text)
	theme.set_color("font_uneditable_color", "LineEdit", p.muted)
	theme.set_color("font_placeholder_color", "LineEdit", placeholder)
	theme.set_color("font_selected_color", "LineEdit", p.text)
	theme.set_color("caret_color", "LineEdit", p.accent)
	theme.set_color("selection_color", "LineEdit", sel)
	theme.set_color("clear_button_color", "LineEdit", p.muted)
	theme.set_color("clear_button_color_pressed", "LineEdit", p.accent)
	theme.set_stylebox("normal", "LineEdit", _flat(p.sunken, p.line, DesignTokens.BORDER_HAIRLINE, r, input_pad))
	theme.set_stylebox("focus", "LineEdit", _flat(p.sunken, p.accent, DesignTokens.BORDER_FOCUS, r, input_pad))
	theme.set_stylebox("read_only", "LineEdit", _flat(ro_bg, ro_line, DesignTokens.BORDER_HAIRLINE, r, input_pad))

	theme.set_font("font", "TextEdit", fonts["regular"])
	theme.set_font_size("font_size", "TextEdit", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "TextEdit", p.text)
	theme.set_color("font_readonly_color", "TextEdit", p.muted)
	theme.set_color("font_placeholder_color", "TextEdit", placeholder)
	theme.set_color("font_selected_color", "TextEdit", p.text)
	theme.set_color("caret_color", "TextEdit", p.accent)
	theme.set_color("selection_color", "TextEdit", sel)
	theme.set_color("current_line_color", "TextEdit", _with_alpha(p.text, 0.03))
	theme.set_stylebox("normal", "TextEdit", _flat(p.sunken, p.line, DesignTokens.BORDER_HAIRLINE, r, text_pad))
	theme.set_stylebox("focus", "TextEdit", _flat(p.sunken, p.accent, DesignTokens.BORDER_FOCUS, r, text_pad))
	theme.set_stylebox("read_only", "TextEdit", _flat(ro_bg, ro_line, DesignTokens.BORDER_HAIRLINE, r, text_pad))
	theme.set_constant("line_spacing", "TextEdit", DesignTokens.line_spacing_px(DesignTokens.TYPE_BODY))

	# SpinBox inherits its internal LineEdit styling; set its own spacing/button chrome too.
	theme.set_constant("buttons_width", "SpinBox", 20)
	theme.set_constant("field_and_buttons_separation", "SpinBox", DesignTokens.SPACE_4)
	theme.set_stylebox("up_background", "SpinBox", _flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("up_background_hovered", "SpinBox", _flat(_surface_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("up_background_pressed", "SpinBox", _flat(_surface_pressed(p), p.accent, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("up_background_disabled", "SpinBox", _flat(ro_bg, ro_line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("down_background", "SpinBox", _flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("down_background_hovered", "SpinBox", _flat(_surface_hover(p), p.accent, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("down_background_pressed", "SpinBox", _flat(_surface_pressed(p), p.accent, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))
	theme.set_stylebox("down_background_disabled", "SpinBox", _flat(ro_bg, ro_line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_all(2)))

	var opt_disabled := _with_alpha(p.text, DesignTokens.OPACITY_DISABLED)
	theme.set_font("font", "OptionButton", fonts["medium"])
	theme.set_font_size("font_size", "OptionButton", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "OptionButton", p.text)
	theme.set_color("font_hover_color", "OptionButton", p.text)
	theme.set_color("font_pressed_color", "OptionButton", p.text)
	theme.set_color("font_focus_color", "OptionButton", p.text)
	theme.set_color("font_disabled_color", "OptionButton", opt_disabled)
	theme.set_stylebox("normal", "OptionButton", _flat(p.sunken, p.line, DesignTokens.BORDER_HAIRLINE, r, input_pad))
	theme.set_stylebox("hover", "OptionButton", _flat(p.surface, _line_hover(p), DesignTokens.BORDER_HAIRLINE, r, input_pad))
	theme.set_stylebox("pressed", "OptionButton", _flat(p.sunken, p.accent, DesignTokens.BORDER_HAIRLINE, r, input_pad))
	theme.set_stylebox("disabled", "OptionButton", _flat(ro_bg, ro_line, DesignTokens.BORDER_HAIRLINE, r, input_pad))
	theme.set_stylebox("focus", "OptionButton", _focus_box(p.focus, r))
	theme.set_constant("arrow_margin", "OptionButton", DesignTokens.SPACE_12)
	theme.set_constant("h_separation", "OptionButton", DesignTokens.SPACE_8)


static func _build_panels(theme: Theme, p: DesignPalette) -> void:
	var card_box := _flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_LG, DesignTokens.margins_all(DesignTokens.CARD_PADDING))
	theme.set_stylebox("panel", "PanelContainer", card_box)
	theme.set_stylebox("panel", "Panel", card_box)

	# CardPanel: surface, 1px line, 12 radius, 20 padding, NO shadow
	theme.set_type_variation("CardPanel", "PanelContainer")
	theme.set_stylebox("panel", "CardPanel", card_box)

	# SoftPanel: quiet recessed surface, no shadow
	var soft_bg := Color(p.sunken.r, p.sunken.g, p.sunken.b, p.surface.a)
	theme.set_type_variation("SoftPanel", "PanelContainer")
	theme.set_stylebox(
		"panel",
		"SoftPanel",
		_flat(soft_bg, _with_alpha(p.line, 0.75), DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_MD, DesignTokens.margins_xy(DesignTokens.SPACE_16, DesignTokens.SPACE_12))
	)

	# AccentPanel: subtle warm accent wash, hairline accent border, NO shadow
	theme.set_type_variation("AccentPanel", "PanelContainer")
	theme.set_stylebox(
		"panel",
		"AccentPanel",
		_flat(_tinted_surface(p, p.accent, 0.08), _with_alpha(p.accent, 0.55), DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_LG, DesignTokens.margins_xy(DesignTokens.SPACE_20, DesignTokens.SPACE_16))
	)

	# DialogPanel: ONLY surface with one soft large shadow
	var dialog_box := _flat(p.raised, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_XL, DesignTokens.margins_all(DesignTokens.DIALOG_PADDING))
	dialog_box.shadow_color = Color(0.0, 0.0, 0.0, 0.42) if p.dark else Color(0.08, 0.07, 0.05, 0.16)
	dialog_box.shadow_size = 28
	dialog_box.shadow_offset = Vector2(0.0, 12.0)
	theme.set_type_variation("DialogPanel", "PanelContainer")
	theme.set_stylebox("panel", "DialogPanel", dialog_box)

	# Choice-card PanelContainer variations
	var choice_variants := {
		"ChoiceCard": "normal",
		"ChoiceCardHover": "hover",
		"ChoiceCardSelected": "selected",
		"ChoiceCardCorrect": "correct",
		"ChoiceCardWrong": "wrong",
		"ChoiceCardDisabled": "disabled",
	}
	for variant_name in choice_variants:
		theme.set_type_variation(variant_name, "PanelContainer")
		theme.set_stylebox("panel", variant_name, choice_card_style(p, choice_variants[variant_name]))

	# Tooltips
	theme.set_stylebox(
		"panel",
		"TooltipPanel",
		_flat(p.raised_opaque(), p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8))
	)
	theme.set_color("font_color", "TooltipLabel", p.text)
	theme.set_font_size("font_size", "TooltipLabel", DesignTokens.TYPE_CAPTION)


static func _build_tabs(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	# Quiet underline 2px accent, muted inactive, 13 uppercase tracking (+0.14em).
	var tab_font: Font = fonts["eyebrow"]
	var tab_selected := _tab_underline_box(Color.TRANSPARENT, p.accent)
	var tab_unselected := _tab_underline_box(Color.TRANSPARENT, Color.TRANSPARENT)
	var tab_hovered := _tab_underline_box(_with_alpha(p.text, 0.04), p.line)
	var tab_disabled := _tab_underline_box(Color.TRANSPARENT, Color.TRANSPARENT)
	var tab_focus := _focus_box(p.focus, DesignTokens.RADIUS_SM)
	var disabled_ink := _with_alpha(p.muted, DesignTokens.OPACITY_DISABLED)

	for type_name in ["TabContainer", "TabBar"]:
		theme.set_font("font", type_name, tab_font)
		theme.set_font_size("font_size", type_name, DesignTokens.TYPE_LABEL)
		theme.set_color("font_selected_color", type_name, p.text)
		theme.set_color("font_unselected_color", type_name, p.muted)
		theme.set_color("font_hovered_color", type_name, p.text)
		theme.set_color("font_disabled_color", type_name, disabled_ink)
		theme.set_stylebox("tab_selected", type_name, tab_selected)
		theme.set_stylebox("tab_unselected", type_name, tab_unselected)
		theme.set_stylebox("tab_hovered", type_name, tab_hovered)
		theme.set_stylebox("tab_disabled", type_name, tab_disabled)
		theme.set_stylebox("tab_focus", type_name, tab_focus)
		theme.set_constant("outline_size", type_name, 0)

	theme.set_stylebox(
		"panel",
		"TabContainer",
		_flat(p.surface, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_LG, DesignTokens.margins_all(DesignTokens.CARD_PADDING))
	)
	theme.set_constant("side_margin", "TabContainer", DesignTokens.SPACE_8)
	theme.set_constant("tab_separation", "TabContainer", DesignTokens.SPACE_4)
	theme.set_constant("h_separation", "TabBar", DesignTokens.SPACE_8)


static func _build_sliders(theme: Theme, p: DesignPalette) -> void:
	var track_h := _flat(p.line, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	var fill_h := _flat(p.accent, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	var fill_h_hi := _flat(_shift_lightness(p.accent, 0.06), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	theme.set_stylebox("slider", "HSlider", track_h)
	theme.set_stylebox("grabber_area", "HSlider", fill_h)
	theme.set_stylebox("grabber_area_highlight", "HSlider", fill_h_hi)

	var track_v := _flat(p.line, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	var fill_v := _flat(p.accent, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	var fill_v_hi := _flat(_shift_lightness(p.accent, 0.06), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	theme.set_stylebox("slider", "VSlider", track_v)
	theme.set_stylebox("grabber_area", "VSlider", fill_v)
	theme.set_stylebox("grabber_area_highlight", "VSlider", fill_v_hi)


static func _build_progress(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	theme.set_stylebox("background", "ProgressBar", _flat(p.sunken, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 4)))
	theme.set_stylebox("fill", "ProgressBar", _flat(p.accent, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 4)))
	theme.set_font("font", "ProgressBar", fonts["semibold_tnum"])
	theme.set_font_size("font_size", "ProgressBar", DesignTokens.TYPE_SMALL)
	theme.set_color("font_color", "ProgressBar", p.text)


static func _build_popups(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	var popup_box := _flat(p.raised_opaque(), p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_LG, DesignTokens.margins_all(DesignTokens.SPACE_8))
	popup_box.shadow_color = Color(0.0, 0.0, 0.0, 0.36) if p.dark else Color(0.08, 0.07, 0.05, 0.14)
	popup_box.shadow_size = 20
	popup_box.shadow_offset = Vector2(0.0, 8.0)

	theme.set_stylebox("panel", "PopupMenu", popup_box)
	theme.set_stylebox("hover", "PopupMenu", _flat(_with_alpha(p.text, 0.08), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8)))
	theme.set_stylebox("separator", "PopupMenu", _separator(p.line, false))
	theme.set_font("font", "PopupMenu", fonts["regular"])
	theme.set_font_size("font_size", "PopupMenu", DesignTokens.TYPE_BODY)
	theme.set_font_size("font_separator_size", "PopupMenu", DesignTokens.TYPE_CAPTION)
	theme.set_color("font_color", "PopupMenu", p.text)
	theme.set_color("font_hover_color", "PopupMenu", p.text)
	theme.set_color("font_disabled_color", "PopupMenu", _with_alpha(p.muted, DesignTokens.OPACITY_DISABLED))
	theme.set_color("font_accelerator_color", "PopupMenu", p.muted)
	theme.set_color("font_separator_color", "PopupMenu", p.muted)
	theme.set_constant("v_separation", "PopupMenu", DesignTokens.SPACE_8)
	theme.set_constant("item_start_padding", "PopupMenu", DesignTokens.SPACE_12)
	theme.set_constant("item_end_padding", "PopupMenu", DesignTokens.SPACE_12)
	theme.set_constant("icon_max_width", "PopupMenu", DesignTokens.ICON_SIZE_LG)

	theme.set_stylebox("panel", "PopupPanel", popup_box)
	theme.set_stylebox("panel", "AcceptDialog", _flat(p.raised_opaque(), p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_XL, DesignTokens.margins_all(DesignTokens.DIALOG_PADDING)))
	theme.set_constant("buttons_separation", "AcceptDialog", DesignTokens.SPACE_12)
	theme.set_color("title_color", "Window", p.text)
	theme.set_font("title_font", "Window", fonts["semibold"])
	theme.set_font_size("title_font_size", "Window", DesignTokens.TYPE_BODY)
	theme.set_stylebox("embedded_border", "Window", _flat(p.raised_opaque(), p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_XL, DesignTokens.margins(12, 34, 12, 12)))
	theme.set_stylebox("embedded_unfocused_border", "Window", _flat(p.surface_opaque(), _with_alpha(p.line, 0.7), DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_XL, DesignTokens.margins(12, 34, 12, 12)))


static func _build_item_list(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	theme.set_stylebox("panel", "ItemList", _flat(p.sunken, p.line, DesignTokens.BORDER_HAIRLINE, DesignTokens.RADIUS_LG, DesignTokens.margins_all(DesignTokens.SPACE_8)))
	theme.set_stylebox("focus", "ItemList", _focus_box(p.focus, DesignTokens.RADIUS_LG))
	theme.set_stylebox("selected", "ItemList", _flat(_with_alpha(p.accent, 0.16), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8)))
	theme.set_stylebox("selected_focus", "ItemList", _flat(_with_alpha(p.accent, 0.24), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8)))
	theme.set_stylebox("cursor", "ItemList", _focus_box(p.focus, DesignTokens.RADIUS_SM))
	theme.set_stylebox("cursor_unfocused", "ItemList", _focus_box(p.line, DesignTokens.RADIUS_SM))
	theme.set_font("font", "ItemList", fonts["regular"])
	theme.set_font_size("font_size", "ItemList", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "ItemList", p.text)
	theme.set_color("font_hovered_color", "ItemList", p.text)
	theme.set_color("font_selected_color", "ItemList", p.text)
	theme.set_color("guide_color", "ItemList", _with_alpha(p.line, 0.45))
	theme.set_constant("v_separation", "ItemList", DesignTokens.SPACE_4)
	theme.set_constant("icon_margin", "ItemList", DesignTokens.SPACE_8)
	theme.set_constant("line_separation", "ItemList", 2)


static func _build_misc(theme: Theme, p: DesignPalette, fonts: Dictionary) -> void:
	var disabled_ink := _with_alpha(p.muted, DesignTokens.OPACITY_DISABLED)

	theme.set_font("font", "CheckButton", fonts["medium"])
	theme.set_font_size("font_size", "CheckButton", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "CheckButton", p.text)
	theme.set_color("font_hover_color", "CheckButton", p.text)
	theme.set_color("font_pressed_color", "CheckButton", p.text)
	theme.set_color("font_focus_color", "CheckButton", p.text)
	theme.set_color("font_disabled_color", "CheckButton", disabled_ink)

	var flat_check_pad := DesignTokens.margins_xy(DesignTokens.SPACE_12, DesignTokens.SPACE_8)
	theme.set_type_variation("FlatCheckButton", "CheckButton")
	theme.set_stylebox("normal", "FlatCheckButton", _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, flat_check_pad))
	theme.set_stylebox("hover", "FlatCheckButton", _flat(_with_alpha(p.text, 0.06), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, flat_check_pad))
	theme.set_stylebox("pressed", "FlatCheckButton", _flat(_with_alpha(p.text, 0.10), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, flat_check_pad))
	theme.set_stylebox("disabled", "FlatCheckButton", _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, flat_check_pad))
	theme.set_stylebox("focus", "FlatCheckButton", _focus_box(p.focus, DesignTokens.RADIUS_SM))

	theme.set_font("font", "CheckBox", fonts["regular"])
	theme.set_font_size("font_size", "CheckBox", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "CheckBox", p.text)
	theme.set_color("font_hover_color", "CheckBox", p.text)
	theme.set_color("font_pressed_color", "CheckBox", p.text)
	theme.set_color("font_disabled_color", "CheckBox", disabled_ink)

	theme.set_font("font", "ColorPickerButton", fonts["medium"])
	theme.set_font_size("font_size", "ColorPickerButton", DesignTokens.TYPE_BODY)
	theme.set_color("font_color", "ColorPickerButton", p.text)
	theme.set_color("font_hover_color", "ColorPickerButton", p.text)
	theme.set_color("font_pressed_color", "ColorPickerButton", p.text)

	theme.set_stylebox("separator", "HSeparator", _separator(p.line, false))
	theme.set_stylebox("separator", "VSeparator", _separator(p.line, true))

	# Quiet scrollbars
	var sb_track := _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	var sb_grab := _flat(_with_alpha(p.line, 0.90), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	var sb_hover := _flat(p.muted, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	var sb_pressed := _flat(p.accent, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(3, 0))
	theme.set_stylebox("scroll", "VScrollBar", sb_track)
	theme.set_stylebox("grabber", "VScrollBar", sb_grab)
	theme.set_stylebox("grabber_highlight", "VScrollBar", sb_hover)
	theme.set_stylebox("grabber_pressed", "VScrollBar", sb_pressed)

	var hsb_track := _flat(Color.TRANSPARENT, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	var hsb_grab := _flat(_with_alpha(p.line, 0.90), Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	var hsb_hover := _flat(p.muted, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	var hsb_pressed := _flat(p.accent, Color.TRANSPARENT, 0, DesignTokens.RADIUS_SM, DesignTokens.margins_xy(0, 3))
	theme.set_stylebox("scroll", "HScrollBar", hsb_track)
	theme.set_stylebox("grabber", "HScrollBar", hsb_grab)
	theme.set_stylebox("grabber_highlight", "HScrollBar", hsb_hover)
	theme.set_stylebox("grabber_pressed", "HScrollBar", hsb_pressed)


# --- StyleBox & colour helpers ---

static func _flat(
		bg: Color,
		border: Color,
		border_width: int,
		radius: int,
		margins: Vector4) -> StyleBoxFlat:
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


static func _focus_box(color: Color, radius: int) -> StyleBoxFlat:
	var offset := float(DesignTokens.FOCUS_OFFSET)
	var box := _flat(Color.TRANSPARENT, color, DesignTokens.BORDER_FOCUS, radius + DesignTokens.FOCUS_OFFSET, Vector4.ZERO)
	box.draw_center = false
	box.expand_margin_left = offset
	box.expand_margin_top = offset
	box.expand_margin_right = offset
	box.expand_margin_bottom = offset
	return box


static func _tab_underline_box(bg: Color, underline_color: Color) -> StyleBoxFlat:
	var box := _flat(
		bg,
		underline_color,
		0,
		0,
		DesignTokens.margins(DesignTokens.SPACE_16, DesignTokens.SPACE_12, DesignTokens.SPACE_16, DesignTokens.SPACE_12 - DesignTokens.BORDER_STRONG)
	)
	box.border_width_bottom = DesignTokens.BORDER_STRONG
	box.corner_radius_top_left = DesignTokens.RADIUS_SM
	box.corner_radius_top_right = DesignTokens.RADIUS_SM
	return box


static func _separator(color: Color, vertical: bool) -> StyleBoxLine:
	var line := StyleBoxLine.new()
	line.color = color
	line.thickness = DesignTokens.BORDER_HAIRLINE
	line.vertical = vertical
	return line


static func _with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))


static func _shift_lightness(color: Color, delta: float) -> Color:
	return Color.from_ok_hsl(
		color.ok_hsl_h,
		color.ok_hsl_s,
		clampf(color.ok_hsl_l + delta, 0.0, 1.0),
		color.a
	)


static func _surface_hover(p: DesignPalette) -> Color:
	var shifted := _shift_lightness(p.surface_opaque(), 0.04 if p.dark else -0.03)
	return _with_alpha(shifted, p.surface.a)


static func _surface_pressed(p: DesignPalette) -> Color:
	var shifted := _shift_lightness(p.surface_opaque(), -0.03 if p.dark else -0.06)
	return _with_alpha(shifted, p.surface.a)


static func _raised_hover(p: DesignPalette) -> Color:
	var shifted := _shift_lightness(p.raised_opaque(), 0.04 if p.dark else -0.03)
	return _with_alpha(shifted, p.raised.a)


static func _line_hover(p: DesignPalette) -> Color:
	return _shift_lightness(p.line, 0.08 if p.dark else -0.10)


static func _tinted_surface(p: DesignPalette, tint: Color, weight: float) -> Color:
	var base := p.surface_opaque()
	var mixed := base.lerp(Color(tint.r, tint.g, tint.b, 1.0), clampf(weight, 0.0, 1.0))
	return _with_alpha(mixed, p.surface.a)


static func _read_setting(settings: Variant, keys: Array[String]) -> Variant:
	if settings is Dictionary:
		var dict: Dictionary = settings
		for k in keys:
			if dict.has(k):
				return dict[k]
		return null
	if settings is Object:
		var obj: Object = settings
		for k in keys:
			var val: Variant = obj.get(k)
			if val != null:
				return val
	return null


static func _coerce_optional_color(raw: Variant) -> Color:
	if typeof(raw) == TYPE_COLOR:
		var c: Color = raw
		return c
	if typeof(raw) == TYPE_STRING:
		var s := str(raw).strip_edges()
		if not s.is_empty() and Color.html_is_valid(s):
			return Color.html(s)
	return Color(0, 0, 0, 0)
