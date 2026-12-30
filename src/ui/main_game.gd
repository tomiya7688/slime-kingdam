extends Control
## 『スライムの王国』メインUI統合（キーボード / マウス / マップ直接タップ / Android対応）

const DotArtViewScript = preload("res://addons/dot_editor/dot_art_view.gd")

var state: GameState
var dungeon: DungeonManager
var engine: TurnEngine
var sprites: DotSpriteRegistry
var audio: AudioManager
var renderer: MapRenderer
var map_holder: Control
var status_label: Label
var bag_label: Label
var log_label: RichTextLabel
var speed_opt: OptionButton
var view_opt: OptionButton
var tactic_opt: OptionButton
var slot_btn: Button
var skill_opt: OptionButton
var throw_qty_btn: Button
var throw_btn: Button
var throw_mode: bool = false
var selected_slot: int = 0
var throw_all_stack: bool = false
var army_panel: ArmyPanel
var minigame_panel: WorkMinigamePanel
var dev_tools_panel: DevToolsPanel
var encyclopedia_panel: EncyclopediaPanel
var title_overlay: TitleOverlay
var modal_overlay: PanelContainer
var modal_vbox: VBoxContainer
var game_over_dialog: AcceptDialog
var logs: Array = []

func _ready() -> void:
	_setup_japanese_font()
	state = GameState.new()
	if FileAccess.file_exists(state.save_path):
		state.load_from_disk()
	dungeon = DungeonManager.new(state)
	engine = TurnEngine.new(state, dungeon, 20261228)
	sprites = DotSpriteRegistry.new()
	audio = AudioManager.new()
	add_child(audio)
	_build_layout()
	audio.play_bgm_for_dungeon(dungeon.get_current_dungeon())
	_add_log("スライムの王国へようこそ！王冠を被ったスライム王として国を育て、ダンジョンを探索しよう。")
	_add_log("移動: 矢印/WASD/マップタップ | 視点: V | 地図: M | 技切替: R / 発動: F | 枠: 1-3 | 拾う: G | 投擲: T | 使う: U | 階段/施設: E | スキップ: Tab")
	_refresh_hud()

func _setup_japanese_font() -> void:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Noto Sans CJK JP", "Noto Sans JP", "Yu Gothic", "Meiryo", "Sans"])
	var t := Theme.new()
	t.default_font = sf
	t.default_font_size = 13
	theme = t

func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.11)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var main_vbox := VBoxContainer.new()
	main_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	if OS.has_feature("mobile"):
		var win_sz: Vector2i = DisplayServer.window_get_size()
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		if safe.size.x > 0 and safe.size.y > 0:
			main_vbox.offset_left = safe.position.x
			main_vbox.offset_top = safe.position.y
			main_vbox.offset_right = -(win_sz.x - (safe.position.x + safe.size.x))
			main_vbox.offset_bottom = -(win_sz.y - (safe.position.y + safe.size.y))
	main_vbox.add_theme_constant_override("separation", 4)
	add_child(main_vbox)

	# 上部ステータス・視点・速度・戦術・音量バー
	var top_panel := PanelContainer.new()
	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 8)
	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(status_label)

	var mute_btn := Button.new()
	mute_btn.text = "音:ON"
	mute_btn.pressed.connect(func():
		audio.set_muted(not audio.muted)
		mute_btn.text = "音:OFF" if audio.muted else "音:ON"
	)
	top_hbox.add_child(mute_btn)

	var vol_btn := Button.new()
	vol_btn.text = "♪"
	vol_btn.tooltip_text = "BGM/効果音の音量調整"
	vol_btn.pressed.connect(func(): _open_audio_settings_menu())
	top_hbox.add_child(vol_btn)

	view_opt = OptionButton.new()
	var views_meta := [["視点:RPG(前後左右)", "RPG"], ["視点:上(俯瞰)", "TOP"], ["視点:下(仰視)", "BOTTOM"]]
	for i in range(views_meta.size()):
		view_opt.add_item(views_meta[i][0], i)
		view_opt.set_item_metadata(i, views_meta[i][1])
	view_opt.item_selected.connect(func(idx):
		renderer.view_angle_mode = String(view_opt.get_item_metadata(idx))
		renderer.queue_redraw()
		_add_log("視点切替: %s" % view_opt.get_item_text(idx))
	)
	top_hbox.add_child(view_opt)

	tactic_opt = OptionButton.new()
	var tactics := [["戦術:バランス", "BALANCE"], ["戦術:積極", "AGGRESSIVE"], ["戦術:護衛", "GUARD"], ["戦術:整列", "ALIGN"]]
	for i in range(tactics.size()):
		tactic_opt.add_item(tactics[i][0], i)
		tactic_opt.set_item_metadata(i, tactics[i][1])
	tactic_opt.item_selected.connect(func(idx):
		state.group_tactic = String(tactic_opt.get_item_metadata(idx))
		_add_log("集団戦術を変更: %s" % tactic_opt.get_item_text(idx))
	)
	top_hbox.add_child(tactic_opt)

	speed_opt = OptionButton.new()
	speed_opt.add_item("通常", 0)
	speed_opt.set_item_metadata(0, "NORMAL")
	speed_opt.add_item("早送り(5x)", 1)
	speed_opt.set_item_metadata(1, "FAST")
	speed_opt.add_item("スキップ", 2)
	speed_opt.set_item_metadata(2, "SKIP")
	speed_opt.item_selected.connect(func(idx):
		renderer.playback_speed = String(speed_opt.get_item_metadata(idx))
		if renderer.playback_speed == "SKIP":
			renderer.skip_pending_events()
	)
	top_hbox.add_child(speed_opt)

	var skip_now_btn := Button.new()
	skip_now_btn.text = "演出スキップ"
	skip_now_btn.pressed.connect(func(): renderer.skip_pending_events())
	top_hbox.add_child(skip_now_btn)

	var auto_stop_chk := CheckButton.new()
	auto_stop_chk.text = "危険停止"
	auto_stop_chk.button_pressed = true
	auto_stop_chk.toggled.connect(func(v): renderer.auto_pause_on_danger = v)
	top_hbox.add_child(auto_stop_chk)

	top_panel.add_child(top_hbox)
	main_vbox.add_child(top_panel)

	# 中央エリア（マップ＋右側操作HUD）
	var center_hbox := HBoxContainer.new()
	center_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_hbox.add_theme_constant_override("separation", 6)
	main_vbox.add_child(center_hbox)

	map_holder = Control.new()
	map_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_holder.clip_contents = true
	map_holder.gui_input.connect(_on_map_gui_input)
	renderer = MapRenderer.new(state, dungeon, sprites)
	renderer.danger_auto_paused.connect(func(msg):
		speed_opt.select(0)
		_add_log("【自動停止】" + msg)
	)
	map_holder.add_child(renderer)
	map_holder.resized.connect(func():
		renderer.view_size = map_holder.size
		renderer.queue_redraw()
	)
	center_hbox.add_child(map_holder)

	# 右側サイドパネル
	var side_panel := PanelContainer.new()
	side_panel.custom_minimum_size = Vector2(320, 0)
	var side_vbox := VBoxContainer.new()
	side_vbox.add_theme_constant_override("separation", 5)
	side_panel.add_child(side_vbox)
	center_hbox.add_child(side_panel)

	bag_label = Label.new()
	bag_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_vbox.add_child(bag_label)

	var slot_row := HBoxContainer.new()
	slot_btn = Button.new()
	slot_btn.text = "選択枠:1"
	slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_btn.pressed.connect(func():
		selected_slot = (selected_slot + 1) % maxi(1, state.king.max_slots)
		_refresh_hud()
	)
	slot_row.add_child(slot_btn)
	throw_qty_btn = Button.new()
	throw_qty_btn.text = "投擲:1個"
	throw_qty_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	throw_qty_btn.pressed.connect(func():
		throw_all_stack = not throw_all_stack
		throw_qty_btn.text = "投擲:まとめ" if throw_all_stack else "投擲:1個"
	)
	slot_row.add_child(throw_qty_btn)
	side_vbox.add_child(slot_row)

	# Androidタッチ＆マウス用 方向パッド
	var pad := GridContainer.new()
	pad.columns = 3
	pad.add_theme_constant_override("h_separation", 4)
	pad.add_theme_constant_override("v_separation", 4)
	var pad_defs: Array = [
		["↖", Vector2i(-1, -1)], ["↑", Vector2i(0, -1)], ["↗", Vector2i(1, -1)],
		["←", Vector2i(-1, 0)], ["・", Vector2i(0, 0)], ["→", Vector2i(1, 0)],
		["↙", Vector2i(-1, 1)], ["↓", Vector2i(0, 1)], ["↘", Vector2i(1, 1)],
	]
	for pd in pad_defs:
		var btn := Button.new()
		btn.text = String(pd[0])
		btn.custom_minimum_size = Vector2(56, 34)
		var dv: Vector2i = pd[1]
		btn.pressed.connect(func(): _on_dir_input(dv))
		pad.add_child(btn)
	side_vbox.add_child(pad)

	# アクションボタン
	skill_opt = OptionButton.new()
	for entry in [["技:王者の号令(攻防バフ)", "royal_order"], ["技:王冠の閃光(範囲攻撃)", "crown_flare"], ["技:慈悲の勅命(範囲回復)", "royal_mend"]]:
		skill_opt.add_item(String(entry[0]))
		skill_opt.set_item_metadata(skill_opt.item_count - 1, String(entry[1]))
	side_vbox.add_child(skill_opt)

	var act_grid := GridContainer.new()
	act_grid.columns = 2
	act_grid.add_theme_constant_override("h_separation", 4)
	act_grid.add_theme_constant_override("v_separation", 4)
	var b_skill := Button.new()
	b_skill.text = "固有技 (F)"
	b_skill.pressed.connect(func():
		_do_action({"type": "skill", "skill_id": String(skill_opt.get_selected_metadata())})
	)
	act_grid.add_child(b_skill)
	var b_pick := Button.new()
	b_pick.text = "拾う (G)"
	b_pick.pressed.connect(func(): _do_action({"type": "pickup"}))
	act_grid.add_child(b_pick)
	throw_btn = Button.new()
	throw_btn.text = "投げる (T)"
	throw_btn.pressed.connect(func():
		throw_mode = not throw_mode
		throw_btn.text = "投擲方向選択中" if throw_mode else "投げる (T)"
	)
	act_grid.add_child(throw_btn)
	var b_use := Button.new()
	b_use.text = "使う (U)"
	b_use.pressed.connect(func(): _do_action({"type": "use_item", "slot": selected_slot}))
	act_grid.add_child(b_use)
	var b_drop := Button.new()
	b_drop.text = "置く (X)"
	b_drop.pressed.connect(func(): _do_action({"type": "drop", "slot": selected_slot}))
	act_grid.add_child(b_drop)
	var b_stairs := Button.new()
	b_stairs.text = "調べる/階段 (E)"
	b_stairs.pressed.connect(func(): _on_interact_or_stairs())
	act_grid.add_child(b_stairs)
	side_vbox.add_child(act_grid)

	# システム・王国メニュー
	var menu_grid := GridContainer.new()
	menu_grid.columns = 2
	menu_grid.add_theme_constant_override("h_separation", 4)
	menu_grid.add_theme_constant_override("v_separation", 4)
	var b_army := Button.new()
	b_army.text = "軍団・隊列編成"
	b_army.pressed.connect(func(): army_panel.open_panel())
	menu_grid.add_child(b_army)
	var b_dungeon := Button.new()
	b_dungeon.text = "ダンジョン出発"
	b_dungeon.pressed.connect(func(): _open_dungeon_menu())
	menu_grid.add_child(b_dungeon)
	var b_work := Button.new()
	b_work.text = "施設・仕事"
	b_work.pressed.connect(func(): _open_work_menu())
	menu_grid.add_child(b_work)
	var b_quest := Button.new()
	b_quest.text = "クエスト・商店"
	b_quest.pressed.connect(func(): _open_quest_shop_menu())
	menu_grid.add_child(b_quest)
	var b_save := Button.new()
	b_save.text = "セーブ"
	b_save.pressed.connect(func():
		if state.save_to_disk():
			_add_log("セーブしました。")
	)
	menu_grid.add_child(b_save)
	var b_load := Button.new()
	b_load.text = "ロード"
	b_load.pressed.connect(func():
		if FileAccess.file_exists(state.save_path) and state.load_from_disk():
			dungeon.enter_kingdom()
			engine.sync_rng_from_state()
			audio.play_bgm_for_dungeon(dungeon.get_current_dungeon())
			_add_log("セーブデータを読み込み、王国へ復帰しました。")
			_refresh_hud()
		else:
			_add_log("読み込めるセーブデータがありません。")
	)
	menu_grid.add_child(b_load)
	var b_ret := Button.new()
	b_ret.text = "図鑑・倉庫"
	b_ret.pressed.connect(func(): _open_storage_menu())
	menu_grid.add_child(b_ret)
	var b_dot := Button.new()
	b_dot.text = "6面ドット図鑑・工房"
	b_dot.pressed.connect(func(): _open_dot_gallery_menu("unit", "king_slime"))
	menu_grid.add_child(b_dot)
	var b_dev := Button.new()
	b_dev.text = "開発者ツール"
	b_dev.pressed.connect(func(): dev_tools_panel.open_panel("bgm"))
	menu_grid.add_child(b_dev)
	var b_enc := Button.new()
	b_enc.text = "王国図鑑・統計"
	b_enc.pressed.connect(func(): encyclopedia_panel.open_panel("monsters"))
	menu_grid.add_child(b_enc)
	side_vbox.add_child(menu_grid)

	log_label = RichTextLabel.new()
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_label.scroll_following = true
	side_vbox.add_child(log_label)

	# 軍団パネル・ミニゲーム・開発者ツール・図鑑・モーダル
	army_panel = ArmyPanel.new(state, dungeon)
	army_panel.set_anchors_preset(Control.PRESET_CENTER)
	army_panel.offset_left = -480
	army_panel.offset_top = -300
	army_panel.formation_changed.connect(func(msg):
		_add_log(msg)
		_refresh_hud()
	)
	add_child(army_panel)

	minigame_panel = WorkMinigamePanel.new(state)
	minigame_panel.set_anchors_preset(Control.PRESET_CENTER)
	minigame_panel.offset_left = -250
	minigame_panel.offset_top = -180
	minigame_panel.finished.connect(func(msg):
		_add_log(msg)
		_refresh_hud()
	)
	add_child(minigame_panel)

	dev_tools_panel = DevToolsPanel.new(state, dungeon, audio)
	dev_tools_panel.set_anchors_preset(Control.PRESET_CENTER)
	dev_tools_panel.offset_left = -450
	dev_tools_panel.offset_top = -290
	dev_tools_panel.message_logged.connect(func(msg): _add_log(msg))
	dev_tools_panel.custom_map_applied.connect(func(fl: GameModels.FloorData):
		var sp: Vector2i = fl.spawn_pos if (fl.spawn_pos.x >= 0 and fl.is_walkable(fl.spawn_pos)) else (fl.up_stairs if fl.is_walkable(fl.up_stairs) else Vector2i(1, 1))
		dungeon.set_custom_floor_for_test(fl, sp)
		audio.play_bgm_for_dungeon({"id": fl.dungeon_id})
		_add_log("固定マップ「%s」を試遊開始！" % (fl.map_name if fl.map_name != "" else fl.dungeon_id))
		_refresh_hud()
	)
	add_child(dev_tools_panel)

	encyclopedia_panel = EncyclopediaPanel.new(state, sprites)
	encyclopedia_panel.set_anchors_preset(Control.PRESET_CENTER)
	encyclopedia_panel.offset_left = -430
	encyclopedia_panel.offset_top = -280
	add_child(encyclopedia_panel)

	modal_overlay = PanelContainer.new()
	modal_overlay.visible = false
	modal_overlay.custom_minimum_size = Vector2(580, 440)
	modal_overlay.set_anchors_preset(Control.PRESET_CENTER)
	modal_overlay.offset_left = -290
	modal_overlay.offset_top = -220
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.10, 0.12, 0.18, 0.97)
	mstyle.border_color = Color(0.85, 0.72, 0.35)
	mstyle.set_border_width_all(2)
	mstyle.set_corner_radius_all(8)
	mstyle.set_content_margin_all(12)
	modal_overlay.add_theme_stylebox_override("panel", mstyle)
	var scroll := ScrollContainer.new()
	modal_vbox = VBoxContainer.new()
	modal_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(modal_vbox)
	modal_overlay.add_child(scroll)
	add_child(modal_overlay)

	game_over_dialog = AcceptDialog.new()
	game_over_dialog.title = "スライム王が倒れた……"
	game_over_dialog.dialog_text = "前回のセーブ状態からやり直します。"
	game_over_dialog.ok_button_text = "前回セーブから再開"
	game_over_dialog.confirmed.connect(func():
		state.reload_last_save()
		dungeon.enter_kingdom()
		engine.sync_rng_from_state()
		_add_log("前回のセーブからやり直しました。")
		_refresh_hud()
	)
	add_child(game_over_dialog)

	title_overlay = TitleOverlay.new(FileAccess.file_exists(state.save_path), sprites)
	title_overlay.set_anchors_preset(Control.PRESET_CENTER)
	title_overlay.offset_left = -230
	title_overlay.offset_top = -160
	title_overlay.start_continue.connect(func():
		audio.play_sfx("ui_click")
		_add_log("冒険を再開しました！")
	)
	title_overlay.start_new_game.connect(func():
		audio.play_sfx("ui_click")
		state.init_new_game()
		dungeon.enter_kingdom()
		engine.sync_rng_from_state()
		_add_log("新しい王国の物語をはじめました！")
		_refresh_hud()
	)
	add_child(title_overlay)

func _on_map_gui_input(event: InputEvent) -> void:
	if (title_overlay != null and title_overlay.visible) or army_panel.visible or minigame_panel.visible or dev_tools_panel.visible or encyclopedia_panel.visible or modal_overlay.visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var clicked_tile := renderer.get_tile_at_screen_pos(event.position)
		var diff: Vector2i = clicked_tile - state.king.pos
		if diff == Vector2i.ZERO:
			_on_interact_or_stairs()
			return
		var dir := Vector2i(clampi(diff.x, -1, 1), clampi(diff.y, -1, 1))
		_on_dir_input(dir)

func _unhandled_input(event: InputEvent) -> void:
	if (title_overlay != null and title_overlay.visible) or army_panel.visible or minigame_panel.visible or dev_tools_panel.visible or encyclopedia_panel.visible or modal_overlay.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_UP, KEY_W: _on_dir_input(Vector2i(0, -1))
			KEY_DOWN, KEY_S: _on_dir_input(Vector2i(0, 1))
			KEY_LEFT, KEY_A: _on_dir_input(Vector2i(-1, 0))
			KEY_RIGHT, KEY_D: _on_dir_input(Vector2i(1, 0))
			KEY_PERIOD, KEY_SPACE: _do_action({"type": "wait"})
			KEY_F: _do_action({"type": "skill", "skill_id": String(skill_opt.get_selected_metadata())})
			KEY_R:
				skill_opt.select((skill_opt.selected + 1) % skill_opt.item_count)
				_add_log("固有技切替: %s" % skill_opt.get_item_text(skill_opt.selected))
			KEY_G: _do_action({"type": "pickup"})
			KEY_T:
				throw_mode = not throw_mode
				throw_btn.text = "投擲方向選択中" if throw_mode else "投げる (T)"
			KEY_U: _do_action({"type": "use_item", "slot": selected_slot})
			KEY_X: _do_action({"type": "drop", "slot": selected_slot})
			KEY_E, KEY_ENTER: _on_interact_or_stairs()
			KEY_TAB: renderer.skip_pending_events()
			KEY_V:
				var next_idx: int = (view_opt.selected + 1) % view_opt.item_count
				view_opt.select(next_idx)
				renderer.view_angle_mode = String(view_opt.get_item_metadata(next_idx))
				renderer.queue_redraw()
				_add_log("視点切替: %s" % view_opt.get_item_text(next_idx))
			KEY_M:
				renderer.show_minimap = not renderer.show_minimap
				renderer.queue_redraw()
				_add_log("ミニマップ表示: %s" % ("ON" if renderer.show_minimap else "OFF"))
			KEY_1:
				selected_slot = 0
				_refresh_hud()
			KEY_2:
				if state.king.max_slots >= 2:
					selected_slot = 1
					_refresh_hud()
			KEY_3:
				if state.king.max_slots >= 3:
					selected_slot = 2
					_refresh_hud()

func _on_interact_or_stairs() -> void:
	var f := dungeon.current_floor
	var kp: Vector2i = state.king.pos
	if not dungeon.is_in_kingdom() and f != null and not f.events.is_empty():
		var ev_hit := f.find_event_near(kp, 1)
		if not ev_hit.is_empty():
			var ev_res := state.trigger_map_event(ev_hit)
			_add_log(String(ev_res["msg"]))
			if audio != null:
				audio.play_sfx("quest_complete" if bool(ev_res["ok"]) and String(ev_res.get("kind", "")) == "chest" else "ui_click")
			_prepare_modal(String(ev_res["title"]))
			var ev_lbl := Label.new()
			ev_lbl.text = String(ev_res["text"])
			ev_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			modal_vbox.add_child(ev_lbl)
			_refresh_hud()
			_check_achievements()
			return
	if dungeon.is_in_kingdom():
		if f.get_tile(kp) == 4:
			_open_dungeon_menu()
			return
		if f.facility_tiles.has(kp):
			_open_facility_detail(String(f.facility_tiles[kp]))
			return
		if f.landmark_tiles.has(kp):
			match String(f.landmark_tiles[kp]):
				"throne":
					state.apply_home_rest_bonuses(true)
					state.save_to_disk()
					_add_log("王座で休憩し全員全回復＆セーブしました。")
					_refresh_hud()
					return
				"board":
					_open_quest_shop_menu()
					return
				"storage":
					_open_storage_menu()
					return
				"plaza":
					army_panel.open_panel()
					return
		_do_action({"type": "wait"})
		return
	_do_action({"type": "stairs"})

func _on_dir_input(dir: Vector2i) -> void:
	if throw_mode:
		throw_mode = false
		throw_btn.text = "投げる (T)"
		if dir != Vector2i.ZERO:
			var qty: int = -1 if throw_all_stack else 1
			_do_action({"type": "throw", "dir": dir, "slot": selected_slot, "count": qty})
		return
	if dir == Vector2i.ZERO:
		_do_action({"type": "wait"})
	else:
		_do_action({"type": "move", "dir": dir})

func _do_action(action: Dictionary) -> void:
	renderer.begin_turn_snapshot()
	var res: Dictionary = engine.step_action(action)
	for msg in res.get("logs", []):
		_add_log(String(msg))
	if bool(res.get("ok", false)):
		var evs: Array = res.get("events", [])
		renderer.queue_events(evs)
		if audio != null:
			audio.play_events_sfx(evs)
			if bool(res.get("floor_changed", false)):
				audio.play_bgm_for_dungeon(dungeon.get_current_dungeon())
				if dungeon.is_in_kingdom() and state.save_to_disk():
					_add_log("王国への帰還に伴いオートセーブしました。")
	else:
		renderer.skip_pending_events()
	_refresh_hud()
	_check_achievements()
	if bool(res.get("king_dead", false)):
		game_over_dialog.popup_centered()

func _check_achievements() -> void:
	var unlocked: Array = state.check_and_unlock_achievements()
	if unlocked.is_empty():
		return
	for ach in unlocked:
		_add_log("★ 実績解除: 「%s」 — %s" % [String(ach["title"]), String(ach["desc"])])
	if audio != null:
		audio.play_sfx("quest_complete")

func _refresh_hud() -> void:
	if selected_slot >= state.king.max_slots:
		selected_slot = maxi(0, state.king.max_slots - 1)
	var d := dungeon.get_current_dungeon()
	var loc: String = "スライムの王国" if dungeon.is_in_kingdom() else ""
	if loc == "":
		if dungeon.current_floor != null and dungeon.current_floor.map_name != "":
			loc = dungeon.current_floor.map_name
		else:
			loc = "%s %dF" % [String(d.get("name", dungeon.current_dungeon_id)), dungeon.current_floor_num]
	var status_fx: String = ""
	if state.king.buff_turns > 0:
		status_fx += " バフ↑%d" % state.king.buff_turns
	if state.king.debuff_turns > 0:
		status_fx += " 弱体↓%d" % state.king.debuff_turns
	var eff := state.get_effective_party().size()
	status_label.text = "[%s] 王様Lv%d HP%d/%d%s G:%d | 同行:%d(未:%d) | T:%d" % [
		loc, state.king.level, state.king.hp, state.king.max_hp, status_fx,
		state.gold, eff, dungeon.unemerged_queue.size(), state.turn_count,
	]
	slot_btn.text = "選択枠:%d/%d" % [selected_slot + 1, state.king.max_slots]
	var bag_lines: Array = ["王様の頭上枠 (%d/%d):" % [state.king.inventory.size(), state.king.max_slots]]
	for i in range(state.king.inventory.size()):
		var slot: Dictionary = state.king.inventory[i]
		var mark: String = "▶" if i == selected_slot else "・"
		bag_lines.append("%s[%d] %s x%d" % [mark, i + 1, GameCatalog.get_item_name(String(slot["item_id"])), int(slot["count"])])
	if state.king.inventory.is_empty():
		bag_lines.append("（なし）")
	bag_label.text = "\n".join(bag_lines)
	# 王様固有スキル クールダウン表示更新
	if skill_opt != null:
		var base_labels := {"royal_order": "技:王者の号令(攻防↑)", "crown_flare": "技:王冠の閃光(範囲)", "royal_mend": "技:慈悲の勅命(回復)"}
		for i in range(skill_opt.item_count):
			var sid := String(skill_opt.get_item_metadata(i))
			var cd: int = int(state.king.skill_cooldowns.get(sid, 0))
			var lbl: String = String(base_labels.get(sid, sid))
			skill_opt.set_item_text(i, "%s [CD:%d]" % [lbl, cd] if cd > 0 else lbl)
	# 戦術表示同期
	for i in range(tactic_opt.item_count):
		if String(tactic_opt.get_item_metadata(i)) == state.group_tactic:
			tactic_opt.select(i)
			break
	renderer.view_size = map_holder.size if map_holder.size.x > 0 else Vector2(900, 560)
	renderer.queue_redraw()

func _add_log(msg: String) -> void:
	logs.append(msg)
	if logs.size() > 80:
		logs.pop_front()
	if log_label != null:
		log_label.text = "\n".join(logs)

func _prepare_modal(title_text: String) -> void:
	for c in modal_vbox.get_children():
		c.queue_free()
	var h := HBoxContainer.new()
	var t := Label.new()
	t.text = title_text
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.add_theme_font_size_override("font_size", 16)
	h.add_child(t)
	var close_btn := Button.new()
	close_btn.text = "閉じる"
	close_btn.pressed.connect(func(): modal_overlay.visible = false)
	h.add_child(close_btn)
	modal_vbox.add_child(h)
	modal_overlay.visible = true

func _open_audio_settings_menu() -> void:
	_prepare_modal("音量設定（BGM ＆ 効果音）")
	var bgm_lbl := Label.new()
	bgm_lbl.text = "BGM音量: %d%%" % int(round(audio.get_bgm_volume_linear() * 100.0))
	modal_vbox.add_child(bgm_lbl)
	var bgm_slider := HSlider.new()
	bgm_slider.min_value = 0.0
	bgm_slider.max_value = 1.0
	bgm_slider.step = 0.05
	bgm_slider.value = audio.get_bgm_volume_linear()
	bgm_slider.value_changed.connect(func(v):
		audio.set_bgm_volume_linear(v)
		bgm_lbl.text = "BGM音量: %d%%" % int(round(v * 100.0))
	)
	modal_vbox.add_child(bgm_slider)

	var sfx_lbl := Label.new()
	sfx_lbl.text = "効果音音量: %d%%" % int(round(audio.get_sfx_volume_linear() * 100.0))
	modal_vbox.add_child(sfx_lbl)
	var sfx_slider := HSlider.new()
	sfx_slider.min_value = 0.0
	sfx_slider.max_value = 1.0
	sfx_slider.step = 0.05
	sfx_slider.value = audio.get_sfx_volume_linear()
	sfx_slider.value_changed.connect(func(v):
		audio.set_sfx_volume_linear(v)
		sfx_lbl.text = "効果音音量: %d%%" % int(round(v * 100.0))
	)
	modal_vbox.add_child(sfx_slider)

	var test_btn := Button.new()
	test_btn.text = "効果音テスト再生"
	test_btn.pressed.connect(func(): audio.play_sfx("skill_royal_order"))
	modal_vbox.add_child(test_btn)

func _open_dungeon_menu() -> void:
	_prepare_modal("ダンジョン・固定マップ出発（全30ダンジョン＋無限 dimentia）")
	if not dungeon.is_in_kingdom():
		var lbl := Label.new()
		lbl.text = "現在は冒険中です。階段または帰還の結晶で王国へ戻ってください。"
		modal_vbox.add_child(lbl)
		return
	var fx_header := Label.new()
	fx_header.text = "── 固定マップ（施設・ストーリー重要地点・カスタム） ──"
	fx_header.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	modal_vbox.add_child(fx_header)
	for fm in FixedMapRepository.list_maps():
		var cat: String = String(fm["category"])
		var mid: String = String(fm["map_id"])
		var fnum: int = int(fm["floor_num"])
		if cat == "town" and mid == "kingdom":
			continue
		if cat == "fixed_dungeon" and mid == "ancient_shrine":
			continue
		var fbtn := Button.new()
		var mark := "★" if bool(fm["is_user"]) else ""
		fbtn.text = "%s[%s] %s (%s F%d)" % [mark, FixedMapRepository.get_category_label(cat), String(fm["map_name"]), mid, fnum]
		fbtn.pressed.connect(func():
			modal_overlay.visible = false
			if dungeon.enter_fixed_map(mid, fnum):
				if audio != null:
					var bgm_key := String(fm.get("bgm_id", ""))
					if bgm_key != "":
						audio.play_bgm(bgm_key)
					else:
						audio.play_bgm_for_dungeon({"id": mid})
					audio.play_sfx("stairs")
				_add_log("固定マップ「%s」へ移動した！" % String(fm["map_name"]))
				_refresh_hud()
		)
		modal_vbox.add_child(fbtn)

	var dg_header := Label.new()
	dg_header.text = "── 冒険ダンジョン ──"
	dg_header.add_theme_color_override("font_color", Color(0.58, 0.88, 1.0))
	modal_vbox.add_child(dg_header)
	for d in GameCatalog.get_dungeons():
		var did: String = String(d["id"])
		var btn := Button.new()
		var fl_s: String = "無限(敵Lv=階層÷2 / 最深%dF)" % state.deepest_dimentia_floor if bool(d["is_infinite"]) else "%dF" % int(d["floors"])
		btn.text = "[%s/%s] %s (%s)" % [d["group"], "固定" if String(d["mode"]) == "FIXED" else "ランダム", d["name"], fl_s]
		btn.pressed.connect(func():
			modal_overlay.visible = false
			if state.save_to_disk():
				_add_log("出発前にオートセーブしました。")
			dungeon.enter_dungeon(did)
			if audio != null:
				audio.play_bgm_for_dungeon(d)
				audio.play_sfx("stairs")
			_add_log("%sへ出発した！（同行スライムは1マスごとに順次出現）" % d["name"])
			_refresh_hud()
		)
		modal_vbox.add_child(btn)

func _open_work_menu() -> void:
	_prepare_modal("王国の施設・増築・労働ミニゲーム")
	if not dungeon.is_in_kingdom():
		var lbl := Label.new()
		lbl.text = "施設の利用・増築は王国で行えます。"
		modal_vbox.add_child(lbl)
		return
	for fid in GameCatalog.FACILITIES.keys():
		var fmeta: Dictionary = GameCatalog.FACILITIES[fid]
		var flv: int = state.get_facility_level(fid)
		var btn := Button.new()
		btn.text = "%s (Lv%d) — %s" % [fmeta["name"], flv, fmeta.get("desc", "")]
		var target_fid: String = String(fid)
		btn.pressed.connect(func(): _open_facility_detail(target_fid))
		modal_vbox.add_child(btn)

func _open_facility_detail(fid: String) -> void:
	var fmeta: Dictionary = GameCatalog.FACILITIES[fid]
	var flv: int = state.get_facility_level(fid)
	_prepare_modal("%s (Lv%d)" % [fmeta["name"], flv])
	var desc := Label.new()
	desc.text = String(fmeta.get("desc", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_vbox.add_child(desc)

	if fmeta.has("minigame"):
		var m_btn := Button.new()
		m_btn.text = "王様が働く（ミニゲーム開始）"
		var mode := String(fmeta["minigame"])
		m_btn.pressed.connect(func():
			modal_overlay.visible = false
			minigame_panel.open_mode(mode)
		)
		modal_vbox.add_child(m_btn)
	var interior_map_table := {
		"house": ["facility_house_room", "民家・休憩室（内装マップ）に入る"],
		"farm": ["facility_farm_field", "王国農場・温室（内装マップ）に入る"],
		"mine": ["facility_mine_pit", "採掘坑道・入口（内装マップ）に入る"],
		"lumber": ["facility_lumber_yard", "木こり小屋・製材所（内装マップ）に入る"],
		"barrack": ["facility_barrack_hall", "訓練所・演習場（内装マップ）に入る"],
		"smithy": ["facility_smithy_hall", "鍛冶合成所・工房（内装マップ）に入る"],
		"shop": ["facility_shop_hall", "王国商店（内装マップ）に入る"],
	}
	if interior_map_table.has(fid):
		var im_info: Array = interior_map_table[fid]
		var im_id: String = String(im_info[0])
		var im_btn := Button.new()
		im_btn.text = String(im_info[1])
		im_btn.pressed.connect(func():
			modal_overlay.visible = false
			if dungeon.enter_fixed_map(im_id, 1):
				if audio != null:
					audio.play_bgm_for_dungeon({"id": im_id})
					audio.play_sfx("stairs")
				_add_log("%sに入った！上り階段(E)で王国へ戻れます。" % dungeon.current_floor.map_name)
				_refresh_hud()
		)
		modal_vbox.add_child(im_btn)
	if fid == "shop":
		var sh_btn := Button.new()
		sh_btn.text = "商店・クエストを開く"
		sh_btn.pressed.connect(func(): _open_quest_shop_menu())
		modal_vbox.add_child(sh_btn)

	var cost := state.get_facility_upgrade_cost(fid)
	if cost.is_empty():
		var max_lbl := Label.new()
		max_lbl.text = "最大レベルです。"
		modal_vbox.add_child(max_lbl)
	else:
		var parts: Array = ["%dG" % int(cost["gold"])]
		var ic: Dictionary = cost["items"]
		for k in ic.keys():
			parts.append("%s %d/%d" % [GameCatalog.get_item_name(String(k)), state.get_storage_count(String(k)), int(ic[k])])
		var up_btn := Button.new()
		up_btn.text = "Lv%dへ増築する（必要: %s）" % [int(cost["next_level"]), " / ".join(parts)]
		up_btn.pressed.connect(func():
			var r := state.upgrade_facility(fid)
			_add_log(String(r["msg"]))
			_refresh_hud()
			_open_facility_detail(fid)
		)
		modal_vbox.add_child(up_btn)

	var back_btn := Button.new()
	back_btn.text = "施設一覧へ戻る"
	back_btn.pressed.connect(func(): _open_work_menu())
	modal_vbox.add_child(back_btn)

func _open_quest_shop_menu() -> void:
	_prepare_modal("素材収集クエスト ＆ 商店（全%dクエスト）" % GameCatalog.QUESTS.size())
	var ql := Label.new()
	ql.text = "■ クエスト"
	modal_vbox.add_child(ql)
	for q in GameCatalog.QUESTS:
		var done: bool = bool(state.completed_quests.get(String(q["id"]), false)) and not bool(q["repeatable"])
		var btn := Button.new()
		btn.text = "%s%s — %s" % ["[済] " if done else "", q["title"], q["desc"]]
		btn.disabled = done or not dungeon.is_in_kingdom()
		var qid: String = String(q["id"])
		btn.pressed.connect(func():
			var r := state.complete_quest(qid)
			_add_log(String(r["msg"]))
			_refresh_hud()
			_open_quest_shop_menu()
		)
		modal_vbox.add_child(btn)

	var sl := Label.new()
	sl.text = "■ 商店（所持G: %d）" % state.gold
	modal_vbox.add_child(sl)
	for iid in GameCatalog.SHOP_ITEMS:
		var meta: Dictionary = GameCatalog.ITEMS[iid]
		var sbtn := Button.new()
		sbtn.text = "購入: %s (%dG) — %s" % [meta["name"], int(meta["price"]), meta["desc"]]
		sbtn.disabled = not dungeon.is_in_kingdom()
		var item_id: String = String(iid)
		sbtn.pressed.connect(func():
			var r := state.buy_shop_item(item_id, 1)
			_add_log(String(r["msg"]))
			_refresh_hud()
			_open_quest_shop_menu()
		)
		modal_vbox.add_child(sbtn)

func _open_storage_menu() -> void:
	_prepare_modal("倉庫・既知素材図鑑（帰還で既知登録）")
	if dungeon.is_in_kingdom() and not state.king.inventory.is_empty():
		var dep_btn := Button.new()
		dep_btn.text = "王様の頭上アイテムをすべて倉庫へ預ける"
		dep_btn.pressed.connect(func():
			var reg := state.deposit_carried_items_on_return()
			_add_log("倉庫へ預けました。" + ("" if reg.is_empty() else " 既知登録あり！"))
			_refresh_hud()
			_open_storage_menu()
		)
		modal_vbox.add_child(dep_btn)
	for iid in GameCatalog.ITEMS.keys():
		var meta: Dictionary = GameCatalog.ITEMS[iid]
		var cnt: int = state.get_storage_count(iid)
		var known_s: String = "既知(自動拾得OK)" if state.is_item_known(iid) else "未知(手動/投擲のみ)"
		var lbl := Label.new()
		lbl.text = "%s [%s] 在庫:%d 上限:%d — %s" % [meta["name"], known_s, cnt, int(meta["max_stack"]), meta["desc"]]
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		modal_vbox.add_child(lbl)
		if dungeon.is_in_kingdom() and cnt > 0 and state.king.can_accept_item(iid, 1):
			var take_btn := Button.new()
			take_btn.text = "%sを1個持ち出す" % meta["name"]
			var item_id: String = String(iid)
			take_btn.pressed.connect(func():
				if state.take_item_from_storage(item_id, 1):
					state.king.add_item(item_id, 1)
					_add_log("%sを王様の頭上に乗せた" % meta["name"])
					_refresh_hud()
					_open_storage_menu()
			)
			modal_vbox.add_child(take_btn)

func _open_dot_gallery_menu(category: String = "unit", target_id: String = "king_slime") -> void:
	_prepare_modal("6面ドット絵図鑑・工房（上限 16x16=256px / dtEd検証済）")
	var cat_row := HBoxContainer.new()
	for entry in [["unit", "ユニット(19)"], ["item", "アイテム(14)"], ["facility", "施設/ランドマーク(11)"]]:
		var btn := Button.new()
		btn.text = String(entry[1])
		var next_cat: String = String(entry[0])
		btn.pressed.connect(func():
			var first_id: String = String(DotSpriteRegistry.UNIT_IDS[0]) if next_cat == "unit" else (String(DotSpriteRegistry.ITEM_IDS[0]) if next_cat == "item" else String(DotSpriteRegistry.FACILITY_IDS[0]))
			_open_dot_gallery_menu(next_cat, first_id)
		)
		cat_row.add_child(btn)
	modal_vbox.add_child(cat_row)

	var id_opt := OptionButton.new()
	var ids: Array = DotSpriteRegistry.UNIT_IDS if category == "unit" else (DotSpriteRegistry.ITEM_IDS if category == "item" else DotSpriteRegistry.FACILITY_IDS)
	var sel_idx: int = 0
	for i in range(ids.size()):
		var oid: String = String(ids[i])
		id_opt.add_item(oid, i)
		id_opt.set_item_metadata(i, oid)
		if oid == target_id:
			sel_idx = i
	id_opt.select(sel_idx)
	id_opt.item_selected.connect(func(idx):
		_open_dot_gallery_menu(category, String(id_opt.get_item_metadata(idx)))
	)
	modal_vbox.add_child(id_opt)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var view_labels := {"front": "前(Front)", "back": "後(Back)", "left": "左(Left)", "right": "右(Right)", "top": "上(Top)", "bottom": "下(Bottom)"}
	for v in DotSpriteRegistry.VIEWS:
		var vs: String = String(v)
		var path: String = ""
		var tex: ImageTexture = null
		if category == "unit":
			path = "res://assets/sprites/units/%s_%s.png" % [target_id, vs]
			tex = sprites.get_unit_texture(target_id, vs)
		elif category == "item":
			path = "res://assets/sprites/items/%s_%s.png" % [target_id, vs]
			tex = sprites.get_item_texture(target_id, vs)
		else:
			path = "res://assets/sprites/facilities/%s_%s.png" % [target_id, vs]
			tex = sprites.get_facility_texture(target_id, vs)
		var card := VBoxContainer.new()
		var lbl := Label.new()
		lbl.text = String(view_labels[vs])
		card.add_child(lbl)
		var tr := TextureRect.new()
		tr.texture = tex
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.custom_minimum_size = Vector2(96, 96)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		card.add_child(tr)
		var meta := sprites.get_metadata(path)
		var info := Label.new()
		if not meta.is_empty():
			var w: int = int(meta["width"])
			var h: int = int(meta["height"])
			info.text = "%dx%d (%dpx) 色:%d" % [w, h, w * h, int(meta["palette_count"])]
		else:
			info.text = "検証エラー"
		card.add_child(info)
		if category == "unit":
			var edit_btn := Button.new()
			edit_btn.text = "16x16編集"
			edit_btn.pressed.connect(func(): _open_dot_workshop(target_id, vs))
			card.add_child(edit_btn)
		grid.add_child(card)
	modal_vbox.add_child(grid)

func _open_dot_workshop(unit_id: String, view: String) -> void:
	_prepare_modal("内蔵ドット工房: %s [%s] (上限16x16=256px強制)" % [unit_id, view])
	var ed = sprites.create_editor_from_unit_sprite(unit_id, view)
	if ed == null:
		var err_lbl := Label.new()
		err_lbl.text = "エディタ初期化に失敗しました。"
		modal_vbox.add_child(err_lbl)
		return
	var view_ctrl = DotArtViewScript.new()
	view_ctrl.cell_size = 16
	view_ctrl.set_editor(ed)
	modal_vbox.add_child(view_ctrl)

	var pal_row := HBoxContainer.new()
	pal_row.add_theme_constant_override("separation", 4)
	var pal_colors := [
		["青", [65, 152, 245, 255]], ["緑", [69, 196, 102, 255]], ["赤", [232, 84, 69, 255]],
		["金", [255, 207, 64, 255]], ["白", [238, 243, 248, 255]], ["黒", [22, 24, 34, 255]],
		["透", [0, 0, 0, 0]],
	]
	for pc in pal_colors:
		var pb := Button.new()
		pb.text = String(pc[0])
		var rgba: Array = pc[1]
		pb.pressed.connect(func():
			view_ctrl.fill_mode = false
			view_ctrl.brush_rgba = rgba
		)
		pal_row.add_child(pb)
	modal_vbox.add_child(pal_row)

	var act_row := HBoxContainer.new()
	var fill_btn := Button.new()
	fill_btn.text = "塗りつぶし切替"
	fill_btn.pressed.connect(func(): view_ctrl.fill_mode = not view_ctrl.fill_mode)
	act_row.add_child(fill_btn)
	var undo_btn := Button.new()
	undo_btn.text = "戻す"
	undo_btn.pressed.connect(func():
		ed.undo()
		view_ctrl.queue_redraw()
	)
	act_row.add_child(undo_btn)
	var redo_btn := Button.new()
	redo_btn.text = "やり直す"
	redo_btn.pressed.connect(func():
		ed.redo()
		view_ctrl.queue_redraw()
	)
	act_row.add_child(redo_btn)
	var apply_btn := Button.new()
	apply_btn.text = "ゲームへ反映"
	apply_btn.pressed.connect(func():
		if sprites.set_custom_unit_texture(unit_id, view, ed):
			_add_log("ドット絵を更新しました: %s [%s]" % [unit_id, view])
			_refresh_hud()
	)
	act_row.add_child(apply_btn)
	var back_btn := Button.new()
	back_btn.text = "6面図鑑へ戻る"
	back_btn.pressed.connect(func(): _open_dot_gallery_menu("unit", unit_id))
	act_row.add_child(back_btn)
	modal_vbox.add_child(act_row)
