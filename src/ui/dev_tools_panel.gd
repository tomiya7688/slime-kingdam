class_name DevToolsPanel
extends PanelContainer
## 開発者ツール：マップ別BGM設定＆試聴／ダンジョン生成スタイル確認＆カスタムマップ設計エディタ

signal message_logged(msg: String)
signal custom_map_applied(floor_data: GameModels.FloorData)

var state: GameState
var dungeon: DungeonManager
var audio: AudioManager
var body: VBoxContainer
var current_tab: String = "bgm"
var edit_floor: GameModels.FloorData = null
var edit_brush: int = 0 # 0=床, 1=壁, 2=下り階段, 3=上り階段, 4=門
var edit_seed: int = 2026
var edit_style: String = "ROOMS"
var map_canvas: Control = null

func _init(game_state: GameState, dungeon_mgr: DungeonManager, audio_mgr: AudioManager) -> void:
	state = game_state
	dungeon = dungeon_mgr
	audio = audio_mgr
	visible = false
	custom_minimum_size = Vector2(900, 580)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.11, 0.17, 0.98)
	style.border_color = Color(0.95, 0.68, 0.28, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)

func open_panel(tab: String = "bgm") -> void:
	current_tab = tab
	if edit_floor == null:
		edit_floor = dungeon.preview_floor_with_style(edit_style, 20, 14, edit_seed)
	visible = true
	_rebuild()

func _rebuild() -> void:
	for c in body.get_children():
		c.queue_free()

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "開発者ツール（マップ別BGM設定 ＆ マップ設計エディタ）"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	header.add_child(title)
	var tab_bgm := Button.new()
	tab_bgm.text = "マップBGM設定"
	tab_bgm.disabled = (current_tab == "bgm")
	tab_bgm.pressed.connect(func():
		current_tab = "bgm"
		_rebuild()
	)
	header.add_child(tab_bgm)
	var tab_map := Button.new()
	tab_map.text = "マップ設計・生成確認"
	tab_map.disabled = (current_tab == "map")
	tab_map.pressed.connect(func():
		current_tab = "map"
		_rebuild()
	)
	header.add_child(tab_map)
	var close_btn := Button.new()
	close_btn.text = "閉じる"
	close_btn.pressed.connect(func(): visible = false)
	header.add_child(close_btn)
	body.add_child(header)

	if current_tab == "bgm":
		_build_bgm_tab()
	else:
		_build_map_tab()

func _build_bgm_tab() -> void:
	var note := Label.new()
	note.text = "マップごとにBGMを割り当て・試聴・保存できます（設定は user://map_audio_config.json へ保存）。"
	body.add_child(note)

	var top_actions := HBoxContainer.new()
	var save_btn := Button.new()
	save_btn.text = "BGM設定を保存"
	save_btn.pressed.connect(func():
		var ok := AudioManager.save_map_bgm_config()
		message_logged.emit("マップBGM設定を保存しました。" if ok else "マップBGM設定の保存に失敗しました。")
	)
	top_actions.add_child(save_btn)
	var stop_btn := Button.new()
	stop_btn.text = "試聴停止"
	stop_btn.pressed.connect(func(): audio.stop_bgm())
	top_actions.add_child(stop_btn)
	body.add_child(top_actions)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list_vbox := VBoxContainer.new()
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(list_vbox)
	body.add_child(scroll)

	var map_entries: Array = [{"id": "kingdom", "name": "スライムの王国", "group": "自国"}]
	for d in GameCatalog.get_dungeons():
		map_entries.append(d)

	var bgm_keys: Array = AudioManager.BGM_PATHS.keys()
	for entry in map_entries:
		var mid: String = String(entry["id"])
		var mname: String = String(entry["name"])
		var mgrp: String = String(entry.get("group", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var lbl := Label.new()
		lbl.text = "[%s] %s (%s)" % [mgrp, mname, mid]
		lbl.custom_minimum_size = Vector2(280, 0)
		row.add_child(lbl)

		var opt := OptionButton.new()
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cur_key: String = AudioManager.resolve_bgm_for_location(mid, mgrp)
		var sel: int = 0
		for i in range(bgm_keys.size()):
			var bk: String = String(bgm_keys[i])
			opt.add_item(String(AudioManager.BGM_LABELS.get(bk, bk)), i)
			opt.set_item_metadata(i, bk)
			if bk == cur_key:
				sel = i
		opt.select(sel)
		opt.item_selected.connect(func(idx):
			var chosen: String = String(opt.get_item_metadata(idx))
			AudioManager.set_map_bgm_override(mid, chosen)
			message_logged.emit("BGM変更: %s -> %s" % [mname, chosen])
			if dungeon.current_dungeon_id == mid:
				audio.play_bgm(chosen)
		)
		row.add_child(opt)

		var play_btn := Button.new()
		play_btn.text = "試聴"
		play_btn.pressed.connect(func():
			var chosen: String = String(opt.get_selected_metadata())
			audio.play_bgm(chosen)
		)
		row.add_child(play_btn)

		var reset_btn := Button.new()
		reset_btn.text = "既定"
		reset_btn.pressed.connect(func():
			AudioManager.clear_map_bgm_override(mid)
			_rebuild()
		)
		row.add_child(reset_btn)
		list_vbox.add_child(row)

func _build_map_tab() -> void:
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 6)

	var style_opt := OptionButton.new()
	for i in range(DungeonManager.GEN_STYLES.size()):
		var st_name: String = String(DungeonManager.GEN_STYLES[i])
		style_opt.add_item("生成:%s" % st_name, i)
		style_opt.set_item_metadata(i, st_name)
		if st_name == edit_style:
			style_opt.select(i)
	style_opt.item_selected.connect(func(idx):
		edit_style = String(style_opt.get_item_metadata(idx))
		edit_floor = dungeon.preview_floor_with_style(edit_style, 20, 14, edit_seed)
		if map_canvas != null:
			map_canvas.queue_redraw()
	)
	ctrl_row.add_child(style_opt)

	var gen_btn := Button.new()
	gen_btn.text = "別シードで生成"
	gen_btn.pressed.connect(func():
		edit_seed += 137
		edit_floor = dungeon.preview_floor_with_style(edit_style, 20, 14, edit_seed)
		if map_canvas != null:
			map_canvas.queue_redraw()
	)
	ctrl_row.add_child(gen_btn)

	var exp_btn := Button.new()
	exp_btn.text = "JSON保存"
	exp_btn.pressed.connect(func():
		var path := "user://custom_map_%s.json" % edit_style.to_lower()
		var ok := save_floor_to_json(edit_floor, path)
		message_logged.emit("カスタムマップを保存: %s" % path if ok else "マップ保存に失敗しました")
	)
	ctrl_row.add_child(exp_btn)

	var apply_btn := Button.new()
	apply_btn.text = "このマップで試遊"
	apply_btn.pressed.connect(func():
		custom_map_applied.emit(edit_floor)
		visible = false
	)
	ctrl_row.add_child(apply_btn)
	body.add_child(ctrl_row)

	# タイルブラシ
	var brush_row := HBoxContainer.new()
	brush_row.add_theme_constant_override("separation", 4)
	for entry in [[0, "床"], [1, "壁"], [2, "下り階段"], [3, "上り階段"], [4, "出発門"]]:
		var bt := int(entry[0])
		var bb := Button.new()
		bb.text = ("▶ " if bt == edit_brush else "") + String(entry[1])
		bb.pressed.connect(func():
			edit_brush = bt
			_rebuild()
		)
		brush_row.add_child(bb)
	body.add_child(brush_row)

	var grid_holder := Control.new()
	grid_holder.custom_minimum_size = Vector2(640, 420)
	grid_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_canvas = grid_holder
	var cell_sz: float = 28.0
	grid_holder.draw.connect(func():
		if edit_floor == null:
			return
		var font: Font = ThemeDB.fallback_font
		for y in range(edit_floor.height):
			for x in range(edit_floor.width):
				var p := Vector2i(x, y)
				var t: int = edit_floor.get_tile(p)
				var r := Rect2(Vector2(x, y) * cell_sz, Vector2(cell_sz - 1, cell_sz - 1))
				var col := Color(0.24, 0.32, 0.24)
				match t:
					1: col = Color(0.16, 0.19, 0.26)
					2: col = Color(0.75, 0.62, 0.20)
					3: col = Color(0.28, 0.62, 0.78)
					4: col = Color(0.68, 0.36, 0.22)
				grid_holder.draw_rect(r, col)
				if t == 2:
					grid_holder.draw_string(font, r.position + Vector2(6, 20), "▼", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
				elif t == 3:
					grid_holder.draw_string(font, r.position + Vector2(6, 20), "▲", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
				elif t == 4:
					grid_holder.draw_string(font, r.position + Vector2(5, 20), "門", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	)
	grid_holder.gui_input.connect(func(ev: InputEvent):
		if edit_floor == null:
			return
		if (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or (ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0):
			var gx: int = int(floor(ev.position.x / cell_sz))
			var gy: int = int(floor(ev.position.y / cell_sz))
			var p := Vector2i(gx, gy)
			if edit_floor.in_bounds(p):
				edit_floor.set_tile(p, edit_brush)
				if edit_brush == 2:
					edit_floor.down_stairs = p
				elif edit_brush == 3:
					edit_floor.up_stairs = p
				grid_holder.queue_redraw()
	)
	body.add_child(grid_holder)

static func save_floor_to_json(f: GameModels.FloorData, path: String) -> bool:
	if f == null:
		return false
	var tiles_arr: Array = []
	for i in range(f.tiles.size()):
		tiles_arr.append(int(f.tiles[i]))
	var payload := {
		"version": 1,
		"dungeon_id": f.dungeon_id,
		"floor_num": f.floor_num,
		"width": f.width,
		"height": f.height,
		"tiles": tiles_arr,
		"up_stairs": [f.up_stairs.x, f.up_stairs.y],
		"down_stairs": [f.down_stairs.x, f.down_stairs.y],
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "  ") + "\n")
	file.close()
	return true

static func load_floor_from_json(path: String) -> GameModels.FloorData:
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("version", 0)) != 1:
		return null
	var f := GameModels.FloorData.new()
	f.dungeon_id = String(parsed.get("dungeon_id", "custom"))
	f.floor_num = int(parsed.get("floor_num", 1))
	f.width = int(parsed.get("width", 20))
	f.height = int(parsed.get("height", 14))
	var ta: Array = parsed.get("tiles", [])
	if ta.size() != f.width * f.height:
		return null
	f.tiles.resize(ta.size())
	for i in range(ta.size()):
		f.tiles[i] = int(ta[i])
	var up: Array = parsed.get("up_stairs", [1, 1])
	var dn: Array = parsed.get("down_stairs", [2, 2])
	f.up_stairs = Vector2i(int(up[0]), int(up[1]))
	f.down_stairs = Vector2i(int(dn[0]), int(dn[1]))
	return f
