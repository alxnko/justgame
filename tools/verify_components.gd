extends SceneTree

## Headless verification suite for Quiet Stage shared UI components.
## Usage:
##   godot --headless --path . --script res://tools/verify_components.gd

const LIGHTBOX_SCENE: PackedScene = preload("res://src/ui/components/image_lightbox.tscn")
const TOAST_SCENE: PackedScene = preload("res://src/ui/components/toast.tscn")
const TEAM_SCORE_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_score_row.tscn")
const RESULT_ROW_SCENE: PackedScene = preload("res://src/ui/components/result_row.tscn")
const CONFIRM_DIALOG_SCENE: PackedScene = preload("res://src/ui/components/confirm_dialog.tscn")
const TEAM_NAME_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_name_row.tscn")

const LONG_RUSSIAN_NAME := "Исследователи Галактики и Хранители Знаний Веков 2026"
const LONG_TOAST_TEXT := "Набор «Большая интеллектуальная викторина по истории науки, культуры и географии мира!» сохранён как черновик"

var _passed: int = 0
var _failed: int = 0
var _stage: Control = null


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
	## SceneTree scripts run _initialize() before the first idle frame, so child
	## nodes added here have not received NOTIFICATION_READY yet and every
	## @onready %UniqueName lookup would still be null. Defer one frame first.
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== Quiet Stage Shared Components Verification ===")
	_stage = Control.new()
	_stage.name = "VerifyStage"
	_stage.size = Vector2(1280.0, 720.0)
	_stage.custom_minimum_size = Vector2(1280.0, 720.0)
	_stage.theme = ThemeFactory.build_default()
	root.add_child(_stage)

	_verify_rich_content_view()
	_verify_choice_card()
	_verify_image_lightbox()
	_verify_toast()
	_verify_team_score_row()
	_verify_result_row()
	_verify_confirm_dialog()
	_verify_team_name_row()

	_stage.queue_free()
	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)




## Unique-name lookups do not resolve from outside the scene, so search by name.
func _find(from_node: Node, node_name: String) -> Node:
	return from_node.find_child(node_name, true, false)

func _make_test_texture(w: int, h: int, col: Color = Color(0.9, 0.7, 0.2, 1.0)) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _verify_rich_content_view() -> void:
	var square_tex := _make_test_texture(200, 200)
	var pano_tex := _make_test_texture(1200, 100)
	var tex_map: Dictionary = {
		"square.png": square_tex,
		"pano.png": pano_tex,
		"a.png": square_tex,
		"b.png": square_tex,
	}
	var loader := func(_qid: String, fname: String) -> Texture2D:
		return tex_map.get(fname, null) as Texture2D

	# 1. fit_image_size clamping for panoramic image
	var fitted_pano := RichContentView.fit_image_size(pano_tex, 240, 320)
	_check(
		fitted_pano.x <= 320.0 and fitted_pano.y > 0.0 and fitted_pano.y <= 240.0 and absf((fitted_pano.x / fitted_pano.y) - 12.0) < 0.8,
		"RichContentView.fit_image_size clamps panoramic image to max_w",
		"fitted=%s" % str(fitted_pano)
	)
	_check(
		RichContentView.fit_image_size(null, 100, 200) == Vector2.ZERO,
		"RichContentView.fit_image_size returns ZERO on null texture"
	)

	# 2. Slot height caps
	var h_q_s := RichContentView.target_height_for(RichContentView.SlotKind.QUESTION, "s", 28)
	var h_q_m := RichContentView.target_height_for(RichContentView.SlotKind.QUESTION, "m", 28)
	var h_q_l := RichContentView.target_height_for(RichContentView.SlotKind.QUESTION, "l", 28)
	var h_hero_l := RichContentView.target_height_for(RichContentView.SlotKind.HERO, "l", 48)
	var h_ans_l := RichContentView.target_height_for(RichContentView.SlotKind.ANSWER, "l", 22)
	var h_opt_l := RichContentView.target_height_for(RichContentView.SlotKind.OPTION, "l", 18)
	var h_prev_l := RichContentView.target_height_for(RichContentView.SlotKind.PREVIEW, "l", 14)
	_check(
		h_q_s == 38 and h_q_m == 98 and h_q_l == 240 and h_hero_l == 320 and h_ans_l == 180 and h_opt_l == 120 and h_prev_l == 140,
		"RichContentView slot height caps match Quiet Stage spec",
		"q=(%d,%d,%d) hero=%d ans=%d opt=%d prev=%d" % [h_q_s, h_q_m, h_q_l, h_hero_l, h_ans_l, h_opt_l, h_prev_l]
	)

	# 3. Plain text + bracket safety ([0, 1] and [H+] NOT stripped as BBCode)
	var view := RichContentView.new()
	view.size = Vector2(640.0, 100.0)
	view.texture_loader = loader
	_stage.add_child(view)

	var bracket_text := "Интервал [0, 1] и концентрация [H+] при [b]pH = 7[/b]"
	view.set_content("q1", bracket_text, RichContentView.SlotKind.QUESTION, 24, HORIZONTAL_ALIGNMENT_CENTER, true)
	var rtl: RichTextLabel = view.get_content_node() as RichTextLabel
	_check(
		rtl != null and not view.is_single_image_mode(),
		"RichContentView plain text uses RichTextLabel"
	)
	_check(
		rtl != null and not rtl.bbcode_enabled and rtl.fit_content and not rtl.scroll_active
		and rtl.focus_mode == Control.FOCUS_NONE
		and rtl.mouse_filter == Control.MOUSE_FILTER_PASS
		and rtl.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		and rtl.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART,
		"RichContentView enforces Godot 4.7.2 RichTextLabel probe invariants"
	)
	var parsed: String = rtl.get_parsed_text() if rtl != null else ""
	_check(
		parsed == bracket_text,
		"RichContentView preserves [0, 1], [H+], [b] literally (no BBCode parsing)",
		"parsed='%s'" % parsed
	)

	# 4. Inline s/m/l images in mixed text + meta click signal
	var clicked_files: Array[String] = []
	view.image_clicked.connect(func(_t: Texture2D, f: String) -> void: clicked_files.append(f))
	view.set_content(
		"q1",
		"Сравните [[img:square.png|s]], [[img:square.png|m]] и [[img:pano.png|l]]!",
		RichContentView.SlotKind.QUESTION,
		24,
		HORIZONTAL_ALIGNMENT_LEFT,
		true
	)
	var mixed_rtl: RichTextLabel = view.get_content_node() as RichTextLabel
	_check(
		mixed_rtl != null and not view.is_single_image_mode(),
		"RichContentView mixed inline s/m/l images use RichTextLabel"
	)
	if mixed_rtl != null:
		mixed_rtl.meta_clicked.emit("pano.png")
	_check(
		clicked_files.size() == 1 and clicked_files[0] == "pano.png",
		"RichContentView emits image_clicked on inline image meta click"
	)

	# 5. Strict single-image fast path (TextureRect)
	view.set_content("q1", "   [[img:square.png|l]]\n", RichContentView.SlotKind.QUESTION, 24, HORIZONTAL_ALIGNMENT_CENTER, true)
	var single_rect: TextureRect = view.get_content_node() as TextureRect
	_check(
		single_rect != null and view.is_single_image_mode()
		and single_rect.expand_mode == TextureRect.EXPAND_IGNORE_SIZE
		and single_rect.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		and single_rect.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		and single_rect.custom_minimum_size.y > 0.0
		and single_rect.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
		"RichContentView strict single-image fast path uses properly configured TextureRect",
		"min_size=%s" % [str(single_rect.custom_minimum_size) if single_rect != null else "<null>"]
	)
	if single_rect != null:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		single_rect.gui_input.emit(ev)
	_check(
		clicked_files.size() == 2 and clicked_files[1] == "square.png",
		"RichContentView single-image TextureRect click emits image_clicked"
	)

	# 6. Multi-image MUST NOT use TextureRect fast path
	view.set_content("q1", "[[img:a.png]] [[img:b.png]]", RichContentView.SlotKind.QUESTION, 24, HORIZONTAL_ALIGNMENT_CENTER, true)
	_check(
		not view.is_single_image_mode() and (view.get_content_node() is RichTextLabel),
		"RichContentView multi-image uses RichTextLabel (NOT TextureRect fast path)"
	)

	# 7. Missing-file placeholder badge (single-image & mixed)
	view.set_content("q1", "[[img:missing.png]]", RichContentView.SlotKind.QUESTION, 24)
	var badge: PanelContainer = view.get_content_node() as PanelContainer
	var badge_lbl: Label = badge.get_node_or_null("MissingImageLabel") as Label if badge != null else null
	_check(
		badge != null and badge_lbl != null and badge_lbl.text == "[нет изображения: missing.png]",
		"RichContentView single missing image renders muted framed badge",
		"text='%s'" % [badge_lbl.text if badge_lbl != null else "<null>"]
	)

	view.set_content("q1", "Фото: [[img:gone.webp]] здесь", RichContentView.SlotKind.QUESTION, 24, HORIZONTAL_ALIGNMENT_CENTER, false)
	var missing_rtl: RichTextLabel = view.get_content_node() as RichTextLabel
	_check(
		missing_rtl != null and missing_rtl.get_parsed_text().contains("[нет изображения: gone.webp]")
		and missing_rtl.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"RichContentView mixed missing image renders inline muted badge & respects interactive=false"
	)

	# 8. Resize rebuild trigger: a narrowing slot must not keep the old width.
	view.set_content("q1", "[[img:pano.png|l]]", RichContentView.SlotKind.QUESTION, 24)
	## Control.size is clamped by the combined minimum size, so drive the slot
	## width the way a real container does.
	view.custom_minimum_size = Vector2(240.0, 0.0)
	view.size = Vector2(240.0, 100.0)
	view.resized.emit()
	var fits_slot: bool = view.get_combined_minimum_size().x <= 240.5
	var after_w: float = (view.get_content_node() as TextureRect).custom_minimum_size.x
	_check(
		fits_slot and after_w <= 240.0,
		"RichContentView re-fits inline image when the slot narrows",
		"combined=%.1f image=%.1f" % [view.get_combined_minimum_size().x, after_w]
	)

	view.queue_free()


func _verify_choice_card() -> void:
	var card := ChoiceCard.new()
	_stage.add_child(card)

	var hit_btn: Button = card.get_hit_button()
	var content_view: RichContentView = card.get_content_view()
	var status_icon: TextureRect = card.get_status_icon()

	_check(
		hit_btn != null and content_view != null and status_icon != null
		and not hit_btn.is_ancestor_of(content_view)
		and (card.get_theme_stylebox("panel") is StyleBoxEmpty),
		"ChoiceCard uses PanelContainer(StyleBoxEmpty) + sibling HitButton/ContentMargin architecture"
	)

	var chosen_indices: Array[int] = []
	card.chosen.connect(func(idx: int) -> void: chosen_indices.append(idx))

	card.set_option(2, "q1", "Вариант с [0, 1] и текстом", 20, false)
	_check(
		hit_btn.theme_type_variation == &"AnswerButton"
		and hit_btn.custom_minimum_size.y >= 62.0
		and not status_icon.visible
		and content_view.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"ChoiceCard NORMAL state configures AnswerButton, hidden StatusIcon, non-interactive RichContentView"
	)

	hit_btn.pressed.emit()
	_check(
		chosen_indices.size() == 1 and chosen_indices[0] == 2,
		"ChoiceCard emits chosen(index) when clicked in interactive NORMAL state"
	)

	card.set_result_state(ChoiceCard.ResultState.CORRECT)
	_check(
		hit_btn.theme_type_variation == &"AnswerCorrectButton"
		and status_icon.visible
		and status_icon.texture == ChoiceCard.ICON_CHECK,
		"ChoiceCard CORRECT state switches to AnswerCorrectButton and shows check.svg StatusIcon"
	)

	card.set_result_state(ChoiceCard.ResultState.WRONG)
	_check(
		hit_btn.theme_type_variation == &"AnswerWrongButton"
		and status_icon.visible
		and status_icon.texture == ChoiceCard.ICON_X,
		"ChoiceCard WRONG state switches to AnswerWrongButton and shows x.svg StatusIcon"
	)

	card.set_result_state(ChoiceCard.ResultState.DISABLED)
	_check(
		hit_btn.disabled and not status_icon.visible,
		"ChoiceCard DISABLED state disables button and hides StatusIcon"
	)

	# Presenter mode must be non-interactive and unfocusable
	card.set_option(0, "q1", "Только для экрана зрителей", 22, true)
	hit_btn.pressed.emit()
	_check(
		hit_btn.focus_mode == Control.FOCUS_NONE
		and hit_btn.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and not hit_btn.disabled
		and chosen_indices.size() == 1,
		"ChoiceCard presenter_mode disables interaction/focus while remaining crisp"
	)

	card.queue_free()


func _verify_image_lightbox() -> void:
	var lightbox: ImageLightbox = LIGHTBOX_SCENE.instantiate() as ImageLightbox
	_stage.add_child(lightbox)
	_check(not lightbox.visible, "ImageLightbox starts hidden")

	var closed_count: Array[int] = [0]
	lightbox.closed.connect(func() -> void: closed_count[0] += 1)

	var tex := _make_test_texture(320, 180)
	lightbox.open(tex, "Снимок телескопа Хаббл")
	var img_view: TextureRect = _find(lightbox, "ImageView") as TextureRect
	var cap_lbl: Label = _find(lightbox, "Caption") as Label
	_check(
		lightbox.visible and img_view.texture == tex and cap_lbl.text == "Снимок телескопа Хаббл",
		"ImageLightbox.open() displays texture and caption"
	)

	lightbox.close()
	_check(
		not lightbox.visible and img_view.texture == null and closed_count[0] == 1,
		"ImageLightbox.close() hides lightbox, clears texture, and emits closed"
	)

	lightbox.queue_free()


func _verify_toast() -> void:
	var toast: AppToast = TOAST_SCENE.instantiate() as AppToast
	toast.size = Vector2(960.0, 540.0)
	_stage.add_child(toast)

	_check(
		AppToast.Kind.ERROR == AppToast.Kind.DANGER,
		"AppToast preserves both Kind.ERROR and Kind.DANGER aliases"
	)

	toast.show_message(LONG_TOAST_TEXT, AppToast.Kind.INFO, 2.0)
	var panel: PanelContainer = _find(toast, "Panel") as PanelContainer
	var msg: Label = _find(toast, "Message") as Label
	var icon: TextureRect = _find(toast, "Icon") as TextureRect
	var info_dot: Panel = _find(toast, "InfoDot") as Panel
	_check(
		toast.visible
		and msg.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
		and panel.custom_minimum_size.x >= AppToast.MIN_PANEL_WIDTH
		and panel.custom_minimum_size.x <= AppToast.MAX_PANEL_WIDTH
		and not icon.visible and info_dot.visible,
		"AppToast wraps long Russian message within bounded width (<=520px) and shows INFO dot",
		"panel_min_w=%.1f" % panel.custom_minimum_size.x
	)

	toast.show_message("Сохранено", AppToast.Kind.SUCCESS, 1.5)
	_check(
		icon.visible and icon.texture == AppToast.ICON_CHECK and not info_dot.visible,
		"AppToast SUCCESS shows check.svg semantic icon"
	)

	toast.show_message("Ошибка сохранения", AppToast.Kind.DANGER, 1.5)
	_check(
		icon.visible and icon.texture == AppToast.ICON_X and not info_dot.visible,
		"AppToast DANGER/ERROR shows x.svg semantic icon"
	)

	toast.queue_free()


func _verify_team_score_row() -> void:
	var row: TeamScoreRow = TEAM_SCORE_ROW_SCENE.instantiate() as TeamScoreRow
	_stage.add_child(row)

	var team := TeamData.new()
	team.name = LONG_RUSSIAN_NAME
	team.score = 1200
	team.color = Color(0.35, 0.78, 0.62, 1.0)

	row.configure(team, true)
	var name_lbl: Label = _find(row, "Name") as Label
	var score_lbl: Label = _find(row, "Score") as Label
	var adjust_box: HBoxContainer = _find(row, "AdjustControls") as HBoxContainer
	var accent_bar: ColorRect = _find(row, "AccentBar") as ColorRect

	_check(
		name_lbl.text == LONG_RUSSIAN_NAME
		and name_lbl.clip_text
		and name_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
		and score_lbl.theme_type_variation == &"ScoreLabel"
		and score_lbl.text == "1200"
		and accent_bar.color.a > 0.5
		and not adjust_box.visible,
		"TeamScoreRow configures long Russian name with ellipsis, ScoreLabel, active accent bar, hidden adjust buttons"
	)

	# Legacy setup/set_current API
	row.setup(team)
	_check(accent_bar.color.a < 0.05, "TeamScoreRow.setup() resets active bar to inactive")
	row.set_current(true)
	_check(accent_bar.color.a > 0.5, "TeamScoreRow.set_current(true) highlights active accent bar")

	# Host score-adjustment hooks
	var deltas: Array[int] = []
	row.score_adjust_requested.connect(func(d: int) -> void: deltas.append(d))
	row.set_host_adjustable(true)
	var minus_btn: Button = _find(row, "MinusButton") as Button
	var plus_btn: Button = _find(row, "PlusButton") as Button
	minus_btn.pressed.emit()
	plus_btn.pressed.emit()
	_check(
		adjust_box.visible and deltas == [-100, 100],
		"TeamScoreRow host adjustment buttons show and emit -100/+100 deltas",
		"deltas=%s" % str(deltas)
	)

	row.queue_free()


func _verify_result_row() -> void:
	var row: ResultRow = RESULT_ROW_SCENE.instantiate() as ResultRow
	_stage.add_child(row)

	var leader := TeamData.new()
	leader.name = LONG_RUSSIAN_NAME
	leader.score = 1500
	leader.color = Color(0.95, 0.71, 0.27, 1.0)

	row.configure(1, leader, true)
	var rank_lbl: Label = _find(row, "Rank") as Label
	var name_lbl: Label = _find(row, "Name") as Label
	var score_lbl: Label = _find(row, "Score") as Label

	_check(
		row.theme_type_variation == &"AccentPanel"
		and rank_lbl.text == "#1"
		and name_lbl.clip_text
		and name_lbl.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS
		and score_lbl.theme_type_variation == &"ScoreLabel"
		and score_lbl.text.begins_with("1500"),
		"ResultRow leader uses AccentPanel, #1 badge, ellipsis-clipped name, formatted ScoreLabel",
		"score='%s'" % score_lbl.text
	)

	var runner_up := TeamData.new()
	runner_up.name = "Вторая команда"
	runner_up.score = 2
	runner_up.color = Color(0.48, 0.65, 1.0, 1.0)
	row.setup(2, runner_up, false)
	_check(
		row.theme_type_variation == &"CardPanel" and rank_lbl.text == "#2" and score_lbl.text.ends_with("очка"),
		"ResultRow non-leader uses CardPanel, #2 badge, Russian pluralization",
		"score='%s'" % score_lbl.text
	)

	row.queue_free()


func _verify_confirm_dialog() -> void:
	var dialog: AppConfirmDialog = CONFIRM_DIALOG_SCENE.instantiate() as AppConfirmDialog
	_stage.add_child(dialog)
	_check(not dialog.visible, "AppConfirmDialog starts hidden")

	var events: Array[String] = []
	dialog.confirmed.connect(func() -> void: events.append("confirmed"))
	dialog.cancelled.connect(func() -> void: events.append("cancelled"))

	dialog.ask(
		"Удалить набор?",
		"Набор «Большая викторина» и все связанные изображения будут удалены без возможности восстановления.",
		"Удалить",
		"Отмена",
		true
	)
	var panel: PanelContainer = _find(dialog, "DialogPanel") as PanelContainer
	var body_lbl: Label = _find(dialog, "BodyLabel") as Label
	var confirm_btn: Button = _find(dialog, "ConfirmButton") as Button
	var cancel_btn: Button = _find(dialog, "CancelButton") as Button

	_check(
		dialog.visible
		and panel.theme_type_variation == &"DialogPanel"
		and body_lbl.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
		and confirm_btn.theme_type_variation == &"DangerButton",
		"AppConfirmDialog.ask() renders DialogPanel, wrapped body, and DangerButton for destructive actions"
	)

	cancel_btn.pressed.emit()
	_check(
		not dialog.visible and events == ["cancelled"],
		"AppConfirmDialog cancel button closes dialog and emits cancelled"
	)

	dialog.ask("Сохранить изменения?", "Вы уверены?", "Сохранить", "Отмена", false)
	_check(
		confirm_btn.theme_type_variation == &"PrimaryButton",
		"AppConfirmDialog uses PrimaryButton for non-destructive actions"
	)
	confirm_btn.pressed.emit()
	_check(
		not dialog.visible and events == ["cancelled", "confirmed"],
		"AppConfirmDialog confirm button closes dialog and emits confirmed"
	)

	dialog.queue_free()


func _verify_team_name_row() -> void:
	var row: TeamNameRow = TEAM_NAME_ROW_SCENE.instantiate() as TeamNameRow
	_stage.add_child(row)
	row.setup(0, Color(0.95, 0.71, 0.27, 1.0), "Команда 1")
	var edit: LineEdit = _find(row, "NameEdit") as LineEdit
	edit.text = "  Альфа  "
	_check(
		row.get_team_name() == "Альфа" and edit.custom_minimum_size.y >= float(DesignTokens.CONTROL_HEIGHT),
		"TeamNameRow preserves API and meets >=44px control height"
	)
	row.queue_free()
