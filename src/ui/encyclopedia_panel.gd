class_name EncyclopediaPanel
extends PanelContainer
## モンスター図鑑・アイテム／素材図鑑・王国統計UI

var state: GameState
var sprites: DotSpriteRegistry
var body: VBoxContainer
var current_tab: String = "monsters" # "monsters" | "items" | "stats"

func _init(game_state: GameState, sprite_registry: DotSpriteRegistry) -> void:
	state = game_state
	sprites = sprite_registry
	visible = false
	custom_minimum_size = Vector2(860, 560)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.10, 0.16, 0.98)
	style.border_color = Color(0.45, 0.82, 0.96, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)

func open_panel(tab: String = "monsters") -> void:
	current_tab = tab
	visible = true
	_rebuild()

func _rebuild() -> void:
	for c in body.get_children():
		c.queue_free()

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = "王国図鑑 ＆ 冒険統計"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	header.add_child(title)
	for pair in [["monsters", "モンスター図鑑"], ["items", "アイテム・素材図鑑"], ["stats", "王国統計"], ["achievements", "実績"]]:
		var tk: String = String(pair[0])
		var tb := Button.new()
		tb.text = String(pair[1])
		tb.disabled = (current_tab == tk)
		tb.pressed.connect(func():
			current_tab = tk
			_rebuild()
		)
		header.add_child(tb)
	var close_btn := Button.new()
	close_btn.text = "閉じる"
	close_btn.pressed.connect(func(): visible = false)
	header.add_child(close_btn)
	body.add_child(header)

	if current_tab == "monsters":
		_build_monsters_tab()
	elif current_tab == "items":
		_build_items_tab()
	elif current_tab == "achievements":
		_build_achievements_tab()
	else:
		_build_stats_tab()

func _build_monsters_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	body.add_child(scroll)

	var keys: Array = GameCatalog.MONSTERS.keys()
	keys.sort()
	for mid in keys:
		var m: Dictionary = GameCatalog.MONSTERS[mid]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var tex := sprites.get_unit_texture(String(mid), "front")
		var icon := TextureRect.new()
		icon.texture = tex
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.custom_minimum_size = Vector2(36, 36)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(icon)
		var is_slime: bool = bool(m.get("is_slime", false))
		var recruit_txt := "仲間化:%d%%" % int(round(float(m.get("recruit_rate", 0.0)) * 100.0)) if is_slime else "仲間化不可"
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s (%s)  |  色:%s / 種族:%s / 上限:%s\nHP:%d  ATK:%d  DEF:%d  |  %s  |  EXP:%d / %dG" % [
			String(m["name"]), String(mid),
			GameCatalog.get_color_label(String(m.get("color", ""))),
			GameCatalog.get_species_label(String(m.get("species", ""))),
			String(m.get("limit_type", "UNLIMITED")),
			int(m.get("base_hp", 0)), int(m.get("base_atk", 0)), int(m.get("base_def", 0)),
			recruit_txt, int(m.get("exp", 0)), int(m.get("gold", 0)),
		]
		row.add_child(lbl)
		list.add_child(row)

func _build_items_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	body.add_child(scroll)

	var known_cnt: int = 0
	var keys: Array = GameCatalog.ITEMS.keys()
	keys.sort()
	for iid in keys:
		var item: Dictionary = GameCatalog.ITEMS[iid]
		var known: bool = state.is_item_known(String(iid))
		if known:
			known_cnt += 1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var icon := TextureRect.new()
		icon.texture = sprites.get_item_texture(String(iid), "front") if known else sprites.get_tile_texture("unknown_item")
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.custom_minimum_size = Vector2(32, 32)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(icon)
		var srcs: Array = item.get("allowed_sources", [])
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var status_tag := "【既知】" if known else "【未知】"
		lbl.text = "%s %s  (倉庫:%d / スタック上限:%d / 入手:%s)\n%s" % [
			status_tag, String(item["name"]), state.get_storage_count(String(iid)),
			int(item.get("max_stack", 1)), ", ".join(srcs),
			String(item.get("desc", "")),
		]
		row.add_child(lbl)
		list.add_child(row)
	var summary := Label.new()
	summary.text = "既知アイテム登録率: %d / %d" % [known_cnt, keys.size()]
	body.add_child(summary)

func _build_stats_tab() -> void:
	var stats := collect_stats(state)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	var rows := [
		["王様レベル", "Lv%d (HP %d/%d)" % [int(stats["king_level"]), int(stats["king_hp"]), int(stats["king_max_hp"])]],
		["総ターン数", "%d ターン" % int(stats["turn_count"])],
		["所持ゴールド", "%d G" % int(stats["gold"])],
		["生存スライム総数", "%d 体" % int(stats["alive_slimes"])],
		["同行可能パーティ数", "%d 体" % int(stats["party_count"])],
		["dimentia 最深到達階", "%d F" % int(stats["deepest_dimentia"])],
		["既知アイテム登録数", "%d / %d 種" % [int(stats["known_items"]), int(stats["total_items"])]],
		["達成クエスト数", "%d 件" % int(stats["completed_quests"])],
		["固定強敵（FIXED_ONCE）討伐数", "%d 体" % int(stats["defeated_fixed_spawns"])],
		["累計撃破数", "%d 体" % int(stats["total_kills"])],
		["累計仲間加入数", "%d 体" % int(stats["total_recruits"])],
		["ダンジョン出発回数", "%d 回" % int(stats["total_expeditions"])],
		["固定マップ登録数", "%d マップ" % int(FixedMapRepository.list_maps().size())],
	]
	for pair in rows:
		var k_lbl := Label.new()
		k_lbl.text = String(pair[0])
		k_lbl.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
		var v_lbl := Label.new()
		v_lbl.text = String(pair[1])
		grid.add_child(k_lbl)
		grid.add_child(v_lbl)
	body.add_child(grid)

static func collect_stats(st: GameState) -> Dictionary:
	var alive_cnt: int = 0
	var party_cnt: int = 0
	for u in st.slimes:
		if u.alive:
			alive_cnt += 1
			if u.can_accompany():
				party_cnt += 1
	var known_cnt: int = 0
	for iid in GameCatalog.ITEMS.keys():
		if st.is_item_known(String(iid)):
			known_cnt += 1
	return {
		"king_level": st.king.level,
		"king_hp": st.king.hp,
		"king_max_hp": st.king.max_hp,
		"turn_count": st.turn_count,
		"gold": st.gold,
		"alive_slimes": alive_cnt,
		"party_count": party_cnt,
		"deepest_dimentia": st.deepest_dimentia_floor,
		"known_items": known_cnt,
		"total_items": GameCatalog.ITEMS.size(),
		"completed_quests": st.completed_quests.size(),
		"defeated_fixed_spawns": st.defeated_fixed_spawns.size(),
		"total_kills": st.total_kills,
		"total_recruits": st.total_recruits,
		"total_expeditions": st.total_expeditions,
		"unlocked_achievements": st.unlocked_achievements.size(),
		"total_achievements": GameCatalog.ACHIEVEMENTS.size(),
	}

func _build_achievements_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	body.add_child(scroll)

	var done_cnt: int = 0
	for ach in GameCatalog.ACHIEVEMENTS:
		var aid: String = String(ach["id"])
		var unlocked: bool = bool(state.unlocked_achievements.get(aid, false))
		if unlocked:
			done_cnt += 1
		var lbl := Label.new()
		lbl.text = "%s %s — %s" % ["★ 解除済" if unlocked else "☆ 未解除", String(ach["title"]), String(ach["desc"])]
		lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35) if unlocked else Color(0.68, 0.75, 0.85))
		list.add_child(lbl)

	var summary := Label.new()
	summary.text = "実績達成率: %d / %d" % [done_cnt, GameCatalog.ACHIEVEMENTS.size()]
	body.add_child(summary)
