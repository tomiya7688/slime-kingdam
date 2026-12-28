class_name WorkMinigamePanel
extends PanelContainer
## 王様自身の労働ミニゲーム4種（農場収穫 / 鉱山採掘 / 木こり伐採 / 鍛冶・魔力合成 §2, §14）

signal finished(message: String)

var state: GameState
var current_mode: String = ""
var body: VBoxContainer
var gauge_bar: ProgressBar
var target_label: Label
var result_label: Label
var gauge_val: float = 0.0
var gauge_dir: float = 1.0
var gauge_active: bool = false
var mine_hits: int = 0
var mine_tries: int = 0
var lumber_hits: int = 0
var lumber_tries: int = 0

func _init(game_state: GameState) -> void:
	state = game_state
	visible = false
	custom_minimum_size = Vector2(500, 360)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.14, 0.20, 0.96)
	style.border_color = Color(0.86, 0.72, 0.30, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	add_theme_stylebox_override("panel", style)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)

func _process(delta: float) -> void:
	if visible and gauge_active and gauge_bar != null:
		gauge_val += gauge_dir * delta * 115.0
		if gauge_val >= 100.0:
			gauge_val = 100.0
			gauge_dir = -1.0
		elif gauge_val <= 0.0:
			gauge_val = 0.0
			gauge_dir = 1.0
		gauge_bar.value = gauge_val

func open_mode(mode: String) -> void:
	current_mode = mode
	visible = true
	gauge_active = false
	gauge_bar = null
	for c in body.get_children():
		c.queue_free()

	var header := HBoxContainer.new()
	var title := Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "閉じる"
	close_btn.pressed.connect(func():
		gauge_active = false
		visible = false
	)
	header.add_child(close_btn)
	body.add_child(header)

	result_label = Label.new()
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	match mode:
		"farm":
			var flv: int = state.get_facility_level("farm")
			title.text = "農場(Lv%d)ミニゲーム：収穫タイミング" % flv
			_build_timing_game("40〜60の範囲で止めると豊作！（施設Lvボーナスあり）", "収穫する！", func(score_good: bool):
				var bonus: int = maxi(0, flv - 1)
				var qty_h: int = (2 if score_good else 1) + bonus
				var qty_s: int = (3 if score_good else 1) + bonus
				state.grant_item_to_storage("herb", qty_h, "PRODUCTION")
				state.grant_item_to_storage("seed", qty_s, "PRODUCTION")
				state.mark_item_known("herb")
				state.mark_item_known("seed")
				var msg := "豊作！やくそう+%d / たね+%d" % [qty_h, qty_s] if score_good else "収穫完了！やくそう+%d / たね+%d" % [qty_h, qty_s]
				result_label.text = msg
				finished.emit(msg)
			)
		"mine":
			var mlv: int = state.get_facility_level("mine")
			title.text = "鉱山(Lv%d)ミニゲーム：鉱脈採掘" % mlv
			mine_hits = 0
			mine_tries = 0
			var desc := Label.new()
			desc.text = "光る鉱脈を探して3回掘ろう！（鉄鉱石・石材を獲得、Lvボーナスあり）"
			body.add_child(desc)
			var grid := GridContainer.new()
			grid.columns = 3
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 6)
			var ore_cells: Dictionary = {}
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			while ore_cells.size() < 4:
				ore_cells[rng.randi_range(0, 8)] = true
			for i in range(9):
				var btn := Button.new()
				btn.text = "岩 %d" % (i + 1)
				btn.custom_minimum_size = Vector2(96, 44)
				var is_rich: bool = ore_cells.has(i)
				btn.pressed.connect(func():
					if mine_tries >= 3:
						return
					btn.disabled = true
					mine_tries += 1
					if is_rich:
						mine_hits += 1
						btn.text = "鉄鉱脈!"
					else:
						btn.text = "石材"
					if mine_tries >= 3:
						var bonus: int = maxi(0, mlv - 1)
						var stones: int = (3 - mine_hits) + (1 if bonus > 0 else 0)
						var irons: int = mine_hits + (bonus if mine_hits > 0 else 0)
						if stones > 0:
							state.grant_item_to_storage("stone", stones, "PRODUCTION")
							state.mark_item_known("stone")
						if irons > 0:
							state.grant_item_to_storage("iron_ore", irons, "PRODUCTION")
							state.mark_item_known("iron_ore")
						var msg := "採掘完了！石材+%d / 鉄鉱石+%d" % [stones, irons]
						result_label.text = msg
						finished.emit(msg)
				)
				grid.add_child(btn)
			body.add_child(grid)
		"lumber":
			var llv: int = state.get_facility_level("lumber")
			title.text = "木こり小屋(Lv%d)ミニゲーム：連続伐採" % llv
			lumber_hits = 0
			lumber_tries = 0
			_build_timing_game("3回斧を振ろう！40〜60命中で大きな丸太を獲得（1/3回目）", "伐採する！", func(_unused: bool):
				pass
			, true, func(score_good: bool):
				lumber_tries += 1
				if score_good:
					lumber_hits += 1
				if lumber_tries < 3:
					target_label.text = "現在 %d/3回（命中 %d回）— 40〜60を狙って次の一撃！" % [lumber_tries, lumber_hits]
					gauge_active = true
					return
				var branches: int = (3 - lumber_hits) + llv
				var logs: int = lumber_hits + (1 if (lumber_hits >= 2 and llv >= 2) else 0)
				state.grant_item_to_storage("branch", branches, "PRODUCTION")
				state.mark_item_known("branch")
				if logs > 0:
					state.grant_item_to_storage("big_log", logs, "PRODUCTION")
					state.mark_item_known("big_log")
				var msg := "伐採完了！木の枝+%d / 大きな丸太+%d" % [branches, logs]
				result_label.text = msg
				finished.emit(msg)
			)
		"smithy":
			var slv: int = state.get_facility_level("smithy")
			title.text = "鍛冶合成所(Lv%d)ミニゲーム：合成精錬" % slv
			var recipe_opt := OptionButton.new()
			for i in range(GameCatalog.RECIPES.size()):
				var r: Dictionary = GameCatalog.RECIPES[i]
				var min_lv: int = int(r.get("min_smithy_level", 1))
				var lock_s: String = "" if slv >= min_lv else " [鍛冶Lv%d解放]" % min_lv
				recipe_opt.add_item("%s%s" % [r["name"], lock_s], i)
				recipe_opt.set_item_metadata(i, String(r["id"]))
			body.add_child(recipe_opt)
			var info := Label.new()
			info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var update_info := func():
				var rid := String(recipe_opt.get_selected_metadata())
				for r in GameCatalog.RECIPES:
					if String(r["id"]) == rid:
						var parts: Array = []
						for k in r["ingredients"].keys():
							parts.append("%s %d/%d" % [GameCatalog.get_item_name(String(k)), state.get_storage_count(String(k)), int(r["ingredients"][k])])
						info.text = "必要素材：%s\n40〜60で止めるとボーナス+1！" % " / ".join(parts)
						break
			recipe_opt.item_selected.connect(func(_i): update_info.call())
			update_info.call()
			body.add_child(info)
			_build_timing_game("熱量ゲージを中央（40〜60）に合わせて打て！", "精錬する！", func(score_good: bool):
				var rid := String(recipe_opt.get_selected_metadata())
				var res := state.craft_recipe(rid, score_good)
				result_label.text = String(res["msg"])
				update_info.call()
				if bool(res["ok"]):
					finished.emit(String(res["msg"]))
			)
	body.add_child(result_label)

func _build_timing_game(desc_text: String, btn_text: String, on_stop: Callable, multi_hit: bool = false, on_multi: Callable = Callable()) -> void:
	target_label = Label.new()
	target_label.text = desc_text
	target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(target_label)

	gauge_bar = ProgressBar.new()
	gauge_bar.min_value = 0
	gauge_bar.max_value = 100
	gauge_bar.value = 0
	gauge_bar.custom_minimum_size = Vector2(380, 28)
	body.add_child(gauge_bar)

	var marker := Label.new()
	marker.text = "                    ▼ スイートスポット(40〜60) ▼"
	body.add_child(marker)

	var btn := Button.new()
	btn.text = btn_text
	btn.custom_minimum_size = Vector2(180, 42)
	btn.pressed.connect(func():
		if not gauge_active:
			return
		gauge_active = false
		var good: bool = (gauge_val >= 40.0 and gauge_val <= 60.0)
		if multi_hit and on_multi.is_valid():
			on_multi.call(good)
		else:
			on_stop.call(good)
	)
	body.add_child(btn)
	var retry_btn := Button.new()
	retry_btn.text = "もう一度開始"
	retry_btn.pressed.connect(func():
		lumber_hits = 0
		lumber_tries = 0
		gauge_val = 0.0
		gauge_dir = 1.0
		gauge_active = true
		result_label.text = ""
	)
	body.add_child(retry_btn)
	gauge_val = 0.0
	gauge_dir = 1.0
	gauge_active = true
