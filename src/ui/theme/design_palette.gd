class_name DesignPalette
extends RefCounted

## "Quiet Stage" colour system.
##
## One object holds every named colour used by the UI. States (hover, pressed,
## disabled, tinted panels) are derived by ThemeFactory so that screens never
## invent colours. The shipped dark/light palettes are intentionally fixed; a
## custom background/accent goes through palette_for(), which keeps text,
## muted text and accent contrast inside safe bounds.

const MODE_AUTO := "auto"
const MODE_DARK := "dark"
const MODE_LIGHT := "light"

# --- Dark: warm near-black canvas, warm off-white ink, one amber accent. ---
const DARK_BG := Color("#0B0C0F")
const DARK_SURFACE := Color("#121419")
const DARK_RAISED := Color("#191C23")
const DARK_SUNKEN := Color("#08090C")
const DARK_LINE := Color("#262A33")
const DARK_TEXT := Color("#F4F1EA")
const DARK_MUTED := Color("#A7A29A")
const DARK_FAINT := Color("#6F6A62")
const DARK_ACCENT := Color("#F5B544")
const DARK_ACCENT_INK := Color("#1A1206")
const DARK_SUCCESS := Color("#57C99B")
const DARK_DANGER := Color("#F06A6A")
const DARK_WARNING := Color("#F2B544")
const DARK_INFO := Color("#7AA7FF")
const DARK_FOCUS := Color("#FFD479")

# --- Light: warm paper, near-black ink, deeper amber for white backgrounds. ---
const LIGHT_BG := Color("#F7F3EC")
const LIGHT_SURFACE := Color("#FFFFFF")
const LIGHT_RAISED := Color("#FFFFFF")
const LIGHT_SUNKEN := Color("#EFE9DE")
const LIGHT_LINE := Color("#E1D9CC")
const LIGHT_TEXT := Color("#15161A")
const LIGHT_MUTED := Color("#6B675F")
const LIGHT_FAINT := Color("#928C82")
const LIGHT_ACCENT := Color("#B7791F")
const LIGHT_ACCENT_INK := Color("#FFFFFF")
const LIGHT_SUCCESS := Color("#1F7A5C")
const LIGHT_DANGER := Color("#B3261E")
const LIGHT_WARNING := Color("#F2B544")
const LIGHT_INFO := Color("#2457C5")
const LIGHT_FOCUS := Color("#8A5A12")

const MIN_BODY_CONTRAST := 4.5
const MIN_LARGE_CONTRAST := 3.0
const MIN_UI_CONTRAST := 3.0

var mode: String = MODE_DARK
var dark: bool = true

var bg: Color = DARK_BG
var surface: Color = DARK_SURFACE
var raised: Color = DARK_RAISED
var sunken: Color = DARK_SUNKEN
var line: Color = DARK_LINE
var text: Color = DARK_TEXT
var muted: Color = DARK_MUTED
var faint: Color = DARK_FAINT
var accent: Color = DARK_ACCENT
var accent_ink: Color = DARK_ACCENT_INK
var success: Color = DARK_SUCCESS
var danger: Color = DARK_DANGER
var warning: Color = DARK_WARNING
var info: Color = DARK_INFO
var focus: Color = DARK_FOCUS


static func dark_palette() -> DesignPalette:
	var palette := DesignPalette.new()
	palette.mode = MODE_DARK
	palette.dark = true
	palette.bg = DARK_BG
	palette.surface = DARK_SURFACE
	palette.raised = DARK_RAISED
	palette.sunken = DARK_SUNKEN
	palette.line = DARK_LINE
	palette.text = DARK_TEXT
	palette.muted = DARK_MUTED
	palette.faint = DARK_FAINT
	palette.accent = DARK_ACCENT
	palette.accent_ink = DARK_ACCENT_INK
	palette.success = DARK_SUCCESS
	palette.danger = DARK_DANGER
	palette.warning = DARK_WARNING
	palette.info = DARK_INFO
	palette.focus = DARK_FOCUS
	return palette


static func light_palette() -> DesignPalette:
	var palette := DesignPalette.new()
	palette.mode = MODE_LIGHT
	palette.dark = false
	palette.bg = LIGHT_BG
	palette.surface = LIGHT_SURFACE
	palette.raised = LIGHT_RAISED
	palette.sunken = LIGHT_SUNKEN
	palette.line = LIGHT_LINE
	palette.text = LIGHT_TEXT
	palette.muted = LIGHT_MUTED
	palette.faint = LIGHT_FAINT
	palette.accent = LIGHT_ACCENT
	palette.accent_ink = LIGHT_ACCENT_INK
	palette.success = LIGHT_SUCCESS
	palette.danger = LIGHT_DANGER
	palette.warning = LIGHT_WARNING
	palette.info = LIGHT_INFO
	palette.focus = LIGHT_FOCUS
	return palette


## Resolves a palette for a mode, optional custom canvas colour and accent.
## `background` with alpha 0 keeps the mode's own canvas. In AUTO mode the
## luminance of `background` decides dark vs light (AUTO without a background
## resolves to dark, the shipped default).
static func palette_for(
		mode: String = MODE_AUTO,
		background: Color = Color(0, 0, 0, 0),
		accent: Color = Color(0, 0, 0, 0),
		opacity: float = 1.0) -> DesignPalette:
	var resolved_dark := true
	match mode:
		MODE_DARK:
			resolved_dark = true
		MODE_LIGHT:
			resolved_dark = false
		_:
			if background.a > 0.0:
				resolved_dark = relative_luminance(background) < 0.18
			else:
				resolved_dark = true

	var palette := dark_palette() if resolved_dark else light_palette()
	palette.mode = MODE_DARK if resolved_dark else MODE_LIGHT
	if background.a > 0.0:
		palette.bg = Color(background.r, background.g, background.b, 1.0)
		palette._ensure_canvas_contrast()
	if accent.a > 0.0:
		palette = palette.with_accent(Color(accent.r, accent.g, accent.b, 1.0))
	return palette.with_opacity(opacity)


func clone() -> DesignPalette:
	var copy := DesignPalette.new()
	copy.mode = mode
	copy.dark = dark
	copy.bg = bg
	copy.surface = surface
	copy.raised = raised
	copy.sunken = sunken
	copy.line = line
	copy.text = text
	copy.muted = muted
	copy.faint = faint
	copy.accent = accent
	copy.accent_ink = accent_ink
	copy.success = success
	copy.danger = danger
	copy.warning = warning
	copy.info = info
	copy.focus = focus
	return copy


## Returns a copy with a new accent, deriving a legible ink and focus colour.
func with_accent(color: Color) -> DesignPalette:
	var copy := clone()
	var safe := Color(color.r, color.g, color.b, 1.0)
	if safe.is_equal_approx(accent):
		return copy
	copy.accent = safe
	copy._ensure_accent_contrast()
	copy.accent_ink = _best_ink(copy.accent)
	copy.focus = copy.accent.lightened(0.16) if copy.dark else copy.accent.darkened(0.14)
	return copy


## Returns a copy where only surface/raised background alpha is reduced.
## Text, line and semantic colours stay fully opaque.
func with_opacity(opacity: float) -> DesignPalette:
	var copy := clone()
	var alpha := clampf(opacity, 0.0, 1.0)
	copy.surface.a = alpha
	copy.raised.a = alpha
	return copy


func panel_opacity() -> float:
	return surface.a


func surface_opaque() -> Color:
	return Color(surface.r, surface.g, surface.b, 1.0)


func raised_opaque() -> Color:
	return Color(raised.r, raised.g, raised.b, 1.0)


## Blends a potentially translucent layer colour over the opaque canvas bg.
func composite_over_bg(layer: Color) -> Color:
	var a := clampf(layer.a, 0.0, 1.0)
	return Color(
		lerpf(bg.r, layer.r, a),
		lerpf(bg.g, layer.g, a),
		lerpf(bg.b, layer.b, a),
		1.0
	)


func cache_key() -> String:
	return "%s|%s|%s|%s|%.3f" % [
		mode,
		bg.to_html(true),
		accent.to_html(true),
		accent_ink.to_html(true),
		surface.a,
	]


## Body text must reach 4.5:1; large/decorative text and UI boundaries 3:1.
static func contrast_ratio(a: Color, b: Color) -> float:
	var l1 := relative_luminance(a)
	var l2 := relative_luminance(b)
	var lighter := maxf(l1, l2)
	var darker := minf(l1, l2)
	return (lighter + 0.05) / (darker + 0.05)


static func relative_luminance(color: Color) -> float:
	return 0.2126 * _linearize(color.r) + 0.7152 * _linearize(color.g) + 0.0722 * _linearize(color.b)


static func _linearize(channel: float) -> float:
	var c := clampf(channel, 0.0, 1.0)
	if c <= 0.03928:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


static func _best_ink(background: Color) -> Color:
	var dark_ink := Color("#1A1206")
	var light_ink := Color("#FFFFFF")
	var dark_ratio := contrast_ratio(dark_ink, background)
	var light_ratio := contrast_ratio(light_ink, background)
	return dark_ink if dark_ratio >= light_ratio else light_ink


func _ensure_canvas_contrast() -> void:
	var target := DARK_BG if dark else LIGHT_BG
	var attempts := 0
	while attempts < 32:
		var body_ok := contrast_ratio(text, bg) >= MIN_BODY_CONTRAST
		var muted_ok := contrast_ratio(muted, bg) >= MIN_BODY_CONTRAST
		if body_ok and muted_ok:
			break
		bg = bg.lerp(target, 0.12)
		attempts += 1


func _ensure_accent_contrast() -> void:
	var attempts := 0
	var surf := surface_opaque()
	while (contrast_ratio(accent, bg) < MIN_UI_CONTRAST or contrast_ratio(accent, surf) < MIN_UI_CONTRAST) and attempts < 32:
		accent = accent.lightened(0.05) if dark else accent.darkened(0.05)
		attempts += 1
