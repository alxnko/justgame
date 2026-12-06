class_name DesignTokens
extends RefCounted

## "Quiet Stage" design tokens: spacing, radii, typography scale, motion,
## hit-target dimensions and layout helpers.
##
## Pure static constants and helpers — no scene-tree or autoload dependencies.

# --- Spacing scale (px): 4 / 8 / 12 / 16 / 20 / 24 / 32 / 40 / 48 / 64 ---
const SPACE_4 := 4
const SPACE_8 := 8
const SPACE_12 := 12
const SPACE_16 := 16
const SPACE_20 := 20
const SPACE_24 := 24
const SPACE_32 := 32
const SPACE_40 := 40
const SPACE_48 := 48
const SPACE_64 := 64

const SPACE_XXS := SPACE_4
const SPACE_XS := SPACE_8
const SPACE_SM := SPACE_12
const SPACE_MD := SPACE_16
const SPACE_LG := SPACE_20
const SPACE_XL := SPACE_24
const SPACE_2XL := SPACE_32
const SPACE_3XL := SPACE_40
const SPACE_4XL := SPACE_48
const SPACE_5XL := SPACE_64

const SPACING_SCALE: Array[int] = [4, 8, 12, 16, 20, 24, 32, 40, 48, 64]

# --- Corner radii (px): 8 / 10 / 12 / 16 ---
const RADIUS_8 := 8
const RADIUS_10 := 10
const RADIUS_12 := 12
const RADIUS_16 := 16

const RADIUS_SM := RADIUS_8
const RADIUS_MD := RADIUS_10
const RADIUS_LG := RADIUS_12
const RADIUS_XL := RADIUS_16

const RADIUS_SCALE: Array[int] = [8, 10, 12, 16]

# --- Type scale (px) ---
const TYPE_MICRO := 11
const TYPE_CAPTION := 12
const TYPE_LABEL := 13
const TYPE_SMALL := 14
const TYPE_BODY := 16
const TYPE_LEAD := 18
const TYPE_SUBTITLE := 22
const TYPE_TITLE := 28
const TYPE_DISPLAY := 36
const TYPE_HERO := 48
const TYPE_METRIC := 64
const TYPE_MEGA := 80

const TYPE_BOARD_VALUE := 32

const TYPE_SCALE: Array[int] = [11, 12, 13, 14, 16, 18, 22, 28, 36, 48, 64, 80]

# --- Font weights (Golos Text variable `wght` axis: 400..900) ---
const WEIGHT_REGULAR := 400
const WEIGHT_MEDIUM := 500
const WEIGHT_SEMIBOLD := 600
const WEIGHT_BOLD := 700
const WEIGHT_EXTRABOLD := 800
const WEIGHT_BLACK := 900

const FONT_WEIGHTS: Array[int] = [400, 500, 600, 700, 800, 900]

# --- Tracking & leading ---
const TRACKING_DISPLAY_EM := -0.02
const TRACKING_EYEBROW_EM := 0.14
const LINE_HEIGHT_BODY := 1.45
const LINE_HEIGHT_TIGHT := 1.15
const LINE_HEIGHT_QUESTION := 1.35

# --- Component dimensions & borders ---
const MIN_HIT_SIZE := 44
const CONTROL_HEIGHT := 44
const BORDER_HAIRLINE := 1
const BORDER_STRONG := 2
const BORDER_FOCUS := 2
const FOCUS_OFFSET := 2
const CARD_PADDING := SPACE_20
const DIALOG_PADDING := SPACE_24
const BUTTON_PAD_X := SPACE_20
const BUTTON_PAD_Y := 11
const ICON_SIZE_SM := 16
const ICON_SIZE_MD := 20
const ICON_SIZE_LG := 24

# --- Opacity rules ---
const OPACITY_DISABLED := 0.40
const OPACITY_BOARD_ANSWERED := 0.35
const OPACITY_BOARD_DISABLED := 0.25

# --- Motion (seconds, cubic ease-out) ---
const MOTION_HOVER := 0.12
const MOTION_PRESS := 0.18
const MOTION_SCREEN := 0.24
const MOTION_SCORE := 0.32

const MOTION_HOVER_MS := 120
const MOTION_PRESS_MS := 180
const MOTION_SCREEN_MS := 240
const MOTION_SCORE_MS := 320

const MOTION_TRANS := Tween.TRANS_CUBIC
const MOTION_EASE := Tween.EASE_OUT


## Converts em-based letter tracking to integer glyph spacing in pixels.
static func tracking_px(font_size: int, em: float) -> int:
	return roundi(float(font_size) * em)


## Computes extra vertical line separation (px) needed to approximate a target
## CSS-style line-height ratio (Golos Text's intrinsic metrics are ~1.20x).
static func line_spacing_px(font_size: int, line_height: float = LINE_HEIGHT_BODY) -> int:
	var natural_ratio := 1.20
	var extra := float(font_size) * maxf(0.0, line_height - natural_ratio)
	return maxi(0, roundi(extra))


## Returns a clamped step from SPACING_SCALE (0..9).
static func space_step(index: int) -> int:
	var clamped := clampi(index, 0, SPACING_SCALE.size() - 1)
	return SPACING_SCALE[clamped]


## Margin vector helpers: Vector4(left, top, right, bottom).
static func margins_all(value: int) -> Vector4:
	var v := float(value)
	return Vector4(v, v, v, v)


static func margins_xy(horizontal: int, vertical: int) -> Vector4:
	var hx := float(horizontal)
	var vy := float(vertical)
	return Vector4(hx, vy, hx, vy)


static func margins(left: int, top: int, right: int, bottom: int) -> Vector4:
	return Vector4(float(left), float(top), float(right), float(bottom))


## Configures a Tween on `node` using Quiet Stage's standard cubic ease-out curve.
static func create_tween(node: Node) -> Tween:
	var tween := node.create_tween()
	tween.set_trans(MOTION_TRANS)
	tween.set_ease(MOTION_EASE)
	return tween


## Clamps an arbitrary radius to the nearest allowed Quiet Stage radius token.
static func snap_radius(value: int) -> int:
	var best := RADIUS_SCALE[0]
	var best_dist := absi(value - best)
	for candidate in RADIUS_SCALE:
		var dist := absi(value - candidate)
		if dist < best_dist:
			best = candidate
			best_dist = dist
	return best
