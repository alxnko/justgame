extends SceneTree

## Regenerates `res://src/ui/theme/ui_theme.tres` from `ThemeFactory.build_default()`.
## Usage:
##   godot --headless --path . --script res://tools/build_theme.gd

const OUTPUT_PATH := "res://src/ui/theme/ui_theme.tres"


func _initialize() -> void:
	ThemeFactory.clear_cache()
	var theme := ThemeFactory.build_default()
	if theme == null or theme.default_font == null:
		push_error("ThemeFactory.build_default() produced an incomplete theme.")
		quit(1)
		return

	var err := ResourceSaver.save(theme, OUTPUT_PATH)
	if err != OK:
		push_error("Failed to save theme to %s: %s" % [OUTPUT_PATH, error_string(err)])
		quit(1)
		return

	var types := theme.get_type_list()
	var variations := 0
	var styleboxes := 0
	var fonts := 0
	var colors := 0
	for type_name in types:
		if not String(theme.get_type_variation_base(type_name)).is_empty():
			variations += 1
		styleboxes += theme.get_stylebox_list(type_name).size()
		fonts += theme.get_font_list(type_name).size()
		colors += theme.get_color_list(type_name).size()

	var abs_path := ProjectSettings.globalize_path(OUTPUT_PATH)
	var file_bytes := 0
	var f := FileAccess.open(OUTPUT_PATH, FileAccess.READ)
	if f != null:
		file_bytes = f.get_length()
		f.close()

	print("Quiet Stage theme saved: %s (%d bytes)" % [OUTPUT_PATH, file_bytes])
	print("  types=%d  variations=%d  styleboxes=%d  fonts=%d  colors=%d  abs=%s" % [
		types.size(),
		variations,
		styleboxes,
		fonts,
		colors,
		abs_path,
	])
	quit(0)
