class_name TitleOverlay
extends PanelContainer
## 起動時タイトルオーバーレイ（王国背景＋ぽよぽよ王様を見せながら開始／続きから／操作確認）

signal start_continue
signal start_new_game

var has_save: bool = false
var info_label: Label

func _init(save_exists: bool, sprites: DotSpriteRegistry = null) -> void:
	has_save = save_exists
	custom_minimum_size = Vector2(460, 320)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.16, 0.92)
	style.border_color = Color(0.98, 0.80, 0.30, 0.95)
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(22)
	add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(vbox)

	if sprites != null:
		var icon := TextureRect.new()
		icon.texture = sprites.get_unit_texture("king_slime", "front")
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.custom_minimum_size = Vector2(64, 64)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		vbox.add_child(icon)

	var title := Label.new()
	title.text = "スライムの王国"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42))
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "〜王冠を被ったスライム王と無限の軍団〜"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color(0.75, 0.86, 1.0))
	vbox.add_child(sub)

	if has_save:
		var cont_btn := Button.new()
		cont_btn.text = "つづきから冒険"
		cont_btn.custom_minimum_size = Vector2(0, 38)
		cont_btn.pressed.connect(func():
			visible = false
			start_continue.emit()
		)
		vbox.add_child(cont_btn)

	var new_btn := Button.new()
	new_btn.text = "はじめから冒険" if has_save else "冒険をはじめる"
	new_btn.custom_minimum_size = Vector2(0, 38)
	new_btn.pressed.connect(func():
		visible = false
		start_new_game.emit()
	)
	vbox.add_child(new_btn)

	info_label = Label.new()
	info_label.text = "矢印/WASD/タップ: 移動 | E: 階段・施設 | V: 視点 | M: 地図 | F: 固有技"
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_label.add_theme_font_size_override("font_size", 11)
	info_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.88))
	vbox.add_child(info_label)
