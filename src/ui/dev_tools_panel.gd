class_name DevToolsPanel
extends PanelContainer
## 開発者ツール：マップ別BGM設定＆試聴／固定マップ設計エディタ（街・施設・ストーリー・固定構造ダンジョン）＆ランダム生成確認

signal message_logged(msg: String)
signal custom_map_applied(floor_data: GameModels.FloorData)

var state: GameState
var dungeon: DungeonManager
var audio: AudioManager
var body: VBoxContainer
var current_tab: String = "bgm"
var edit_floor: GameModels.FloorData = null
# ブラシ: 0=床, 1=壁, 2=下り階段, 3=上り階段, 4=出発門, 10=開始位置S, 11=王座, 12=やくそう, 13=固定敵
var edit_brush: int = 0
var edit_seed: int = 2026
var edit_style: String = "ROOMS"
var edit_category: String = "fixed_dungeon"
var edit_map_id: String = "custom_map"
var edit_map_name: String = "カスタム固定マップ"
var edit_bgm_id: String = ""
var edit_enemy_arch: String = "green_slime"
var edit_ev_title: String = "碑文"
var edit_ev_text: String = "ここに刻まれた文字を読んだ。"
var edit_ev_gold: int = 50
var map_canvas: Control = null

func _init(game_state: GameState, dungeon_mgr: DungeonManager, audio_mgr: AudioManager) -> void:
	state = game_state
	dungeon = dungeon_mgr
	audio = audio_mgr
	visible = false
	custom_minimum_size = Vector2(920, 620)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.11, 0.17, 0.98)
	style.border_color = Color(0.95, 0.68, 0.28, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)

func open_panel(tab: String = "bgm") -> void:
	current_tab = tab
	if edit_floor == null:
		edit_floor = dungeon.preview_floor_with_style(edit_style, 20, 14, edit_seed)
		edit_floor.dungeon_id = edit_map_id
		edit_floor.map_name = edit_map_name
		edit_floor.map_category = edit_category
	visible = true
	_rebuild()

func _sync_edit_meta_to_floor() -> void:
	if edit_floor == null:
		return
	edit_floor.dungeon_id = edit_map_id.strip_edges() if edit_map_id.strip_edges() != "" else "custom_map"
	edit_floor.map_name = edit_map_name.strip_edges() if edit_map_name.strip_edges() != "" else edit_floor.dungeon_id
	edit_floor.map_category = edit_category
	edit_floor.bgm_override = edit_bgm_id

func _rebuild() -> void:
	for c in body.get_children():
		c.queue_free()

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "開発者ツール（マップ別BGM設定 ＆ 固定マップ設計エディタ）"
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
	tab_map.text = "固定マップ設計・生成確認"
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
	note.text = "街・施設・ストーリー重要地点・ダンジョンごとにBGMを割り当て・試聴・保存できます（user://map_audio_config.json）。"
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

	var seen_ids: Dictionary = {}
	var map_entries: Array = []
	for fm in FixedMapRepository.list_maps():
		var fmid: String = String(fm["map_id"])
		if seen_ids.has(fmid):
			continue
		seen_ids[fmid] = true
		map_entries.append({
			"id": fmid,
			"name": String(fm["map_name"]),
			"group": FixedMapRepository.get_category_label(String(fm["category"])),
		})
	if not seen_ids.has("kingdom"):
		seen_ids["kingdom"] = true
		map_entries.append({"id": "kingdom", "name": "スライムの王国", "group": "街・拠点"})
	for d in GameCatalog.get_dungeons():
		var did: String = String(d["id"])
		if seen_ids.has(did):
			continue
		seen_ids[did] = true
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
		lbl.custom_minimum_size = Vector2(310, 0)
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
	# 1段目: 固定マップ読込・カテゴリ・ID・表示名・BGM
	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 6)

	var load_opt := OptionButton.new()
	var fixed_list: Array = FixedMapRepository.list_maps()
	load_opt.add_item("固定マップを選択して読込...", 0)
	load_opt.set_item_metadata(0, "")
	for i in range(fixed_list.size()):
		var fm: Dictionary = fixed_list[i]
		var tag := "★" if bool(fm["is_user"]) else ""
		var label := "%s[%s] %s (%s F%d)" % [tag, FixedMapRepository.get_category_label(String(fm["category"])), String(fm["map_name"]), String(fm["map_id"]), int(fm["floor_num"])]
		load_opt.add_item(label, i + 1)
		load_opt.set_item_metadata(i + 1, String(fm["path"]))
	load_opt.item_selected.connect(func(idx):
		var path := String(load_opt.get_item_metadata(idx))
		if path == "":
			return
		var loaded := FixedMapRepository.load_floor_from_json(path, state)
		if loaded != null:
			edit_floor = loaded
			edit_map_id = loaded.dungeon_id
			edit_map_name = loaded.map_name
			edit_category = loaded.map_category if loaded.map_category != "" else "fixed_dungeon"
			edit_bgm_id = loaded.bgm_override
			message_logged.emit("固定マップ読込: %s (%s)" % [edit_map_name, path])
			_rebuild()
	)
	load_opt.custom_minimum_size = Vector2(260, 0)
	meta_row.add_child(load_opt)

	var cat_opt := OptionButton.new()
	for i in range(FixedMapRepository.CATEGORIES.size()):
		var cid: String = String(FixedMapRepository.CATEGORIES[i])
		cat_opt.add_item(FixedMapRepository.get_category_label(cid), i)
		cat_opt.set_item_metadata(i, cid)
		if cid == edit_category:
			cat_opt.select(i)
	cat_opt.item_selected.connect(func(idx):
		edit_category = String(cat_opt.get_item_metadata(idx))
		_sync_edit_meta_to_floor()
	)
	meta_row.add_child(cat_opt)

	var id_edit := LineEdit.new()
	id_edit.text = edit_map_id
	id_edit.placeholder_text = "map_id"
	id_edit.custom_minimum_size = Vector2(140, 0)
	id_edit.text_changed.connect(func(t):
		edit_map_id = t
		_sync_edit_meta_to_floor()
	)
	meta_row.add_child(id_edit)

	var name_edit := LineEdit.new()
	name_edit.text = edit_map_name
	name_edit.placeholder_text = "マップ表示名"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t):
		edit_map_name = t
		_sync_edit_meta_to_floor()
	)
	meta_row.add_child(name_edit)

	var bgm_opt := OptionButton.new()
	bgm_opt.add_item("BGM:既定", 0)
	bgm_opt.set_item_metadata(0, "")
	var bgm_keys: Array = AudioManager.BGM_PATHS.keys()
	for i in range(bgm_keys.size()):
		var bk: String = String(bgm_keys[i])
		bgm_opt.add_item(String(AudioManager.BGM_LABELS.get(bk, bk)), i + 1)
		bgm_opt.set_item_metadata(i + 1, bk)
		if bk == edit_bgm_id:
			bgm_opt.select(i + 1)
	bgm_opt.item_selected.connect(func(idx):
		edit_bgm_id = String(bgm_opt.get_item_metadata(idx))
		_sync_edit_meta_to_floor()
	)
	meta_row.add_child(bgm_opt)
	body.add_child(meta_row)

	# 2段目: 自動生成プレビュー・保存・試遊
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
		_sync_edit_meta_to_floor()
		if map_canvas != null:
			map_canvas.queue_redraw()
	)
	ctrl_row.add_child(style_opt)

	var gen_btn := Button.new()
	gen_btn.text = "別シードで生成"
	gen_btn.pressed.connect(func():
		edit_seed += 137
		edit_floor = dungeon.preview_floor_with_style(edit_style, 20, 14, edit_seed)
		_sync_edit_meta_to_floor()
		if map_canvas != null:
			map_canvas.queue_redraw()
	)
	ctrl_row.add_child(gen_btn)

	var exp_btn := Button.new()
	exp_btn.text = "固定マップ保存(JSON)"
	exp_btn.pressed.connect(func():
		_sync_edit_meta_to_floor()
		var path := FixedMapRepository.build_user_save_path(edit_floor.dungeon_id, edit_floor.floor_num)
		var ok := save_floor_to_json(edit_floor, path)
		if ok and edit_bgm_id != "":
			AudioManager.set_map_bgm_override(edit_floor.dungeon_id, edit_bgm_id)
		message_logged.emit("固定マップを保存: %s" % path if ok else "固定マップ保存に失敗しました")
	)
	ctrl_row.add_child(exp_btn)

	var reset_map_btn := Button.new()
	reset_map_btn.text = "上書き削除(既定へ)"
	reset_map_btn.pressed.connect(func():
		_sync_edit_meta_to_floor()
		if FixedMapRepository.delete_user_override(edit_floor.dungeon_id, edit_floor.floor_num):
			var def_fl := FixedMapRepository.find_map_for(edit_floor.dungeon_id, edit_floor.floor_num, state)
			if def_fl != null:
				edit_floor = def_fl
			message_logged.emit("ユーザー保存版を削除し既定マップへ戻しました: %s" % edit_map_id)
			_rebuild()
		else:
			message_logged.emit("削除対象のユーザー保存版はありません。")
	)
	ctrl_row.add_child(reset_map_btn)

	var apply_btn := Button.new()
	apply_btn.text = "このマップで試遊"
	apply_btn.pressed.connect(func():
		_sync_edit_meta_to_floor()
		custom_map_applied.emit(edit_floor)
		visible = false
	)
	ctrl_row.add_child(apply_btn)
	body.add_child(ctrl_row)

	# 3段目: タイル＆配置ブラシ＋固定敵アーキタイプ選択
	var brush_row := HBoxContainer.new()
	brush_row.add_theme_constant_override("separation", 4)
	for entry in [
		[0, "床"], [1, "壁"], [2, "下り階段"], [3, "上り階段"], [4, "出発門"],
		[10, "開始S"], [11, "王座"], [12, "やくそう"], [13, "固定敵"],
		[14, "碑文"], [15, "宝箱"]
	]:
		var bt := int(entry[0])
		var bb := Button.new()
		bb.text = ("▶ " if bt == edit_brush else "") + String(entry[1])
		bb.pressed.connect(func():
			edit_brush = bt
			_rebuild()
		)
		brush_row.add_child(bb)
	var arch_opt := OptionButton.new()
	var arch_keys := ["green_slime", "blue_slime", "fire_knight", "goblin", "orc_warrior", "stone_golem", "flame_drake", "abyss_lord"]
	for i in range(arch_keys.size()):
		var ak: String = String(arch_keys[i])
		var aname: String = String(GameCatalog.MONSTERS.get(ak, {}).get("name", ak))
		arch_opt.add_item("敵:%s" % aname, i)
		arch_opt.set_item_metadata(i, ak)
		if ak == edit_enemy_arch:
			arch_opt.select(i)
	arch_opt.item_selected.connect(func(idx):
		edit_enemy_arch = String(arch_opt.get_item_metadata(idx))
	)
	brush_row.add_child(arch_opt)
	body.add_child(brush_row)

	if edit_brush == 14 or edit_brush == 15:
		var ev_row := HBoxContainer.new()
		ev_row.add_theme_constant_override("separation", 6)
		var ev_t_edit := LineEdit.new()
		ev_t_edit.text = edit_ev_title
		ev_t_edit.placeholder_text = "イベント見出し"
		ev_t_edit.custom_minimum_size = Vector2(140, 0)
		ev_t_edit.text_changed.connect(func(t): edit_ev_title = t)
		ev_row.add_child(ev_t_edit)
		var ev_body_edit := LineEdit.new()
		ev_body_edit.text = edit_ev_text
		ev_body_edit.placeholder_text = "表示テキスト"
		ev_body_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ev_body_edit.text_changed.connect(func(t): edit_ev_text = t)
		ev_row.add_child(ev_body_edit)
		if edit_brush == 15:
			var ev_g_spin := SpinBox.new()
			ev_g_spin.min_value = 0
			ev_g_spin.max_value = 9999
			ev_g_spin.step = 10
			ev_g_spin.value = edit_ev_gold
			ev_g_spin.prefix = "報酬:"
			ev_g_spin.suffix = "G"
			ev_g_spin.value_changed.connect(func(v): edit_ev_gold = int(v))
			ev_row.add_child(ev_g_spin)
		body.add_child(ev_row)

	var grid_holder := Control.new()
	grid_holder.custom_minimum_size = Vector2(640, 410)
	grid_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_canvas = grid_holder
	var cell_sz: float = 26.0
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
					grid_holder.draw_string(font, r.position + Vector2(5, 19), "▼", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
				elif t == 3:
					grid_holder.draw_string(font, r.position + Vector2(5, 19), "▲", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
				elif t == 4:
					grid_holder.draw_string(font, r.position + Vector2(4, 18), "門", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
				if edit_floor.landmark_tiles.has(p):
					grid_holder.draw_string(font, r.position + Vector2(4, 18), "王", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.9, 0.3))
				elif edit_floor.facility_tiles.has(p):
					grid_holder.draw_string(font, r.position + Vector2(4, 18), "施", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.65, 0.92, 1.0))
				if edit_floor.spawn_pos == p:
					grid_holder.draw_rect(r, Color(0.35, 1.0, 0.55, 0.35))
					grid_holder.draw_string(font, r.position + Vector2(7, 19), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.55, 1.0, 0.7))
		for gi in edit_floor.ground_items:
			var gp: Vector2i = gi["pos"]
			var gr := Rect2(Vector2(gp.x, gp.y) * cell_sz, Vector2(cell_sz - 1, cell_sz - 1))
			grid_holder.draw_string(font, gr.position + Vector2(4, 18), "草", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.45, 1.0, 0.55))
		for en in edit_floor.enemies:
			var er := Rect2(Vector2(en.pos.x, en.pos.y) * cell_sz, Vector2(cell_sz - 1, cell_sz - 1))
			grid_holder.draw_string(font, er.position + Vector2(4, 18), "敵", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.45, 0.45))
		for ev_item in edit_floor.events:
			var evp: Vector2i = ev_item["pos"]
			var evr := Rect2(Vector2(evp.x, evp.y) * cell_sz, Vector2(cell_sz - 1, cell_sz - 1))
			var is_ch: bool = String(ev_item.get("kind", "dialogue")) == "chest"
			grid_holder.draw_string(font, evr.position + Vector2(4, 18), "宝" if is_ch else "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.25))
	)
	grid_holder.gui_input.connect(func(ev: InputEvent):
		if edit_floor == null:
			return
		var is_click: bool = (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT)
		var is_drag: bool = (ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0)
		if not (is_click or is_drag):
			return
		var gx: int = int(floor(ev.position.x / cell_sz))
		var gy: int = int(floor(ev.position.y / cell_sz))
		var p := Vector2i(gx, gy)
		if not edit_floor.in_bounds(p):
			return
		if edit_brush <= 4:
			edit_floor.set_tile(p, edit_brush)
			if edit_brush == 0 and is_click:
				edit_floor.landmark_tiles.erase(p)
				var gi_idx: int = edit_floor.find_ground_item_idx(p)
				if gi_idx != -1:
					edit_floor.ground_items.remove_at(gi_idx)
				for ei in range(edit_floor.enemies.size() - 1, -1, -1):
					if edit_floor.enemies[ei].pos == p:
						edit_floor.enemies.remove_at(ei)
				for evi in range(edit_floor.events.size() - 1, -1, -1):
					if edit_floor.events[evi]["pos"] == p:
						edit_floor.events.remove_at(evi)
			elif edit_brush == 2:
				edit_floor.down_stairs = p
			elif edit_brush == 3:
				edit_floor.up_stairs = p
		elif is_click and edit_brush == 10:
			edit_floor.set_tile(p, 0)
			edit_floor.spawn_pos = p
		elif is_click and edit_brush == 11:
			edit_floor.set_tile(p, 0)
			edit_floor.landmark_tiles[p] = "throne"
		elif is_click and edit_brush == 12:
			edit_floor.set_tile(p, 0)
			edit_floor.add_ground_item(p, "herb", 1, "GROUND")
		elif is_click and edit_brush == 13:
			edit_floor.set_tile(p, 0)
			var en := GameModels.create_from_archetype(state.alloc_uid(), edit_enemy_arch, 3, "", true)
			en.spawn_uid = "%s_f%d_%d_%d" % [edit_floor.dungeon_id, edit_floor.floor_num, p.x, p.y]
			en.respawn_mode = "RESPAWN_ON_REENTRY"
			en.pos = p
			edit_floor.enemies.append(en)
		elif is_click and edit_brush == 14:
			edit_floor.set_tile(p, 0)
			edit_floor.events.append({
				"event_id": "%s_lore_%d_%d" % [edit_floor.dungeon_id, p.x, p.y],
				"pos": p, "kind": "dialogue", "once": false,
				"title": edit_ev_title if edit_ev_title != "" else "碑文",
				"text": edit_ev_text if edit_ev_text != "" else "ここに刻まれた文字を読んだ。",
				"reward_gold": 0, "reward_items": {},
			})
		elif is_click and edit_brush == 15:
			edit_floor.set_tile(p, 0)
			edit_floor.events.append({
				"event_id": "%s_chest_%d_%d" % [edit_floor.dungeon_id, p.x, p.y],
				"pos": p, "kind": "chest", "once": true,
				"title": edit_ev_title if edit_ev_title != "" else "宝箱",
				"text": edit_ev_text if edit_ev_text != "" else "宝箱を見つけた！",
				"reward_gold": edit_ev_gold, "reward_items": {"herb": 1},
			})
		grid_holder.queue_redraw()
	)
	body.add_child(grid_holder)

static func save_floor_to_json(f: GameModels.FloorData, path: String) -> bool:
	return FixedMapRepository.save_floor_to_json(f, path)

static func load_floor_from_json(path: String) -> GameModels.FloorData:
	return FixedMapRepository.load_floor_from_json(path)
