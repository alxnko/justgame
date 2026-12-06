extends SceneTree

## Verification suite for the "Quiet Stage" design system.
## Usage:
##   godot --headless --path . --script res://tools/verify_theme.gd

const THEME_PATH := "res://src/ui/theme/ui_theme.tres"
const FONT_PATH := "res://assets/fonts/GolosText-Variable.ttf"

const REQUIRED_LABEL_VARIATIONS: Array[String] = [
	# Existing (must be preserved)
	"DisplayLabel", "TitleLabel", "SubtitleLabel", "CaptionLabel",
	"MutedLabel", "HintLabel", "TeamNameLabel", "ScoreLabel",
	"RankLabel", "QuestionLabel", "FeedbackLabel", "ValueLabel",
	"SuccessLabel", "DangerLabel", "DotLabel",
	# Quiet Stage scale & semantic extensions
	"MicroLabel", "EyebrowLabel", "SmallLabel", "LeadLabel",
	"HeroLabel", "MetricLabel", "MegaLabel",
	"AccentLabel", "WarningLabel", "InfoLabel", "BoardHeaderLabel",
]

const REQUIRED_BUTTON_VARIATIONS: Array[String] = [
	"PrimaryButton", "SecondaryButton", "GhostButton", "DangerButton",
	"SuccessButton", "BoardButton", "BoardButtonAnswered",
	"AnswerButton", "AnswerCorrectButton", "AnswerWrongButton", "IconButton",
]

const REQUIRED_PANEL_VARIATIONS: Array[String] = [
	"CardPanel", "SoftPanel", "AccentPanel", "DialogPanel",
	"ChoiceCard", "ChoiceCardHover", "ChoiceCardSelected",
	"ChoiceCardCorrect", "ChoiceCardWrong", "ChoiceCardDisabled",
]

const REQUIRED_RICH_VARIATIONS: Array[String] = [
	"RichBodyLabel", "RichQuestionLabel", "RichAnswerLabel",
	"RichOptionLabel", "RichPreviewLabel", "RichHeroLabel",
]

const REQUIRED_ICONS: Array[String] = [
	"settings", "plus", "minus", "trash",
	"chevron_left", "chevron_right", "chevron_down",
	"image", "upload", "download", "play", "arrow_left",
	"check", "x", "maximize", "users", "trophy",
	"search", "more", "monitor", "copy", "eye", "eye_off",
]

var _passed: int = 0
var _failed: int = 0


func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		if detail.is_empty():
			print("[PASS] %s" % label)
		else:
			print("[PASS] %s (%s)" % [label, detail])
	else:
		_failed += 1
		if detail.is_empty():
			print("[FAIL] %s" % label)
		else:
			print("[FAIL] %s (%s)" % [label, detail])


func _initialize() -> void:
	print("=== Quiet Stage Design System Verification ===")
	_verify_saved_theme()
	_verify_fonts_and_weights()
	_verify_cyrillic_glyphs()
	_verify_palettes_and_contrast()
	_verify_settings_and_cache()
	_verify_component_geometry()
	_verify_icons()

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _verify_saved_theme() -> void:
	var loaded: Resource = ResourceLoader.load(THEME_PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(loaded is Theme, "Saved ui_theme.tres loads as Theme")
	if not (loaded is Theme):
		return
	var saved_theme: Theme = loaded as Theme

	var f := FileAccess.open(THEME_PATH, FileAccess.READ)
	var size_bytes := f.get_length() if f != null else 0
	if f != null:
		f.close()
	_check(size_bytes > 20000, "Saved ui_theme.tres is non-trivial", "%d bytes" % size_bytes)

	var light_theme := ThemeFactory.build(DesignPalette.light_palette())
	for pair in [["saved(dark)", saved_theme], ["factory(light)", light_theme]]:
		var tag: String = pair[0]
		var th: Theme = pair[1]
		var missing: Array[String] = []
		for v in REQUIRED_LABEL_VARIATIONS:
			if th.get_type_variation_base(v) != &"Label":
				missing.append(v)
		for v in REQUIRED_BUTTON_VARIATIONS:
			if th.get_type_variation_base(v) != &"Button":
				missing.append(v)
		for v in REQUIRED_PANEL_VARIATIONS:
			if th.get_type_variation_base(v) != &"PanelContainer":
				missing.append(v)
		for v in REQUIRED_RICH_VARIATIONS:
			if th.get_type_variation_base(v) != &"RichTextLabel":
				missing.append(v)
		if th.get_type_variation_base("FlatCheckButton") != &"CheckButton":
			missing.append("FlatCheckButton")
		_check(
			missing.is_empty(),
			"All required variations present in %s" % tag,
			"total=%d" % (
				REQUIRED_LABEL_VARIATIONS.size()
				+ REQUIRED_BUTTON_VARIATIONS.size()
				+ REQUIRED_PANEL_VARIATIONS.size()
				+ REQUIRED_RICH_VARIATIONS.size() + 1
			) if missing.is_empty() else "missing: %s" % ", ".join(missing)
		)


func _verify_fonts_and_weights() -> void:
	var loaded: Resource = ResourceLoader.load(THEME_PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
	var saved_theme: Theme = loaded as Theme
	var default_font: Font = saved_theme.default_font
	_check(default_font != null, "Theme default_font is assigned")
	var font_name := default_font.get_font_name() if default_font != null else ""
	_check(font_name == "Golos Text", "Primary font is Golos Text (no Ubuntu/Arial fallback)", "name=%s" % font_name)

	var ts := TextServerManager.get_primary_interface()
	var sample := "Викторина для команд 2026"
	var hashes: Dictionary = {}
	var prev_width := -1.0
	var monotonic := true
	var weight_widths: Array[String] = []
	for w in DesignTokens.FONT_WEIGHTS:
		var fv := ThemeFactory.make_font(w)
		var rids: Array[RID] = fv.get_rids()
		var width := fv.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
		weight_widths.append("%d:%.1f" % [w, width])
		if prev_width >= 0.0 and width <= prev_width:
			monotonic = false
		prev_width = width
		if not rids.is_empty():
			var idx := ts.font_get_glyph_index(rids[0], 64, "Д".unicode_at(0), 0)
			var contours: Dictionary = ts.font_get_glyph_contours(rids[0], 64, idx)
			var pts: PackedVector3Array = contours.get("points", PackedVector3Array())
			hashes[str(pts).hash()] = true
	_check(
		hashes.size() == DesignTokens.FONT_WEIGHTS.size(),
		"Real variable-font weight outlines for 400..900",
		"distinct_contours=%d/%d" % [hashes.size(), DesignTokens.FONT_WEIGHTS.size()]
	)
	_check(
		monotonic,
		"String widths strictly increase from weight 400 to 900",
		", ".join(weight_widths)
	)

	# Verify saved .tres preserves real weight distinction (regular vs bold)
	var saved_reg: Font = saved_theme.get_font("font", "Label")
	var saved_bold: Font = saved_theme.get_font("font", "BoardButton")
	var w_reg := saved_reg.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
	var w_bold := saved_bold.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x
	var r_reg := saved_reg.get_rids()[0]
	var r_bold := saved_bold.get_rids()[0]
	var idx_d := ts.font_get_glyph_index(r_reg, 64, "Д".unicode_at(0), 0)
	var c_reg := str(ts.font_get_glyph_contours(r_reg, 64, idx_d).get("points", PackedVector3Array())).hash()
	var c_bold := str(ts.font_get_glyph_contours(r_bold, 64, idx_d).get("points", PackedVector3Array())).hash()
	_check(
		c_reg != c_bold and w_bold > w_reg,
		"Reloaded ui_theme.tres preserves variable font weights",
		"regular=%.1f bold=%.1f contours_differ=%s" % [w_reg, w_bold, str(c_reg != c_bold)]
	)

	# Verify tabular figures (`tnum`) on BoardButton / ScoreLabel
	var prop_bold := ThemeFactory.make_font(DesignTokens.WEIGHT_BOLD, 0, false)
	var tab_bold: Font = saved_theme.get_font("font", "ScoreLabel")
	var prop_1111 := prop_bold.get_string_size("1111", HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	var tab_1111 := tab_bold.get_string_size("1111", HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	var tab_8888 := tab_bold.get_string_size("8888", HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	_check(
		tab_1111 > prop_1111 + 10.0 and absf(tab_1111 - tab_8888) <= 4.0,
		"Tabular figures (tnum) active on ScoreLabel / BoardButton",
		"prop_1111=%.1f tab_1111=%.1f tab_8888=%.1f" % [prop_1111, tab_1111, tab_8888]
	)


func _verify_cyrillic_glyphs() -> void:
	var base: FontFile = load(FONT_PATH)
	_check(base != null, "GolosText-Variable.ttf loads as FontFile")
	if base == null:
		return
	var rids: Array[RID] = base.get_rids()
	_check(not rids.is_empty(), "GolosText-Variable.ttf exposes TextServer RID")
	if rids.is_empty():
		return
	var ts := TextServerManager.get_primary_interface()
	var russian_chars := "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя0123456789—«»№?!.,:;+-=%"
	var kyrgyz_chars := "ӨөҮүҢң"
	var ext_cyrillic_chars := "ӘәҒғҚқҰұҺһІі"

	for group in [
		["Russian Cyrillic alphabet + punctuation", russian_chars],
		["Kyrgyz Cyrillic glyphs (ӨөҮүҢң)", kyrgyz_chars],
		["Extended Cyrillic glyphs (ӘәҒғҚқҰұҺһІі)", ext_cyrillic_chars],
	]:
		var label: String = group[0]
		var chars: String = group[1]
		var missing_chars: Array[String] = []
		for i in chars.length():
			var ch := chars.substr(i, 1)
			var glyph := ts.font_get_glyph_index(rids[0], 32, ch.unicode_at(0), 0)
			if glyph == 0:
				missing_chars.append(ch)
		_check(
			missing_chars.is_empty(),
			"%s present in bundled Golos Text" % label,
			"checked=%d chars, missing=0" % chars.length() if missing_chars.is_empty() else "missing: %s" % "".join(missing_chars)
		)


func _verify_palettes_and_contrast() -> void:
	var dark := DesignPalette.dark_palette()
	var light := DesignPalette.light_palette()

	# Dark contrast checks
	var d_text_bg := DesignPalette.contrast_ratio(dark.text, dark.bg)
	var d_text_surf := DesignPalette.contrast_ratio(dark.text, dark.surface)
	var d_text_raised := DesignPalette.contrast_ratio(dark.text, dark.raised)
	var d_muted_bg := DesignPalette.contrast_ratio(dark.muted, dark.bg)
	var d_muted_surf := DesignPalette.contrast_ratio(dark.muted, dark.surface)
	var d_muted_raised := DesignPalette.contrast_ratio(dark.muted, dark.raised)
	var d_accent_ink := DesignPalette.contrast_ratio(dark.accent_ink, dark.accent)
	var d_accent_bg := DesignPalette.contrast_ratio(dark.accent, dark.bg)
	var d_accent_surf := DesignPalette.contrast_ratio(dark.accent, dark.surface)
	var d_success_surf := DesignPalette.contrast_ratio(dark.success, dark.surface)
	var d_danger_surf := DesignPalette.contrast_ratio(dark.danger, dark.surface)
	var d_info_surf := DesignPalette.contrast_ratio(dark.info, dark.surface)

	_check(d_text_bg >= 4.5 and d_text_surf >= 4.5 and d_text_raised >= 4.5,
		"Dark body text contrast >= 4.5",
		"bg=%.2f surf=%.2f raised=%.2f" % [d_text_bg, d_text_surf, d_text_raised])
	_check(d_muted_bg >= 4.5 and d_muted_surf >= 4.5 and d_muted_raised >= 4.5,
		"Dark muted text contrast >= 4.5",
		"bg=%.2f surf=%.2f raised=%.2f" % [d_muted_bg, d_muted_surf, d_muted_raised])
	_check(d_accent_ink >= 4.5, "Dark accent_ink on accent >= 4.5", "%.2f:1" % d_accent_ink)
	_check(d_accent_bg >= 3.0 and d_accent_surf >= 3.0,
		"Dark accent on bg/surface >= 3.0",
		"bg=%.2f surf=%.2f" % [d_accent_bg, d_accent_surf])
	_check(d_success_surf >= 4.5 and d_danger_surf >= 4.5 and d_info_surf >= 4.5,
		"Dark semantic colours on surface >= 4.5",
		"success=%.2f danger=%.2f info=%.2f" % [d_success_surf, d_danger_surf, d_info_surf])

	# Light contrast checks
	var l_text_bg := DesignPalette.contrast_ratio(light.text, light.bg)
	var l_text_surf := DesignPalette.contrast_ratio(light.text, light.surface)
	var l_text_sunken := DesignPalette.contrast_ratio(light.text, light.sunken)
	var l_muted_bg := DesignPalette.contrast_ratio(light.muted, light.bg)
	var l_muted_surf := DesignPalette.contrast_ratio(light.muted, light.surface)
	var l_accent_ink := DesignPalette.contrast_ratio(light.accent_ink, light.accent)
	var l_accent_bg := DesignPalette.contrast_ratio(light.accent, light.bg)
	var l_accent_surf := DesignPalette.contrast_ratio(light.accent, light.surface)
	var l_success_surf := DesignPalette.contrast_ratio(light.success, light.surface)
	var l_danger_surf := DesignPalette.contrast_ratio(light.danger, light.surface)
	var l_info_surf := DesignPalette.contrast_ratio(light.info, light.surface)

	_check(l_text_bg >= 4.5 and l_text_surf >= 4.5 and l_text_sunken >= 4.5,
		"Light body text contrast >= 4.5",
		"bg=%.2f surf=%.2f sunken=%.2f" % [l_text_bg, l_text_surf, l_text_sunken])
	_check(l_muted_bg >= 4.5 and l_muted_surf >= 4.5,
		"Light muted text contrast >= 4.5",
		"bg=%.2f surf=%.2f" % [l_muted_bg, l_muted_surf])
	_check(l_accent_ink >= 3.0, "Light accent_ink on accent >= 3.0 (bold/UI)", "%.2f:1" % l_accent_ink)
	_check(l_accent_bg >= 3.0 and l_accent_surf >= 3.0,
		"Light accent on bg/surface >= 3.0",
		"bg=%.2f surf=%.2f" % [l_accent_bg, l_accent_surf])
	_check(l_success_surf >= 4.5 and l_danger_surf >= 4.5 and l_info_surf >= 4.5,
		"Light semantic colours on surface >= 4.5",
		"success=%.2f danger=%.2f info=%.2f" % [l_success_surf, l_danger_surf, l_info_surf])

	# Auto mode detection
	var auto_default := DesignPalette.palette_for(DesignPalette.MODE_AUTO)
	var auto_dark := DesignPalette.palette_for(DesignPalette.MODE_AUTO, Color("#101218"))
	var auto_light := DesignPalette.palette_for(DesignPalette.MODE_AUTO, Color("#F5F0E6"))
	_check(auto_default.dark and auto_dark.dark and not auto_light.dark,
		"Auto mode resolves dark/light from background luminance",
		"default=%s dark_bg=%s light_bg=%s" % [auto_default.mode, auto_dark.mode, auto_light.mode])

	# Adversarial contrast guardrails
	var forced_dark_white_bg := DesignPalette.palette_for(DesignPalette.MODE_DARK, Color("#FFFFFF"), Color("#111111"))
	var forced_light_black_bg := DesignPalette.palette_for(DesignPalette.MODE_LIGHT, Color("#000000"), Color("#EEEEEE"))
	_check(
		DesignPalette.contrast_ratio(forced_dark_white_bg.text, forced_dark_white_bg.bg) >= 4.5
		and DesignPalette.contrast_ratio(forced_dark_white_bg.accent, forced_dark_white_bg.bg) >= 3.0
		and DesignPalette.contrast_ratio(forced_dark_white_bg.accent_ink, forced_dark_white_bg.accent) >= 4.5,
		"Dark mode contrast guardrails protect adversarial bg/accent",
		"text=%.2f accent=%.2f ink=%.2f" % [
			DesignPalette.contrast_ratio(forced_dark_white_bg.text, forced_dark_white_bg.bg),
			DesignPalette.contrast_ratio(forced_dark_white_bg.accent, forced_dark_white_bg.bg),
			DesignPalette.contrast_ratio(forced_dark_white_bg.accent_ink, forced_dark_white_bg.accent),
		]
	)
	_check(
		DesignPalette.contrast_ratio(forced_light_black_bg.text, forced_light_black_bg.bg) >= 4.5
		and DesignPalette.contrast_ratio(forced_light_black_bg.accent, forced_light_black_bg.surface_opaque()) >= 3.0
		and DesignPalette.contrast_ratio(forced_light_black_bg.accent_ink, forced_light_black_bg.accent) >= 4.5,
		"Light mode contrast guardrails protect adversarial bg/accent",
		"text=%.2f accent=%.2f ink=%.2f" % [
			DesignPalette.contrast_ratio(forced_light_black_bg.text, forced_light_black_bg.bg),
			DesignPalette.contrast_ratio(forced_light_black_bg.accent, forced_light_black_bg.surface_opaque()),
			DesignPalette.contrast_ratio(forced_light_black_bg.accent_ink, forced_light_black_bg.accent),
		]
	)

	# Panel opacity applies ONLY to surface/raised background alpha
	var translucent := dark.with_opacity(0.72)
	_check(
		is_equal_approx(translucent.surface.a, 0.72)
		and is_equal_approx(translucent.raised.a, 0.72)
		and is_equal_approx(translucent.text.a, 1.0)
		and is_equal_approx(translucent.muted.a, 1.0)
		and is_equal_approx(translucent.bg.a, 1.0)
		and is_equal_approx(translucent.line.a, 1.0)
		and is_equal_approx(translucent.accent.a, 1.0),
		"Panel opacity affects only surface/raised alpha, never text or lines"
	)


func _verify_settings_and_cache() -> void:
	ThemeFactory.clear_cache()
	var t_null := ThemeFactory.build_for_settings(null)
	var t_def := ThemeFactory.build_default()
	_check(t_null == t_def, "ThemeFactory caches default theme by palette cache_key")

	var current_settings := AppSettings.new()
	var t_app := ThemeFactory.build_for_settings(current_settings)
	_check(t_app != null and t_app.default_font != null, "ThemeFactory.build_for_settings() accepts current AppSettings")

	var t_dict_light := ThemeFactory.build_for_settings({
		"theme_mode": "light",
		"accent_color": "#2457C5",
		"panel_opacity": 0.85,
	})
	var t_dict_light_2 := ThemeFactory.build_for_settings({
		"theme_mode": "light",
		"accent_color": "#2457C5",
		"panel_opacity": 0.85,
	})
	_check(t_dict_light == t_dict_light_2 and t_dict_light != t_def,
		"ThemeFactory caches custom settings themes distinctly by cache_key")


func _verify_component_geometry() -> void:
	var th := ThemeFactory.build_default()
	var hit_types := [
		["PrimaryButton", "normal"],
		["SecondaryButton", "normal"],
		["GhostButton", "normal"],
		["DangerButton", "normal"],
		["SuccessButton", "normal"],
		["LineEdit", "normal"],
		["OptionButton", "normal"],
	]
	var min_seen := 999.0
	var all_44 := true
	for pair in hit_types:
		var type_name: String = pair[0]
		var box_name: String = pair[1]
		var sb: StyleBoxFlat = th.get_stylebox(box_name, type_name) as StyleBoxFlat
		var font: Font = th.get_font("font", type_name)
		var fsize := th.get_font_size("font_size", type_name)
		var h := font.get_height(fsize) + sb.content_margin_top + sb.content_margin_bottom
		min_seen = minf(min_seen, h)
		if h < float(DesignTokens.MIN_HIT_SIZE):
			all_44 = false
	_check(all_44, "All interactive buttons/inputs meet >= 44px height", "min_height=%.1fpx" % min_seen)

	# Panel shadow discipline: NO shadows on cards; ONE soft large shadow on DialogPanel
	var card_panels := ["CardPanel", "SoftPanel", "AccentPanel", "ChoiceCard", "ChoiceCardHover", "ChoiceCardSelected", "ChoiceCardCorrect", "ChoiceCardWrong", "ChoiceCardDisabled"]
	var cards_shadowless := true
	for p_name in card_panels:
		var box: StyleBoxFlat = th.get_stylebox("panel", p_name) as StyleBoxFlat
		if box == null or box.shadow_size != 0:
			cards_shadowless = false
	var dialog_box: StyleBoxFlat = th.get_stylebox("panel", "DialogPanel") as StyleBoxFlat
	_check(cards_shadowless and dialog_box != null and dialog_box.shadow_size >= 20,
		"Shadow discipline: zero shadows on cards, soft large shadow on DialogPanel",
		"dialog_shadow=%d" % (dialog_box.shadow_size if dialog_box != null else -1))

	# BoardButton tokens
	var board_box: StyleBoxFlat = th.get_stylebox("normal", "BoardButton") as StyleBoxFlat
	var board_size := th.get_font_size("font_size", "BoardButton")
	_check(
		board_box != null and board_box.corner_radius_top_left == DesignTokens.RADIUS_10 and board_size == DesignTokens.TYPE_BOARD_VALUE,
		"BoardButton uses radius=10 and font_size=32",
		"radius=%d size=%d" % [board_box.corner_radius_top_left if board_box != null else -1, board_size]
	)


func _verify_icons() -> void:
	var missing: Array[String] = []
	var bad_size: Array[String] = []
	for icon_name in REQUIRED_ICONS:
		var path := "res://assets/icons/%s.svg" % icon_name
		if not ResourceLoader.exists(path):
			missing.append(icon_name)
			continue
		var tex: Resource = load(path)
		if not (tex is Texture2D):
			bad_size.append(icon_name)
			continue
		var t2d: Texture2D = tex as Texture2D
		if t2d.get_width() != 24 or t2d.get_height() != 24:
			bad_size.append("%s(%dx%d)" % [icon_name, t2d.get_width(), t2d.get_height()])
	_check(
		missing.is_empty() and bad_size.is_empty(),
		"All %d SVG icons exist and import at 24x24" % REQUIRED_ICONS.size(),
		"loaded=%d" % REQUIRED_ICONS.size() if (missing.is_empty() and bad_size.is_empty()) else "missing=%s bad=%s" % [", ".join(missing), ", ".join(bad_size)]
	)
	_check(FileAccess.file_exists("res://assets/icons/LICENSE.txt"), "assets/icons/LICENSE.txt present")
	_check(FileAccess.file_exists("res://assets/fonts/GolosText-OFL.txt"), "assets/fonts/GolosText-OFL.txt present")
