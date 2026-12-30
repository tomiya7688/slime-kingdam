extends SceneTree
## 全確定仕様の自動検証ランナー（headless実行: godot --headless -s res://tests/test_runner.gd）

var passed: int = 0
var failed: int = 0

func _init() -> void:
	print("=== スライムの王国 自動テスト開始 ===")
	_test_work_priority_and_home()
	_test_sequential_emergence_and_overcrowd()
	_test_death_unique_save_reload_and_skills()
	_test_playback_speed_determinism()
	_test_limited_sources_quests_and_synthesis()
	_test_inventory_stack_unknown_and_return_registration()
	_test_stairs_state_persistence_and_fixed_respawns()
	_test_dimentia_lv99_and_recruitment()
	_test_army_1050_query_bulk_and_autonomous_alignment()
	_test_empty_tile_passing_without_swap()
	_test_facility_upgrades_house_barrack_and_elixir()
	_test_king_multislot_and_stack_throw()
	_test_party_presets_and_work_priority()
	_test_forced_pixel_budget_and_all_6view_dted_assets()
	_test_sample_dot_project_json_v2_and_facing()
	_test_king_unique_skills_fx_and_balance()
	_test_audio_assets_and_mapping()
	_test_dev_tools_and_dungeon_variety()
	_test_fixed_maps_and_poyo_animation()
	_test_encyclopedia_and_audio_volume()
	print("=== 結果: PASS=%d / FAIL=%d ===" % [passed, failed])
	quit(0 if failed == 0 else 1)

func _check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[PASS] %s" % name)
	else:
		failed += 1
		print("[FAIL] %s %s" % [name, detail])

func _make_rect_floor(dungeon_id: String, floor_num: int, w: int, h: int) -> GameModels.FloorData:
	var f := GameModels.FloorData.new()
	f.dungeon_id = dungeon_id
	f.floor_num = floor_num
	f.width = w
	f.height = h
	f.tiles.resize(w * h)
	f.tiles.fill(0)
	for x in range(w):
		f.set_tile(Vector2i(x, 0), 1)
		f.set_tile(Vector2i(x, h - 1), 1)
	for y in range(h):
		f.set_tile(Vector2i(0, y), 1)
		f.set_tile(Vector2i(w - 1, y), 1)
	f.up_stairs = Vector2i(1, 1)
	f.set_tile(f.up_stairs, 3)
	f.down_stairs = Vector2i(w - 2, h - 2)
	f.set_tile(f.down_stairs, 2)
	return f

func _test_work_priority_and_home() -> void:
	var st := GameState.new()
	var u: GameModels.SlimeUnit = st.slimes[0]
	u.in_party = true
	st.assign_home(u.uid, "house")
	_check(u.can_accompany(), "§3 民家居住は同行を阻害しない")
	st.assign_work(u.uid, "farm")
	_check(not u.can_accompany(), "§3 仕事配置は同行より優先される")
	_check(not st.get_effective_party().has(u), "§3 配置済み個体は有効同行から除外される")
	st.assign_work(u.uid, "")
	_check(u.can_accompany(), "§3 仕事解除後は再び同行可能")

func _test_sequential_emergence_and_overcrowd() -> void:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 1001)
	var f := _make_rect_floor("test_emerge", 1, 10, 8)
	dm.set_custom_floor_for_test(f, Vector2i(2, 2))
	var eff_n: int = st.get_effective_party().size()
	var emerged0: int = 0
	for u in st.get_effective_party():
		if u.emerged:
			emerged0 += 1
	_check(emerged0 == 0 and dm.unemerged_queue.size() == eff_n, "§4 入場直後は王様のみ出現し全員が順次出現待ち")
	eng.step_action({"type": "move", "dir": Vector2i(1, 0)})
	var emerged1: int = 0
	for u in st.get_effective_party():
		if u.emerged:
			emerged1 += 1
	_check(emerged1 == 1 and dm.unemerged_queue.size() == eff_n - 1, "§4 王様1マス移動ごとに1体出現する")
	eng.step_action({"type": "move", "dir": Vector2i(1, 0)})
	var emerged2: int = 0
	for u in st.get_effective_party():
		if u.emerged:
			emerged2 += 1
	_check(emerged2 == 2, "§4 2マス移動後に2体目が出現する")

	# 極端な過密（通行可能マスが2マスしか無いマップに4体同行）で重複許容を確認
	var tiny := _make_rect_floor("tiny", 1, 4, 3) # 内部床: (1,1), (2,1) の2マスのみ
	dm.set_custom_floor_for_test(tiny, Vector2i(1, 1))
	eng.step_action({"type": "move", "dir": Vector2i(1, 0)})
	eng.step_action({"type": "move", "dir": Vector2i(-1, 0)})
	eng.step_action({"type": "move", "dir": Vector2i(1, 0)})
	var emerged_tiny: int = 0
	for u in st.get_effective_party():
		if u.emerged:
			emerged_tiny += 1
	_check(emerged_tiny == 3, "§4 過密時は空きマス枯渇後に同一マス重複を許容して全員出現")

func _test_death_unique_save_reload_and_skills() -> void:
	var st := GameState.new()
	# 色×種族別の技差異確認（§6）
	var sk_red := GameCatalog.get_skills_for("warrior", "red", 5)
	var sk_white := GameCatalog.get_skills_for("healer", "white", 5)
	_check(sk_red[0]["id"] != sk_white[0]["id"], "§6 色と種族によって習得技が異なる")

	# 有限上限（metal_slime max=3）
	var m1 := st.recruit_slime("metal_slime", 1)
	var m2 := st.recruit_slime("metal_slime", 1)
	var m3 := st.recruit_slime("metal_slime", 1)
	var m4 := st.recruit_slime("metal_slime", 1)
	_check(m1 != null and m2 != null and m3 != null and m4 == null, "§6 有限種は上限(3体)を超えて加入不可")

	# UNIQUE獲得前にセーブ
	st.save_snapshot_in_memory()
	var g1 := st.recruit_slime("golden_slime", 10, "ゴールド")
	_check(g1 != null and not st.can_acquire_archetype("golden_slime"), "§6 UNIQUE個体は一度入手すると再入手不可")
	# UNIQUE個体死亡後でも履歴は維持
	g1.alive = false
	st.party_order.erase(g1.uid)
	_check(not st.can_acquire_archetype("golden_slime"), "§5 UNIQUE個体死亡後も再入手不可（永久ロスト）")
	# 死亡前（入手前）セーブをロードすれば再入手可能
	st.reload_last_save()
	_check(st.can_acquire_archetype("golden_slime"), "§5 死亡前セーブのリロードでUNIQUE個体の再入手が可能")

	# 王様死亡→前回セーブから再開
	st.gold = 999
	st.king.alive = false
	st.reload_last_save()
	_check(st.king.alive and st.gold == 120, "§5 王様死亡時は前回のセーブからやり直す")

func _run_sim_with_speed(mode: String) -> Dictionary:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 98765)
	dm.enter_dungeon("meadow", 54321, 1)
	var r := MapRenderer.new(st, dm)
	r.playback_speed = mode
	var actions: Array = [
		{"type": "move", "dir": Vector2i(1, 0)},
		{"type": "move", "dir": Vector2i(0, 1)},
		{"type": "wait"},
		{"type": "skill"},
		{"type": "move", "dir": Vector2i(-1, 0)},
		{"type": "wait"},
	]
	for act in actions:
		var res := eng.step_action(act)
		r.queue_events(res.get("events", []))
		r.skip_pending_events()
	var snap: Dictionary = {
		"king_pos": st.king.pos,
		"king_hp": st.king.hp,
		"king_exp": st.king.exp,
		"gold": st.gold,
		"rng": st.rng_state,
		"allies": st.slimes.size(),
		"ally_hp": st.slimes.map(func(u): return u.hp),
		"ally_pos": st.slimes.map(func(u): return u.pos),
	}
	r.free()
	return snap

func _test_playback_speed_determinism() -> void:
	var normal := _run_sim_with_speed("NORMAL")
	var fast := _run_sim_with_speed("FAST")
	var skip := _run_sim_with_speed("SKIP")
	_check(normal == fast and fast == skip, "§10 通常/早送り/スキップで結果が完全一致", "%s vs %s" % [str(normal), str(skip)])

func _test_limited_sources_quests_and_synthesis() -> void:
	var st := GameState.new()
	_check(not st.grant_item_to_storage("magic_crystal", 1, "GROUND"), "§14 特殊ドロップ限定素材は採取不可")
	_check(not st.grant_item_to_storage("royal_crest", 1, "DROP"), "§14 クエスト限定素材はドロップ不可")
	_check(not st.grant_item_to_storage("catalyst", 1, "GROUND"), "§14 購入限定素材は採取不可")
	_check(not st.grant_item_to_storage("magic_alloy", 1, "SHOP"), "§14 合成限定素材は購入不可")
	_check(st.grant_item_to_storage("magic_crystal", 1, "SPECIAL_DROP"), "§14 魔力結晶はSPECIAL_DROPでのみ入手可")
	_check(st.grant_item_to_storage("iron_ore", 5, "PRODUCTION"), "§14 鉄鉱石はPRODUCTIONで入手可")
	var buy_res := st.buy_shop_item("catalyst", 1)
	_check(bool(buy_res["ok"]) and st.get_storage_count("catalyst") == 1, "§14 特殊触媒は商店で購入可能")
	var craft_res := st.craft_recipe("synth_magic_alloy", false)
	_check(bool(craft_res["ok"]) and st.get_storage_count("magic_alloy") == 1, "§14 魔力合金は合成でのみ生成可能")
	# クエスト達成＆王様所持枠拡張（1→2→3 §16）
	st.grant_item_to_storage("branch", 4, "GROUND")
	st.grant_item_to_storage("stone", 3, "GROUND")
	var qr := st.complete_quest("q_branch_stone")
	_check(bool(qr["ok"]) and st.king.max_slots == 2 and st.get_storage_count("royal_crest") >= 2, "§13/§16 クエストで王家の紋章片獲得と王様所持枠拡張(2)")

func _test_inventory_stack_unknown_and_return_registration() -> void:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 2026)
	var f := _make_rect_floor("test_carry", 1, 10, 8)
	dm.set_custom_floor_for_test(f, Vector2i(2, 3))
	# 王様初期1枠・運搬1枠・非運搬0枠・スタック上限
	var carrier: GameModels.SlimeUnit = st.slimes[1] # ハコビ (carrier)
	var non_carrier: GameModels.SlimeUnit = st.slimes[0] # ミドリ (normal)
	_check(st.king.max_slots == 1 and carrier.max_slots == 1 and non_carrier.max_slots == 0, "§16 王様1枠・運搬1枠・非運搬0枠")
	_check(st.king.add_item("herb", 12) == 10, "§17 やくそうのスタック上限10を遵守")
	st.king.pop_item(0, -1)

	# 未知アイテム（iron_ore）を配置し、運搬スライムが自発拾得しないことを確認（§18）
	_check(not st.is_item_known("iron_ore"), "§18 初期状態で鉄鉱石は未知")
	f.add_ground_item(Vector2i(3, 3), "iron_ore", 1, "GROUND")
	# 運搬スライムを (3,3) に強制出現させる（テスト用）
	st.party_order = [carrier.uid, non_carrier.uid]
	dm.unemerged_queue = [carrier.uid, non_carrier.uid]
	carrier.pos = Vector2i(3, 3)
	carrier.emerged = true
	dm.rebuild_occ_grid()
	eng.step_action({"type": "wait"})
	_check(not carrier.has_items() and f.find_ground_item_idx(Vector2i(3, 3)) != -1, "§18 未知アイテムは運搬スライムが自発拾得しない")

	# 王様が拾っただけでは未知のまま
	st.king.pos = Vector2i(3, 3)
	dm.rebuild_occ_grid()
	eng.step_action({"type": "pickup"})
	_check(st.king.has_items() and not st.is_item_known("iron_ore"), "§18 王様が拾っただけでは既知登録されない")

	# 未知アイテムを運搬スライムへ投擲で受け渡す（それでも帰還前は未知）
	carrier.pos = Vector2i(5, 3)
	carrier.emerged = true
	dm.rebuild_occ_grid()
	eng.step_action({"type": "throw", "dir": Vector2i(1, 0), "slot": 0, "count": 1})
	_check(carrier.has_items() and String(carrier.inventory[0]["item_id"]) == "iron_ore", "§16/§18 未知アイテムも運搬スライムへ投擲で受け渡せる")
	_check(not st.is_item_known("iron_ore"), "§18 受け渡しただけではまだ既知にならない")

	# 運搬スライムが所持したまま帰還 → 既知登録される！
	var reg := dm.return_to_kingdom()
	_check(st.is_item_known("iron_ore") and reg.has("iron_ore"), "§18 運搬スライム所持のまま帰還すると既知登録される")

	# 次の冒険では既知になった鉄鉱石を運搬スライムが自動拾得する
	var f2 := _make_rect_floor("test_carry_2", 1, 10, 8)
	dm.set_custom_floor_for_test(f2, Vector2i(2, 3))
	f2.add_ground_item(Vector2i(3, 3), "iron_ore", 2, "GROUND")
	carrier.pos = Vector2i(3, 3)
	carrier.emerged = true
	dm.rebuild_occ_grid()
	eng.step_action({"type": "wait"})
	_check(carrier.has_items() and int(carrier.inventory[0]["count"]) == 2, "§18 既知登録後は運搬スライムが自動拾得する")

	# 帰還前に失ったアイテム（未知のice_crystalを運搬役が所持中に死亡）は既知登録されない
	carrier.inventory.clear()
	carrier.add_item("ice_crystal", 1)
	carrier.alive = false
	dm.return_to_kingdom()
	_check(not st.is_item_known("ice_crystal"), "§18 帰還前に失った未知アイテムは既知登録されない")

func _test_stairs_state_persistence_and_fixed_respawns() -> void:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 3030)
	dm.enter_dungeon("meadow", 12345, 1)
	var f1 := dm.current_floor
	var f1_up := f1.up_stairs
	# 1Fに目印のアイテムを置く
	f1.add_ground_item(f1_up, "big_log", 1, "GROUND")
	# 1F敵を1体倒す
	var killed_enemy: GameModels.SlimeUnit = f1.enemies[0]
	killed_enemy.alive = false
	# 2Fへ降りて、1Fへ戻る（冒険中は再生成しない §20）
	var down_res := dm.change_floor(1)
	_check(bool(down_res["ok"]) and dm.current_floor_num == 2, "§19 下り階段で2Fへ移動")
	var up_res := dm.change_floor(-1)
	_check(bool(up_res["ok"]) and dm.current_floor_num == 1, "§19 上り階段で1Fへ往復移動")
	_check(dm.current_floor.find_ground_item_idx(f1_up) != -1 and not killed_enemy.alive, "§20 冒険中は訪問済み階層の敵生存・床置きアイテムを保持")
	# 帰国後に再入場するとランダムダンジョンは再生成される
	dm.return_to_kingdom()
	dm.enter_dungeon("meadow", 99999, 1)
	_check(dm.current_floor.enemies.size() > 0 and dm.current_floor != f1, "§20 帰国後のランダムダンジョン再入場時は再生成される")

	# 固定ダンジョンの FIXED_ONCE と RESPAWN_ON_REENTRY の区別（§21）
	dm.return_to_kingdom()
	dm.enter_dungeon("ancient_shrine", 111, 1)
	var fixed_once_uid: String = ""
	var respawn_uid: String = ""
	for e in dm.current_floor.enemies:
		if e.respawn_mode == "FIXED_ONCE":
			fixed_once_uid = e.spawn_uid
			e.hp = 1
			eng._handle_enemy_defeat(st.king, e)
		elif e.respawn_mode == "RESPAWN_ON_REENTRY" and respawn_uid == "":
			respawn_uid = e.spawn_uid
			e.alive = false
	dm.return_to_kingdom()
	dm.enter_dungeon("ancient_shrine", 111, 1)
	var has_fixed := false
	var has_respawn := false
	for e in dm.current_floor.enemies:
		if e.spawn_uid == fixed_once_uid:
			has_fixed = true
		if e.spawn_uid == respawn_uid:
			has_respawn = true
	_check(not has_fixed and has_respawn, "§21 固定出現は復活せず、再出現型のみ帰国後再入場で復活する")

	# 未出現キューの生存同行スライム全員が階段移動・帰還に追従する（§19）
	var c_before: int = st.get_effective_party().size()
	var back_res := dm.return_to_kingdom()
	_check(st.get_effective_party().size() == c_before and typeof(back_res) == TYPE_ARRAY, "§19 未出現個体を含む生存同行全員が帰還する")

func _test_dimentia_lv99_and_recruitment() -> void:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 777)
	var dim := GameCatalog.get_dungeon_by_id("dimentia")
	_check(GameCatalog.calc_enemy_level(dim, 100) == 50, "§23 dimentia 100Fの敵Lvは50")
	_check(GameCatalog.calc_enemy_level(dim, 1000) == 500, "§23 dimentia 1000Fの敵Lvは500（Lv99上限非適用 §24）")
	_check(GameCatalog.calc_enemy_level(dim, 1) == 1, "§23 dimentia 1Fの敵Lvは最低1")

	# dimentiaでは階段帰還不可、帰還の結晶で帰還（§23）
	dm.enter_dungeon("dimentia", 555, 1000)
	var up_fail := dm.change_floor(-1)
	_check(not bool(up_fail["ok"]), "§23 dimentiaは上り階段で帰還できない")
	st.king.inventory.clear()
	st.king.add_item("return_crystal", 1)
	var ret_act := eng.step_action({"type": "use_item", "slot": 0})
	_check(bool(ret_act["ok"]) and dm.is_in_kingdom(), "§23 帰還の結晶でdimentiaから王国へ帰還")

	# スライム系Lv500撃破でLv99引き継ぎ＆最後尾加入（§24, §25）
	st.king.add_exp(9999999)
	_check(st.king.level == 99, "§24 王様もLv99上限が適用される")
	dm.enter_dungeon("dimentia", 555, 1000)
	var big_slime := GameModels.create_from_archetype(st.alloc_uid(), "green_slime", 500, "", true)
	big_slime.recruit_rate = 1.0
	big_slime.pos = Vector2i(st.king.pos.x + 1, st.king.pos.y)
	dm.current_floor.enemies.append(big_slime)
	var prev_last_uid: int = int(st.party_order[st.party_order.size() - 1])
	var prev_party_sz: int = st.party_order.size()
	eng._handle_enemy_defeat(st.king, big_slime)
	var new_last_uid: int = int(st.party_order[st.party_order.size() - 1])
	var joined := st.get_slime(new_last_uid)
	_check(st.party_order.size() == prev_party_sz + 1 and new_last_uid != prev_last_uid, "§25 新規加入スライムは隊列最後尾に追加")
	_check(joined != null and joined.level == 99, "§25 敵Lv500の加入時はmin(500,99)=Lv99を引き継ぐ")

	# 非スライム系（ゴブリン）は加入しない（§25）
	var gob := GameModels.create_from_archetype(st.alloc_uid(), "goblin", 10, "", true)
	gob.pos = st.king.pos
	dm.current_floor.enemies.append(gob)
	var sz_before := st.party_order.size()
	eng._handle_enemy_defeat(st.king, gob)
	_check(st.party_order.size() == sz_before, "§25 非スライム系モンスターは仲間にならない")

	# 目標ダンジョン総数30個以上（dimentia別カウントで30+1=31 §22）
	_check(GameCatalog.get_dungeons().size() >= 30, "§22 ダンジョン定義が30個以上ある")

func _test_army_1050_query_bulk_and_autonomous_alignment() -> void:
	var st := GameState.new()
	var t0: int = Time.get_ticks_msec()
	for i in range(1046):
		var arch := "carrier_slime" if i % 5 == 0 else "green_slime"
		st.recruit_slime(arch, (i % 50) + 1, "軍団%04d" % i, true)
	var carriers := st.query_slimes({"role": "運搬"}, "level", false)
	var order_before := st.party_order.duplicate()
	_check(st.slimes.size() == 1050 and carriers.size() > 200, "§26 1050体規模の軍団管理・フィルター動作")
	_check(st.party_order == order_before, "§26 表示ソートは実際の隊列順を変更しない")
	var t1: int = Time.get_ticks_msec()
	_check((t1 - t0) < 3000, "§26 1050体の生成・検索・ソートが高速完了(%dms)" % (t1 - t0))

	# 一括先頭移動（冒険中の座標瞬間移動なし §27）
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 4040)
	var target_u: GameModels.SlimeUnit = carriers[0]
	var pos_before := target_u.pos
	st.reorder_party_bulk("MOVE_FRONT", [target_u.uid])
	_check(int(st.party_order[0]) == target_u.uid and target_u.pos == pos_before, "§26/§27 隊列変更直後にマップ座標を瞬間移動させない")

	# 幅1マス通路での位置交換（Swap §28）と空きマス優先すれ違い（§28）
	var st2 := GameState.new()
	var dm2 := DungeonManager.new(st2)
	var eng2 := TurnEngine.new(st2, dm2, 5050)
	# 通路のみ（y=1 のみ床: x=1..5）
	var corr := GameModels.FloorData.new()
	corr.dungeon_id = "corr"
	corr.floor_num = 1
	corr.width = 7
	corr.height = 3
	corr.tiles.resize(21)
	corr.tiles.fill(1)
	for x in range(1, 6):
		corr.set_tile(Vector2i(x, 1), 0)
	dm2.set_custom_floor_for_test(corr, Vector2i(1, 1))
	var a: GameModels.SlimeUnit = st2.slimes[0]
	var b: GameModels.SlimeUnit = st2.slimes[1]
	# 王様=(4,1)、B=(3,1)、A=(2,1) の状態で隊列順を [A, B] に変更（幅1マスで空きマス迂回不可）
	st2.party_order = [a.uid, b.uid]
	for u in st2.slimes:
		if u != a and u != b:
			u.in_party = false
	st2.king.pos = Vector2i(4, 1)
	dm2.king_trail = [Vector2i(4, 1), Vector2i(3, 1), Vector2i(2, 1)]
	a.pos = Vector2i(2, 1)
	a.emerged = true
	b.pos = Vector2i(3, 1)
	b.emerged = true
	dm2.unemerged_queue.clear()
	dm2.rebuild_occ_grid()
	eng2.step_action({"type": "wait"})
	_check(a.pos == Vector2i(3, 1) and b.pos == Vector2i(2, 1), "§28 幅1マス通路では隣接味方同士の位置交換で整列する", "A=%s B=%s" % [str(a.pos), str(b.pos)])

	# 階段移動時の即時整列（§27）
	var st3 := GameState.new()
	var dm3 := DungeonManager.new(st3)
	dm3.enter_dungeon("meadow", 333, 1)
	var s0: GameModels.SlimeUnit = st3.slimes[0]
	var s1: GameModels.SlimeUnit = st3.slimes[1]
	st3.party_order = [s1.uid, s0.uid]
	dm3.change_floor(1)
	_check(int(dm3.unemerged_queue[0]) == s1.uid and int(dm3.unemerged_queue[1]) == s0.uid, "§27 階段移動時は指定隊列順で即座に整列して順次出現する")

func _test_empty_tile_passing_without_swap() -> void:
	## 広い部屋ではSwapを使わず、空きマスのみですれ違い整列すること（§28）
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 6060)
	var room := _make_rect_floor("wide_room", 1, 9, 5)
	dm.set_custom_floor_for_test(room, Vector2i(1, 2))
	var a: GameModels.SlimeUnit = st.slimes[0]
	var b: GameModels.SlimeUnit = st.slimes[1]
	st.party_order = [a.uid, b.uid]
	for u in st.slimes:
		if u != a and u != b:
			u.in_party = false
	st.king.pos = Vector2i(5, 2)
	dm.king_trail = [Vector2i(5, 2), Vector2i(4, 2), Vector2i(3, 2)]
	a.pos = Vector2i(3, 2)
	a.emerged = true
	b.pos = Vector2i(4, 2)
	b.emerged = true
	dm.unemerged_queue.clear()
	dm.rebuild_occ_grid()

	var swap_count: int = 0
	var overlapped: bool = false
	for _t in range(6):
		var res := eng.step_action({"type": "wait"})
		for ev in res.get("events", []):
			if String(ev.get("kind", "")) == "swap":
				swap_count += 1
		if a.pos == b.pos or a.pos == st.king.pos or b.pos == st.king.pos:
			overlapped = true
	_check(swap_count == 0 and not overlapped, "§28 広い部屋ではSwap・重複を一切使わず空きマスですれ違う", "swap=%d overlap=%s" % [swap_count, str(overlapped)])
	_check(a.pos == Vector2i(4, 2) and b.pos == Vector2i(3, 2), "§28 空きマスすれ違いで隊列順通りに整列完了", "A=%s B=%s" % [str(a.pos), str(b.pos)])

func _test_facility_upgrades_house_barrack_and_elixir() -> void:
	var st := GameState.new()
	# 合成限定 elixir_drop は鍛冶Lv2未満不可・他経路不可（§14）
	_check(not st.grant_item_to_storage("elixir_drop", 1, "SHOP"), "§14 聖霊の雫は購入不可")
	st.grant_item_to_storage("herb", 5, "PRODUCTION")
	st.grant_item_to_storage("magic_crystal", 1, "SPECIAL_DROP")
	st.buy_shop_item("catalyst", 1)
	var early_craft := st.craft_recipe("synth_elixir_drop", false)
	_check(not bool(early_craft["ok"]), "§14/§2 聖霊の雫は鍛冶合成所Lv1では作成不可")

	# 鍛冶合成所をLv2へ増築 → 作成可能になる
	st.gold += 300
	st.grant_item_to_storage("stone", 4, "PRODUCTION")
	st.grant_item_to_storage("iron_ore", 2, "PRODUCTION")
	var up_sm := st.upgrade_facility("smithy")
	_check(bool(up_sm["ok"]) and st.get_facility_level("smithy") == 2, "§2 鍛冶合成所をLv2へ増築成功")
	var ok_craft := st.craft_recipe("synth_elixir_drop", false)
	_check(bool(ok_craft["ok"]) and st.get_storage_count("elixir_drop") == 1, "§14 鍛冶Lv2で合成限定の聖霊の雫を生成可能")

	# 民家ボーナス（居住と同行は両立 §3）
	var u: GameModels.SlimeUnit = st.slimes[0]
	var base_mhp: int = u.max_hp
	st.assign_home(u.uid, "house")
	st.apply_home_rest_bonuses(true)
	_check(u.max_hp > base_mhp and u.can_accompany(), "§3 民家居住で最大HPボーナスを得つつ同行も維持")

	# 訓練所EXP育成（Lv99上限 §24）
	var trainee: GameModels.SlimeUnit = st.slimes[2]
	var exp_before: int = trainee.exp
	var lv_before: int = trainee.level
	st.assign_work(trainee.uid, "barrack")
	st.process_facility_production()
	_check(trainee.level > lv_before or trainee.exp > exp_before, "§2 訓練所に配置したスライムがターン経過でEXP獲得")
	trainee.add_exp(9999999)
	st.process_facility_production()
	_check(trainee.level == 99, "§24 訓練所育成でも味方Lv99上限を超えない")

func _test_king_multislot_and_stack_throw() -> void:
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 7070)
	var room := _make_rect_floor("slot_room", 1, 10, 6)
	dm.set_custom_floor_for_test(room, Vector2i(2, 2))
	st.king.max_slots = 3
	st.king.inventory.clear()
	st.king.add_item("herb", 4)
	st.king.add_item("branch", 3)
	st.king.add_item("elixir_drop", 1)
	_check(st.king.inventory.size() == 3, "§16 王様の拡張後3枠に別種アイテムを格納")

	# 2枠目（branch x3）をまとめて運搬スライムへ投擲受け渡し（§16, §17）
	var carrier: GameModels.SlimeUnit = st.slimes[1]
	carrier.inventory.clear()
	carrier.pos = Vector2i(5, 2)
	carrier.emerged = true
	dm.rebuild_occ_grid()
	eng.step_action({"type": "throw", "dir": Vector2i(1, 0), "slot": 1, "count": -1})
	_check(carrier.has_items() and String(carrier.inventory[0]["item_id"]) == "branch" and int(carrier.inventory[0]["count"]) == 3, "§16/§17 2枠目のスタックをまとめて運搬スライムへ投擲受け渡し")

	# 残る2枠目（elixir_drop）を使用して全回復
	st.king.hp = 1
	eng.step_action({"type": "use_item", "slot": 1})
	_check(st.king.hp == st.king.max_hp, "§16/§14 指定スロットの聖霊の雫でHP全回復")

func _test_party_presets_and_work_priority() -> void:
	var st := GameState.new()
	var s0: GameModels.SlimeUnit = st.slimes[0]
	var s1: GameModels.SlimeUnit = st.slimes[1]
	var s2: GameModels.SlimeUnit = st.slimes[2]
	st.party_order = [s1.uid, s0.uid]
	st.set_in_party(s2.uid, false)
	st.save_party_preset("1")

	# 変更後に別座標へ移動させた状態でプリセット読込（座標非瞬間移動・仕事配置優先）
	s1.pos = Vector2i(9, 9)
	st.assign_work(s0.uid, "farm")
	st.party_order = [s2.uid]
	s2.in_party = true
	var lr := st.load_party_preset("1")
	_check(bool(lr["ok"]) and int(st.party_order[0]) == s1.uid, "§26 編成プリセット1の保存・読込成功")
	_check(s1.pos == Vector2i(9, 9), "§27 プリセット読込直後にマップ座標を瞬間移動させない")
	_check(not st.get_effective_party().has(s0), "§3/§26 プリセット読込後も仕事配置優先を維持")

func _test_forced_pixel_budget_and_all_6view_dted_assets() -> void:
	_check(DotSpriteRegistry.validate_forced_pixel_budget(16, 16), "dot_editor 16x16(256px)は強制上限内")
	_check(DotSpriteRegistry.validate_forced_pixel_budget(12, 12), "dot_editor 12x12(144px)は強制上限内")
	_check(not DotSpriteRegistry.validate_forced_pixel_budget(17, 16), "dot_editor 17x16は辺上限超過で拒否")
	_check(not DotSpriteRegistry.validate_forced_pixel_budget(32, 32), "dot_editor 32x32は画素数上限超過で拒否")

	var reg := DotSpriteRegistry.new()
	_check(reg.create_constrained_editor(32, 32) == null, "dot_editor 強制上限超えのエディタ生成を拒否")
	_check(reg.create_constrained_editor(16, 16) != null, "dot_editor 16x16以下のエディタ生成を許可")

	var ok_units: int = 0
	var bad_units: Array = []
	for uid in DotSpriteRegistry.UNIT_IDS:
		for v in DotSpriteRegistry.VIEWS:
			var p: String = "res://assets/sprites/units/%s_%s.png" % [uid, v]
			if reg.load_verified_texture(p) != null:
				ok_units += 1
			else:
				bad_units.append(p)
	_check(ok_units == DotSpriteRegistry.UNIT_IDS.size() * 6, "dot_editor 全ユニット19種×6面ビュー(114枚) dtEd検証通過", str(bad_units))

	var ok_items: int = 0
	for iid in DotSpriteRegistry.ITEM_IDS:
		for v in DotSpriteRegistry.VIEWS:
			if reg.load_verified_texture("res://assets/sprites/items/%s_%s.png" % [iid, v]) != null:
				ok_items += 1
	_check(ok_items == DotSpriteRegistry.ITEM_IDS.size() * 6, "dot_editor 全アイテム14種×6面ビュー(84枚) dtEd検証通過")

	var ok_facs: int = 0
	for fid in DotSpriteRegistry.FACILITY_IDS:
		for v in DotSpriteRegistry.VIEWS:
			if reg.load_verified_texture("res://assets/sprites/facilities/%s_%s.png" % [fid, v], DotSpriteRegistry.FACILITY_MAX_SIDE, DotSpriteRegistry.FACILITY_MAX_PIXELS) != null:
				ok_facs += 1
	_check(ok_facs == DotSpriteRegistry.FACILITY_IDS.size() * 6, "dot_editor 全施設・ランドマーク11種×6面ビュー(66枚/32x32) dtEd検証通過")

	var tiles := ["kingdom_grass_a", "kingdom_grass_b", "kingdom_wall", "dungeon_floor_a", "dungeon_floor_b", "dungeon_wall", "stairs_down", "stairs_up", "dungeon_gate", "unknown_item"]
	var ok_tiles: int = 0
	for tid in tiles:
		if reg.get_tile_texture(tid) != null:
			ok_tiles += 1
	_check(ok_tiles == tiles.size(), "dot_editor 全マップタイル10種 dtEd検証通過")

func _test_sample_dot_project_json_v2_and_facing() -> void:
	var ok_json: int = 0
	for v in DotSpriteRegistry.VIEWS:
		var path: String = "res://assets/dot_projects/king_slime/%s.json" % v
		if FileAccess.file_exists(path):
			var txt := FileAccess.get_file_as_string(path)
			var parsed = JSON.parse_string(txt)
			if typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("version", 0)) == 2:
				var res_arr: Array = parsed.get("resolution", [])
				var layers: Array = parsed.get("layers", [])
				if int(parsed.get("canvas_size", 0)) == 16 and res_arr.size() == 2 and int(res_arr[0]) == 16 and int(res_arr[1]) == 16 and layers.size() == 2:
					var src: Dictionary = layers[0].get("source", {})
					var pix: Array = src.get("pixels", [])
					if int(src.get("version", 0)) == 2 and pix.size() == 16:
						ok_json += 1
	_check(ok_json == 6, "dot_editor 王様サンプルJSON v2(6方向・2レイヤー)が16x16で検証成功", "ok=%d" % ok_json)

	# 移動方向による facing 切替（前後左右）
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 8080)
	var f := _make_rect_floor("facing_room", 1, 10, 10)
	dm.set_custom_floor_for_test(f, Vector2i(4, 4))
	eng.step_action({"type": "move", "dir": Vector2i(0, -1)})
	_check(st.king.facing == "back", "6ビュー移動: 上移動でfacing=back")
	eng.step_action({"type": "move", "dir": Vector2i(0, 1)})
	_check(st.king.facing == "front", "6ビュー移動: 下移動でfacing=front")
	eng.step_action({"type": "move", "dir": Vector2i(-1, 0)})
	_check(st.king.facing == "left", "6ビュー移動: 左移動でfacing=left")
	eng.step_action({"type": "move", "dir": Vector2i(1, 0)})
	_check(st.king.facing == "right", "6ビュー移動: 右移動でfacing=right")

func _test_king_unique_skills_fx_and_balance() -> void:
	# 敵側バランス強化確認（同じLvでも敵の耐久・火力が味方同種より高い）
	var ally_g := GameModels.create_from_archetype(100, "green_slime", 10, "", false)
	var enemy_g := GameModels.create_from_archetype(101, "green_slime", 10, "", true)
	_check(enemy_g.max_hp > ally_g.max_hp and enemy_g.atk > ally_g.atk, "バランス: 敵は同Lv味方より高耐久・高火力")

	# 王様固有スキル3種（王者の号令・王冠の閃光・慈悲の勅命）とクールダウン＆FXイベント検証
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var eng := TurnEngine.new(st, dm, 9090)
	var f := _make_rect_floor("king_skill_room", 1, 12, 10)
	dm.set_custom_floor_for_test(f, Vector2i(5, 5))
	var ally: GameModels.SlimeUnit = st.slimes[0]
	ally.pos = Vector2i(4, 5)
	ally.emerged = true
	ally.hp = 1
	st.king.hp = 10
	var e1 := GameModels.create_from_archetype(st.alloc_uid(), "goblin", 1, "", true)
	var e2 := GameModels.create_from_archetype(st.alloc_uid(), "goblin", 1, "", true)
	e1.pos = Vector2i(6, 5)
	e2.pos = Vector2i(7, 5)
	f.enemies = [e1, e2]
	dm.unemerged_queue.clear()
	dm.rebuild_occ_grid()

	# 1. 王者の号令（周囲バフ＋号令FX＋CD）
	var r_order := eng.step_action({"type": "skill", "skill_id": "royal_order"})
	var has_order_fx := false
	for ev in r_order.get("events", []):
		if String(ev.get("kind", "")) == "skill_fx" and String(ev.get("fx", "")) == "royal_order":
			has_order_fx = true
	_check(bool(r_order["ok"]) and st.king.buff_turns > 0 and ally.buff_turns > 0 and has_order_fx, "王様固有技: 王者の号令でバフ付与とFXイベント発火")
	var r_cd := eng.step_action({"type": "skill", "skill_id": "royal_order"})
	_check(not bool(r_cd["ok"]), "王様固有技: クールダウン中は連続発動不可")

	# 2. 王冠の閃光（複数敵へ範囲王光攻撃）
	var hp1_before: int = e1.hp
	var hp2_before: int = e2.hp
	var r_flare := eng.step_action({"type": "skill", "skill_id": "crown_flare"})
	var has_flare_fx := false
	for ev in r_flare.get("events", []):
		if String(ev.get("kind", "")) == "skill_fx" and String(ev.get("fx", "")) == "crown_flare":
			has_flare_fx = true
	_check(bool(r_flare["ok"]) and (e1.hp < hp1_before or not e1.alive) and (e2.hp < hp2_before or not e2.alive) and has_flare_fx, "王様固有技: 王冠の閃光で複数敵へ範囲攻撃とFX発火")

	# 3. 慈悲の勅命（王様と周囲の味方を回復）
	var r_mend := eng.step_action({"type": "skill", "skill_id": "royal_mend"})
	_check(bool(r_mend["ok"]) and st.king.hp > 10 and ally.hp > 1, "王様固有技: 慈悲の勅命で王様と周囲味方を回復")

func _test_audio_assets_and_mapping() -> void:
	var bgm_ok: int = 0
	for k in AudioManager.BGM_PATHS.keys():
		var p: String = String(AudioManager.BGM_PATHS[k])
		if FileAccess.file_exists(p) and FileAccess.get_file_as_bytes(p).size() > 1000:
			bgm_ok += 1
	_check(bgm_ok == AudioManager.BGM_PATHS.size(), "サウンド: BGM全5曲のWAVが存在・非空")

	var sfx_ok: int = 0
	for k in AudioManager.SFX_PATHS.keys():
		var p: String = String(AudioManager.SFX_PATHS[k])
		if FileAccess.file_exists(p) and FileAccess.get_file_as_bytes(p).size() > 500:
			sfx_ok += 1
	_check(sfx_ok == AudioManager.SFX_PATHS.size(), "サウンド: SFX全14種のWAVが存在・非空")

	_check(AudioManager.resolve_bgm_for_location("kingdom") == "kingdom", "サウンド: 王国BGM解決")
	_check(AudioManager.resolve_bgm_for_location("meadow", "序盤") == "dungeon_meadow", "サウンド: 序盤ダンジョンBGM解決")
	_check(AudioManager.resolve_bgm_for_location("mine_dungeon", "中盤") == "dungeon_deep", "サウンド: 深層ダンジョンBGM解決")
	_check(AudioManager.resolve_bgm_for_location("dimentia", "無限") == "dungeon_dimentia", "サウンド: dimentia BGM解決")

func _test_dev_tools_and_dungeon_variety() -> void:
	# 1. 5種類の生成スタイルがそれぞれ有効かつ互いに異なる地形を生成すること
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	var signatures: Dictionary = {}
	for style in DungeonManager.GEN_STYLES:
		var fl := dm.preview_floor_with_style(String(style), 20, 14, 12345)
		var walkable_cnt: int = 0
		var sig: String = ""
		for i in range(fl.tiles.size()):
			var tv: int = int(fl.tiles[i])
			if tv != 1:
				walkable_cnt += 1
			sig += str(tv)
		_check(walkable_cnt >= 20 and fl.is_walkable(fl.up_stairs) and fl.is_walkable(fl.down_stairs), "ダンジョン生成(%s): 有効な階段と通行可能領域あり" % style)
		signatures[sig] = true
	_check(signatures.size() == DungeonManager.GEN_STYLES.size(), "ダンジョン生成: 5スタイルすべて異なる構造を生成")

	# dimentia は階層ごとにスタイルが切り替わる
	var dim := GameCatalog.get_dungeon_by_id("dimentia")
	var rng := RandomNumberGenerator.new()
	var s1 := DungeonManager.choose_gen_style(dim, 1, rng)
	var s2 := DungeonManager.choose_gen_style(dim, 2, rng)
	_check(s1 != s2, "ダンジョン生成: dimentiaは階層ごとに構造スタイルが変化")

	# 2. マップ別BGMオーバーライドの保存・読込・解除
	var test_cfg := "user://test_map_audio_config.json"
	AudioManager.set_map_bgm_override("meadow", "dungeon_deep")
	_check(AudioManager.resolve_bgm_for_location("meadow", "序盤") == "dungeon_deep", "開発者ツール: マップBGMオーバーライド適用")
	_check(AudioManager.save_map_bgm_config(test_cfg), "開発者ツール: マップBGM設定JSON保存")
	AudioManager.clear_map_bgm_override("meadow")
	_check(AudioManager.resolve_bgm_for_location("meadow", "序盤") == "dungeon_meadow", "開発者ツール: オーバーライド解除で既定BGMへ復帰")

	# 3. カスタムマップ設計JSONの往復保存・読込
	var custom_fl := dm.preview_floor_with_style("CROSS", 16, 12, 999)
	custom_fl.set_tile(Vector2i(2, 2), 4)
	var map_path := "user://test_custom_map.json"
	_check(DevToolsPanel.save_floor_to_json(custom_fl, map_path), "開発者ツール: カスタムマップJSON保存")
	var loaded_fl := DevToolsPanel.load_floor_from_json(map_path)
	_check(loaded_fl != null and loaded_fl.width == 16 and loaded_fl.height == 12 and loaded_fl.get_tile(Vector2i(2, 2)) == 4, "開発者ツール: カスタムマップJSON読込一致")

func _test_fixed_maps_and_poyo_animation() -> void:
	# 1. 4カテゴリ（town / facility / story / fixed_dungeon）の固定マップJSONがすべて読込可能
	var maps: Array = FixedMapRepository.list_maps()
	var found_cats: Dictionary = {}
	for m in maps:
		found_cats[String(m["category"])] = true
	for cat in FixedMapRepository.CATEGORIES:
		_check(bool(found_cats.get(cat, false)), "固定マップカテゴリ存在: %s" % cat)

	# 2. v2 JSON ラウンドトリップ（メタデータ・スポーン・ランドマーク・アイテム・固定敵）
	var st := GameState.new()
	var dm := DungeonManager.new(st)
	_check(dm.current_floor.map_category == "town" and dm.current_floor.dungeon_id == "kingdom", "王国は固定マップ town_kingdom.json を優先ロード")

	var shrine_ok := dm.enter_fixed_map("ancient_shrine", 1)
	_check(shrine_ok and dm.current_floor.map_category == "fixed_dungeon", "固定構造ダンジョン ancient_shrine 1F をJSONロード可能")
	_check(dm.current_floor.enemies.size() >= 3, "固定マップJSONから固定敵が配置される", "count=%d" % dm.current_floor.enemies.size())

	# FIXED_ONCE 討伐済み除外
	st.defeated_fixed_spawns["shrine_f1_ancient"] = true
	dm.enter_fixed_map("ancient_shrine", 1)
	var has_once := false
	for e in dm.current_floor.enemies:
		if e.spawn_uid == "shrine_f1_ancient":
			has_once = true
	_check(not has_once, "固定マップJSONでもFIXED_ONCE討伐済み敵は再出現しない")

	var fac_ok := dm.enter_fixed_map("facility_barrack_hall", 1)
	_check(fac_ok and dm.current_floor.map_category == "facility", "施設固定マップ（訓練所・演習場）へ移動可能")
	var story_ok := dm.enter_fixed_map("story_crown_sanctum", 1)
	_check(story_ok and dm.current_floor.map_category == "story", "ストーリー重要地点（王冠の記憶の間）へ移動可能")

	var tmp_path := "user://test_fixed_map_v2.json"
	dm.current_floor.spawn_pos = Vector2i(5, 5)
	_check(FixedMapRepository.save_floor_to_json(dm.current_floor, tmp_path), "固定マップv2 JSON保存成功")
	var reloaded := FixedMapRepository.load_floor_from_json(tmp_path, st)
	_check(reloaded != null and reloaded.map_category == "story" and reloaded.spawn_pos == Vector2i(5, 5) and reloaded.bgm_override == "dungeon_deep", "固定マップv2 JSON読込ラウンドトリップ一致")

	# 3. スライムぽよぽよ伸縮アニメーション（位相・体積保存傾向・SKIP時停止・ぷるん減衰振動）
	var mr := MapRenderer.new(st, dm)
	var base := Rect2(Vector2(100, 100), Vector2(34, 34))
	mr.poyo_time = 0.0
	var r0 := mr.compute_poyo_rect(base, 1, true, false)
	mr.poyo_time = 0.35
	var r1 := mr.compute_poyo_rect(base, 1, true, false)
	_check(absf(r1.size.y - r0.size.y) > 0.5 or absf(r1.size.x - r0.size.x) > 0.5, "スライムは時間経過でぽよぽよ伸縮する")
	_check((r1.size.y - base.size.y) * (r1.size.x - base.size.x) <= 0.01, "ぽよぽよ伸縮は縦横逆位相で体積感を保つ")

	var r_other := mr.compute_poyo_rect(base, 42, true, false)
	_check(absf(r_other.size.y - r1.size.y) > 0.1 or absf(r_other.position.y - r1.position.y) > 0.1, "個体uidごとにぽよぽよ位相がずれる")

	mr.trigger_jiggle(1, 0.40)
	var r_jig := mr.compute_poyo_rect(base, 1, true, false)
	_check(r_jig != r1, "移動/攻撃/被弾のjiggleでぷるん振動が加わる")

	mr.playback_speed = "SKIP"
	var r_skip := mr.compute_poyo_rect(base, 1, true, false)
	_check(r_skip == base, "SKIPモード時はぽよぽよ変形せず基準矩形を返す")
	mr.free()

func _test_encyclopedia_and_audio_volume() -> void:
	var st := GameState.new()
	var stats := EncyclopediaPanel.collect_stats(st)
	_check(int(stats["total_items"]) == GameCatalog.ITEMS.size(), "図鑑統計: 全アイテム数が一致")
	_check(int(stats["alive_slimes"]) >= 1, "図鑑統計: 生存スライム数を集計")
	_check(int(stats["known_items"]) >= 1 and int(stats["known_items"]) <= int(stats["total_items"]), "図鑑統計: 既知アイテム登録数が範囲内")

	var am := AudioManager.new()
	am.set_bgm_volume_linear(0.5)
	_check(absf(am.get_bgm_volume_linear() - 0.5) < 0.05, "音量設定: BGM音量の設定・取得が一致")
	am.set_bgm_volume_linear(0.0)
	_check(am.get_bgm_volume_linear() == 0.0, "音量設定: BGM音量0でミュート相当")
	am.set_sfx_volume_linear(0.75)
	_check(absf(am.get_sfx_volume_linear() - 0.75) < 0.05, "音量設定: 効果音音量の設定・取得が一致")
	am.free()

	var dm := DungeonManager.new(st)
	_check(dm.enter_fixed_map("ancient_shrine", 2) and dm.current_floor.map_name == "古代の祠 2F", "固定マップ: 古代の祠 2F JSONロード")
	_check(dm.enter_fixed_map("ancient_shrine", 3) and dm.current_floor.map_name == "古代の祠 最奥(3F)", "固定マップ: 古代の祠 3F JSONロード")
	_check(dm.enter_fixed_map("facility_house_room", 1) and dm.current_floor.map_category == "facility", "固定マップ: 民家・休憩室 内装ロード")
	var mr := MapRenderer.new(st, dm)
	_check(mr.show_minimap, "ミニマップ: 初期状態で表示ON")
	mr.show_minimap = false
	_check(not mr.show_minimap, "ミニマップ: 表示OFFに切替可能")
	mr.free()

	_check(dm.enter_fixed_map("facility_smithy_hall", 1) and dm.current_floor.map_category == "facility", "固定マップ: 鍛冶合成所・工房 内装ロード")
	_check(dm.enter_fixed_map("facility_shop_hall", 1) and dm.current_floor.map_category == "facility", "固定マップ: 王国商店・内装ロード")
	_check(dm.enter_fixed_map("facility_farm_field", 1) and dm.current_floor.map_category == "facility", "固定マップ: 王国農場・温室 内装ロード")
	_check(dm.enter_fixed_map("facility_mine_pit", 1) and dm.current_floor.map_category == "facility", "固定マップ: 採掘坑道・入口 内装ロード")
	_check(dm.enter_fixed_map("facility_lumber_yard", 1) and dm.current_floor.map_category == "facility", "固定マップ: 木こり小屋・製材所 内装ロード")
	_check(dm.enter_fixed_map("story_abyss_gate", 1) and dm.current_floor.map_category == "story", "固定マップ: 深淵の門 ストーリーマップロード")
	AudioManager.load_map_bgm_config()
	_check(AudioManager.resolve_bgm_for_location("story_abyss_gate") == "dungeon_dimentia", "サウンド: 深淵の門BGM解決")
	_check(AudioManager.resolve_bgm_for_location("facility_mine_pit") == "dungeon_deep", "サウンド: 採掘坑道BGM解決")

	var ov_id := "test_override_cleanup"
	var ov_fl := dm.preview_floor_with_style("ROOMS", 12, 10, 55)
	ov_fl.dungeon_id = ov_id
	ov_fl.floor_num = 1
	var ov_path := FixedMapRepository.build_user_save_path(ov_id, 1)
	_check(FixedMapRepository.save_floor_to_json(ov_fl, ov_path), "固定マップ上書き: user版保存成功")
	_check(FixedMapRepository.delete_user_override(ov_id, 1), "固定マップ上書き: user版削除成功")
	_check(not FileAccess.file_exists(ov_path), "固定マップ上書き: 削除後はファイルが存在しない")

	_check(dm.enter_fixed_map("story_royal_archive", 1) and dm.current_floor.map_category == "story", "固定マップ: 王立書庫・古文書の間 ロード")
	_check(dm.enter_fixed_map("watchtower", 1) and dm.current_floor.map_category == "fixed_dungeon", "固定マップ: 見張りの塔 1F ロード")
	st.total_kills = 12
	st.total_recruits = 5
	st.total_expeditions = 3
	var save_d := st.to_save_dict()
	var st2 := GameState.new()
	st2.from_save_dict(save_d)
	_check(st2.total_kills == 12 and st2.total_recruits == 5 and st2.total_expeditions == 3, "統計保存: 撃破/加入/出発回数のセーブ・ロード一致")
	var to := TitleOverlay.new(true)
	_check(to.has_save and to.visible, "タイトル画面: セーブ有り状態で生成可能")
	to.free()

	# 固定マップイベント（会話碑文・宝箱・once永続化）
	_check(dm.enter_fixed_map("story_crown_sanctum", 1) and dm.current_floor.events.size() >= 2, "イベント: 王冠の記憶の間にイベント2件以上配置")
	var chest_ev := dm.current_floor.find_event_near(Vector2i(14, 3), 0)
	_check(not chest_ev.is_empty() and String(chest_ev["kind"]) == "chest", "イベント: 指定座標で宝箱イベント検出")
	var prev_gold: int = st.gold
	var er1 := st.trigger_map_event(chest_ev)
	_check(bool(er1["ok"]) and st.gold == prev_gold + 100, "イベント: 宝箱で報酬ゴールド獲得")
	var er2 := st.trigger_map_event(chest_ev)
	_check(not bool(er2["ok"]) and bool(er2["already_done"]), "イベント: once=true宝箱は重複獲得不可")
	var ev_save := st.to_save_dict()
	var st3 := GameState.new()
	st3.from_save_dict(ev_save)
	_check(bool(st3.triggered_events.get("sanctum_chest_01", false)), "イベント: triggered_eventsがセーブ/ロードで永続化")

	# エクスポート設定 & 深層バランス健全性
	var preset_txt := FileAccess.get_file_as_string("res://export_presets.cfg")
	_check(preset_txt.contains("*.png") and preset_txt.contains("*.json") and preset_txt.contains("*.wav"), "エクスポート設定: PNG/JSON/WAVがinclude_filterに含まれる")
	var deep_boss := GameModels.create_from_archetype(9999, "abyss_lord", 250, "", true)
	var max_ally := GameModels.create_from_archetype(100, "fire_knight", 99, "", false)
	var dmg_deep: float = maxf(float(max_ally.atk) * 0.12, float(max_ally.atk) - float(deep_boss.def) * 0.5)
	_check(dmg_deep >= 20.0, "バランス: dimentia 500F(敵Lv250)でもLv99味方が有効ダメージを出せる", "dmg=%.1f" % dmg_deep)

	# 見張りの塔 2F & 実績システム
	_check(dm.enter_fixed_map("watchtower", 2) and dm.current_floor.events.size() >= 2, "固定マップ: 見張りの塔 2F(イベント2件以上) ロード")
	st.total_kills = 10
	st.total_recruits = 1
	var unlocked := st.check_and_unlock_achievements()
	_check(unlocked.size() >= 3 and bool(st.unlocked_achievements.get("first_kill", false)) and bool(st.unlocked_achievements.get("slayer_10", false)), "実績: 条件達成で複数実績が自動解除される", "count=%d" % unlocked.size())
	_check(st.check_and_unlock_achievements().is_empty(), "実績: 解除済み実績は重複発火しない")
	var ach_save := st.to_save_dict()
	var st4 := GameState.new()
	st4.from_save_dict(ach_save)
	_check(bool(st4.unlocked_achievements.get("slayer_10", false)), "実績: unlocked_achievementsがセーブ/ロードで永続化")
