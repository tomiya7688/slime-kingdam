class_name GameState
extends RefCounted
## 王国の永続状態管理（軍団・隊列・既知アイテム・入手履歴・固定敵討伐・クエスト・セーブ/ロード）

var next_uid: int = 1
var king: GameModels.SlimeUnit = null
var slimes: Array = [] # 王様以外の全仲間スライム（死亡個体も含め履歴保持）
var slime_map: Dictionary = {} # uid -> SlimeUnit
var party_order: Array = [] # 同行隊列の目標順（uid配列）
var storage: Dictionary = {} # item_id -> count
var gold: int = 120
var known_items: Dictionary = {} # item_id -> true（帰還時に登録 §18）
var lifetime_acquired: Dictionary = {} # archetype_id -> 累計加入数（死亡しても減らない §5, §6）
var defeated_fixed_spawns: Dictionary = {} # spawn_uid -> true（固定出現の討伐記録 §21）
var triggered_events: Dictionary = {} # event_id -> true（固定マップの初回会話・宝箱）
var unlocked_achievements: Dictionary = {} # achievement_id -> true
var completed_quests: Dictionary = {} # quest_id -> true
var deepest_dimentia_floor: int = 0
var turn_count: int = 0
var total_kills: int = 0
var total_recruits: int = 0
var total_expeditions: int = 0
var facilities: Dictionary = {} # facility_id -> {"level": int, "progress": int}
var group_tactic: String = "BALANCE" # BALANCE / AGGRESSIVE / GUARD / ALIGN
var party_presets: Dictionary = {} # slot_key -> Array of uid
var rng_state: int = 123456789
var last_save_json: String = ""
var save_path: String = "user://slime_kingdom_save.json"

func _init() -> void:
	init_new_game()

func init_new_game() -> void:
	next_uid = 1
	slimes.clear()
	slime_map.clear()
	party_order.clear()
	storage.clear()
	known_items.clear()
	lifetime_acquired.clear()
	defeated_fixed_spawns.clear()
	triggered_events.clear()
	unlocked_achievements.clear()
	completed_quests.clear()
	deepest_dimentia_floor = 0
	turn_count = 0
	total_kills = 0
	total_recruits = 0
	total_expeditions = 0
	gold = 120
	group_tactic = "BALANCE"
	party_presets.clear()
	facilities.clear()
	for fid in GameCatalog.FACILITIES.keys():
		facilities[fid] = {"level": 1, "progress": 0}
	king = GameModels.create_king(alloc_uid())
	# 初期の仲間（戦闘・回復・運搬をバランス良く配置）
	var s1 := recruit_slime("green_slime", 1, "ミドリ", true)
	var s2 := recruit_slime("carrier_slime", 1, "ハコビ", true)
	var s3 := recruit_slime("heal_slime", 1, "ユリ", true)
	var s4 := recruit_slime("blue_slime", 1, "アオ", true)
	if s1 != null:
		s1.home_facility_id = "house"
	if s2 != null:
		s2.home_facility_id = "house"
	if s3 != null:
		s3.home_facility_id = "house"
	if s4 != null:
		s4.home_facility_id = "house"
	# 初期倉庫（正規経路のみ）
	grant_item_to_storage("herb", 3, "PRODUCTION")
	grant_item_to_storage("seed", 5, "PRODUCTION")
	grant_item_to_storage("branch", 2, "PRODUCTION")
	# 初期の既知アイテムは「やくそう」のみ（他は持ち帰って初めて既知になる §18）
	known_items["herb"] = true
	save_snapshot_in_memory()

func alloc_uid() -> int:
	var id := next_uid
	next_uid += 1
	return id

func can_acquire_archetype(archetype_id: String) -> bool:
	var info: Dictionary = GameCatalog.MONSTERS.get(archetype_id, {})
	if info.is_empty() or not bool(info.get("is_slime", false)):
		return false
	var limit_type: String = String(info.get("limit_type", "UNLIMITED"))
	if limit_type == "UNLIMITED":
		return true
	var max_acq: int = int(info.get("max_acquire", 1))
	return int(lifetime_acquired.get(archetype_id, 0)) < max_acq

func recruit_slime(archetype_id: String, level: int, custom_name: String = "", add_to_party: bool = true) -> GameModels.SlimeUnit:
	## 入手制限を検証し、新規加入スライムは原則として同行隊列の最後尾に追加（§6, §24, §25）
	if not can_acquire_archetype(archetype_id):
		return null
	var u := GameModels.create_from_archetype(alloc_uid(), archetype_id, level, custom_name, false)
	slimes.append(u)
	slime_map[u.uid] = u
	lifetime_acquired[archetype_id] = int(lifetime_acquired.get(archetype_id, 0)) + 1
	if add_to_party and party_order.size() < GameCatalog.MAX_PARTY_FOLLOW:
		u.in_party = true
		party_order.append(u.uid)
	return u

func get_slime(uid: int) -> GameModels.SlimeUnit:
	if king != null and king.uid == uid:
		return king
	return slime_map.get(uid, null)

func get_effective_party() -> Array:
	## 生存・同行指定・施設未配置（配置優先 §3）のスライムを party_order 順で返す
	var res: Array = []
	var seen: Dictionary = {}
	for uid in party_order:
		if seen.has(uid):
			continue
		seen[uid] = true
		var u: GameModels.SlimeUnit = slime_map.get(uid, null)
		if u != null and u.can_accompany():
			res.append(u)
			if res.size() >= GameCatalog.MAX_PARTY_FOLLOW:
				break
	return res

func assign_work(uid: int, facility_id: String) -> bool:
	## 施設・仕事への配置。同行より配置を優先する（§3）
	var u: GameModels.SlimeUnit = slime_map.get(uid, null)
	if u == null or not u.alive:
		return false
	if facility_id != "" and not GameCatalog.FACILITIES.has(facility_id):
		return false
	if facility_id != "" and String(GameCatalog.FACILITIES[facility_id]["kind"]) == "home":
		u.home_facility_id = facility_id
		return true
	u.work_facility_id = facility_id
	return true

func assign_home(uid: int, facility_id: String) -> bool:
	var u: GameModels.SlimeUnit = slime_map.get(uid, null)
	if u == null or not u.alive:
		return false
	u.home_facility_id = facility_id
	return true

func set_in_party(uid: int, enable: bool) -> bool:
	var u: GameModels.SlimeUnit = slime_map.get(uid, null)
	if u == null or not u.alive:
		return false
	u.in_party = enable
	if enable:
		if not party_order.has(uid) and party_order.size() < GameCatalog.MAX_PARTY_FOLLOW:
			party_order.append(uid)
	else:
		party_order.erase(uid)
	return true

func move_party_unit(uid: int, delta: int) -> void:
	## 個別の隊列順変更（delta=-1 前, +1 後, -9999 先頭, +9999 最後尾）
	var idx: int = party_order.find(uid)
	if idx == -1:
		return
	var target: int = clampi(idx + delta, 0, party_order.size() - 1)
	if target == idx:
		return
	party_order.remove_at(idx)
	party_order.insert(target, uid)

func reorder_party_bulk(mode: String, target_uids: Array) -> void:
	## 一括編成変更（§26）。マップ座標は一切書き換えない（§27）。
	if target_uids.is_empty():
		return
	var valid_targets: Array = []
	var target_set: Dictionary = {}
	for uid_v in target_uids:
		var uid: int = int(uid_v)
		if target_set.has(uid):
			continue
		var u: GameModels.SlimeUnit = slime_map.get(uid, null)
		if u != null and u.alive:
			valid_targets.append(uid)
			target_set[uid] = true
	match mode:
		"APPLY_ORDER":
			# 指定順で先頭に再配列し、残りの同行個体を後ろへ維持
			var next_order: Array = []
			for uid in valid_targets:
				var u: GameModels.SlimeUnit = slime_map[uid]
				if u.in_party:
					next_order.append(uid)
			for uid in party_order:
				if not target_set.has(uid):
					next_order.append(uid)
			party_order = next_order
		"MOVE_FRONT":
			var kept: Array = []
			for uid in party_order:
				if not target_set.has(uid):
					kept.append(uid)
			var front: Array = []
			for uid in valid_targets:
				var u: GameModels.SlimeUnit = slime_map[uid]
				u.in_party = true
				front.append(uid)
			front.append_array(kept)
			party_order = front
		"MOVE_BACK":
			var kept2: Array = []
			for uid in party_order:
				if not target_set.has(uid):
					kept2.append(uid)
			for uid in valid_targets:
				var u: GameModels.SlimeUnit = slime_map[uid]
				u.in_party = true
				kept2.append(uid)
			party_order = kept2
		"JOIN_PARTY":
			for uid in valid_targets:
				var u: GameModels.SlimeUnit = slime_map[uid]
				u.in_party = true
				if not party_order.has(uid) and party_order.size() < GameCatalog.MAX_PARTY_FOLLOW:
					party_order.append(uid)
		"LEAVE_PARTY":
			for uid in valid_targets:
				var u: GameModels.SlimeUnit = slime_map[uid]
				u.in_party = false
			var filtered: Array = []
			for uid in party_order:
				if not target_set.has(uid):
					filtered.append(uid)
			party_order = filtered

func query_slimes(filters: Dictionary = {}, sort_key: String = "party", sort_asc: bool = true) -> Array:
	## 1000体規模対応の検索・複合フィルター・隊列独立表示ソート（§26）
	var name_q: String = String(filters.get("name", "")).to_lower()
	var species_q: String = String(filters.get("species", "")).to_lower()
	var color_f: String = String(filters.get("color", ""))
	var role_f: String = String(filters.get("role", ""))
	var state_f: String = String(filters.get("state", ""))
	var rarity_f: String = String(filters.get("rarity", ""))
	var has_item_f: String = String(filters.get("has_item", ""))
	var include_dead: bool = bool(filters.get("include_dead", false))

	var order_rank: Dictionary = {}
	for i in range(party_order.size()):
		order_rank[party_order[i]] = i

	var out: Array = []
	for u in slimes:
		if not include_dead and not u.alive:
			continue
		if name_q != "" and not u.name.to_lower().contains(name_q):
			continue
		if species_q != "":
			var sp_label := GameCatalog.get_species_label(u.species).to_lower()
			if not u.species.to_lower().contains(species_q) and not sp_label.contains(species_q):
				continue
		if color_f != "" and u.color != color_f:
			continue
		if role_f != "" and u.get_role_label() != role_f:
			continue
		if rarity_f != "" and u.limit_type != rarity_f:
			continue
		if has_item_f == "YES" and not u.has_items():
			continue
		if has_item_f == "NO" and u.has_items():
			continue
		if state_f != "":
			match state_f:
				"PARTY":
					if not u.can_accompany():
						continue
				"WORK":
					if u.work_facility_id == "":
						continue
				"WAIT":
					if u.can_accompany() or u.work_facility_id != "" or not u.alive:
						continue
				"DEAD":
					if u.alive:
						continue
		out.append(u)

	out.sort_custom(func(a: GameModels.SlimeUnit, b: GameModels.SlimeUnit) -> bool:
		var cmp: int = 0
		match sort_key:
			"party":
				var ra: int = int(order_rank.get(a.uid, 999999))
				var rb: int = int(order_rank.get(b.uid, 999999))
				cmp = ra - rb
			"level":
				cmp = a.level - b.level
			"hp":
				cmp = a.hp - b.hp
			"atk":
				cmp = a.atk - b.atk
			"species":
				cmp = a.species.naturalnocasecmp_to(b.species)
			"name":
				cmp = a.name.naturalnocasecmp_to(b.name)
			_:
				cmp = a.uid - b.uid
		if cmp == 0:
			cmp = a.uid - b.uid
		return cmp < 0 if sort_asc else cmp > 0
	)
	return out

func get_party_rank(uid: int) -> int:
	return party_order.find(uid)

func is_item_known(item_id: String) -> bool:
	return bool(known_items.get(item_id, false))

func mark_item_known(item_id: String) -> void:
	if GameCatalog.ITEMS.has(item_id):
		known_items[item_id] = true

func get_storage_count(item_id: String) -> int:
	return int(storage.get(item_id, 0))

func grant_item_to_storage(item_id: String, count: int, source: String) -> bool:
	## 限定素材の入手経路ガード（§14）
	if count <= 0 or not GameCatalog.is_source_allowed(item_id, source):
		return false
	storage[item_id] = int(storage.get(item_id, 0)) + count
	return true

func take_item_from_storage(item_id: String, count: int) -> bool:
	var cur: int = int(storage.get(item_id, 0))
	if count <= 0 or cur < count:
		return false
	storage[item_id] = cur - count
	if storage[item_id] <= 0:
		storage.erase(item_id)
	return true

func deposit_carried_items_on_return() -> Array:
	## 帰還時のみ呼び出す。王様および生存同行運搬スライム所持品を既知登録して倉庫へ移す（§18, §19）
	var registered: Array = []
	var carriers: Array = [king]
	for u in get_effective_party():
		carriers.append(u)
	for u in carriers:
		if u == null or not u.alive:
			continue
		while not u.inventory.is_empty():
			var slot: Dictionary = u.pop_item(0, -1)
			var iid: String = String(slot["item_id"])
			var cnt: int = int(slot["count"])
			var was_known: bool = is_item_known(iid)
			mark_item_known(iid)
			storage[iid] = int(storage.get(iid, 0)) + cnt
			if not was_known:
				registered.append(iid)
	return registered

func buy_shop_item(item_id: String, count: int = 1) -> Dictionary:
	if not GameCatalog.SHOP_ITEMS.has(item_id):
		return {"ok": false, "msg": "商店では扱っていないアイテムです"}
	var info: Dictionary = GameCatalog.ITEMS[item_id]
	var cost: int = int(info["price"]) * count
	if gold < cost:
		return {"ok": false, "msg": "ゴールドが足りません（必要 %dG）" % cost}
	var src: String = "SHOP_ONLY" if GameCatalog.is_source_allowed(item_id, "SHOP_ONLY") else "SHOP"
	if not grant_item_to_storage(item_id, count, src):
		return {"ok": false, "msg": "購入経路エラー"}
	gold -= cost
	mark_item_known(item_id)
	return {"ok": true, "msg": "%s x%d を購入しました" % [info["name"], count]}

func complete_quest(quest_id: String) -> Dictionary:
	var q: Dictionary = {}
	for entry in GameCatalog.QUESTS:
		if String(entry["id"]) == quest_id:
			q = entry
			break
	if q.is_empty():
		return {"ok": false, "msg": "クエストが見つかりません"}
	if not bool(q["repeatable"]) and bool(completed_quests.get(quest_id, false)):
		return {"ok": false, "msg": "達成済みのクエストです"}
	var req: Dictionary = q["req"]
	for iid in req.keys():
		if get_storage_count(String(iid)) < int(req[iid]):
			return {"ok": false, "msg": "素材不足: %s (%d/%d)" % [GameCatalog.get_item_name(String(iid)), get_storage_count(String(iid)), int(req[iid])]}
	for iid in req.keys():
		take_item_from_storage(String(iid), int(req[iid]))
	gold += int(q["reward_gold"])
	var r_items: Dictionary = q["reward_items"]
	for ri in r_items.keys():
		var rid := String(ri)
		var src := "QUEST_ONLY" if GameCatalog.is_source_allowed(rid, "QUEST_ONLY") else "QUEST"
		grant_item_to_storage(rid, int(r_items[ri]), src)
		mark_item_known(rid)
	var new_slots: int = int(q["reward_king_slots"])
	if new_slots > king.max_slots:
		king.max_slots = mini(3, new_slots)
	completed_quests[quest_id] = true
	return {"ok": true, "msg": "クエスト「%s」達成！報酬を獲得しました" % q["title"]}

func craft_recipe(recipe_id: String, bonus: bool = false) -> Dictionary:
	var recipe: Dictionary = {}
	for r in GameCatalog.RECIPES:
		if String(r["id"]) == recipe_id:
			recipe = r
			break
	if recipe.is_empty():
		return {"ok": false, "msg": "レシピが存在しません"}
	var min_lv: int = int(recipe.get("min_smithy_level", 1))
	if get_facility_level("smithy") < min_lv:
		return {"ok": false, "msg": "鍛冶合成所Lv%d以上で解放されます" % min_lv}
	var ing: Dictionary = recipe["ingredients"]
	for iid in ing.keys():
		if get_storage_count(String(iid)) < int(ing[iid]):
			return {"ok": false, "msg": "材料不足: %s (%d/%d)" % [GameCatalog.get_item_name(String(iid)), get_storage_count(String(iid)), int(ing[iid])]}
	for iid in ing.keys():
		take_item_from_storage(String(iid), int(ing[iid]))
	var out_item: String = String(recipe["output_item"])
	var out_count: int = int(recipe["output_count"]) + (1 if bonus else 0)
	if not grant_item_to_storage(out_item, out_count, String(recipe["source"])):
		return {"ok": false, "msg": "合成経路エラー"}
	mark_item_known(out_item)
	return {"ok": true, "msg": "合成成功！ %s x%d" % [GameCatalog.get_item_name(out_item), out_count]}

func get_facility_level(fid: String) -> int:
	if not facilities.has(fid):
		return 1
	return int(facilities[fid].get("level", 1))

func get_facility_upgrade_cost(fid: String) -> Dictionary:
	var fmeta: Dictionary = GameCatalog.FACILITIES.get(fid, {})
	if fmeta.is_empty():
		return {}
	var lv: int = get_facility_level(fid)
	var max_lv: int = int(fmeta.get("max_level", 5))
	if lv >= max_lv:
		return {}
	var items_cost: Dictionary = {}
	var base_cost: Dictionary = fmeta.get("base_cost", {})
	for iid in base_cost.keys():
		items_cost[String(iid)] = int(base_cost[iid]) * lv
	return {"gold": int(fmeta.get("base_gold", 60)) * lv, "items": items_cost, "next_level": lv + 1}

func upgrade_facility(fid: String) -> Dictionary:
	var cost: Dictionary = get_facility_upgrade_cost(fid)
	if cost.is_empty():
		return {"ok": false, "msg": "これ以上強化できません"}
	var g_cost: int = int(cost["gold"])
	if gold < g_cost:
		return {"ok": false, "msg": "ゴールド不足（必要 %dG）" % g_cost}
	var ic: Dictionary = cost["items"]
	for iid in ic.keys():
		if get_storage_count(String(iid)) < int(ic[iid]):
			return {"ok": false, "msg": "素材不足: %s (%d/%d)" % [GameCatalog.get_item_name(String(iid)), get_storage_count(String(iid)), int(ic[iid])]}
	gold -= g_cost
	for iid in ic.keys():
		take_item_from_storage(String(iid), int(ic[iid]))
	facilities[fid]["level"] = int(cost["next_level"])
	if fid == "house":
		apply_home_rest_bonuses(true)
	return {"ok": true, "msg": "%sをLv%dへ増築した！" % [GameCatalog.FACILITIES[fid]["name"], int(cost["next_level"])]}

func apply_home_rest_bonuses(full_heal: bool = false) -> void:
	## 民家に居住登録している仲間へ最大HPボーナスを付与（居住と同行は競合しない §3）
	var house_lv: int = get_facility_level("house")
	var capacity: int = 4 + house_lv * 4
	var housed_count: int = 0
	for u in slimes:
		if not u.alive:
			continue
		var desired_bonus: int = 0
		if u.home_facility_id == "house" and housed_count < capacity:
			desired_bonus = house_lv * 5
			housed_count += 1
		var diff: int = desired_bonus - u.home_bonus_hp
		if diff != 0:
			u.home_bonus_hp = desired_bonus
			u.max_hp = maxi(1, u.max_hp + diff)
			u.hp = clampi(u.hp + maxi(0, diff), 1, u.max_hp)
		if full_heal:
			u.hp = u.max_hp
	if full_heal and king != null and king.alive:
		king.hp = king.max_hp

func save_party_preset(slot_key: String) -> void:
	party_presets[slot_key] = party_order.duplicate()

func load_party_preset(slot_key: String) -> Dictionary:
	## 編成プリセット復元（生存個体のみ復元し、配置優先 §3 と座標非瞬間移動 §27 を維持）
	if not party_presets.has(slot_key):
		return {"ok": false, "msg": "プリセット%sは未保存です" % slot_key}
	var saved_uids: Array = party_presets[slot_key]
	var next_order: Array = []
	var seen: Dictionary = {}
	for u in slimes:
		u.in_party = false
	for uid_v in saved_uids:
		var uid: int = int(uid_v)
		if seen.has(uid):
			continue
		var u: GameModels.SlimeUnit = slime_map.get(uid, null)
		if u != null and u.alive:
			u.in_party = true
			next_order.append(uid)
			seen[uid] = true
			if next_order.size() >= GameCatalog.MAX_PARTY_FOLLOW:
				break
	party_order = next_order
	return {"ok": true, "msg": "プリセット%sを読み込みました（%d体 / 自律整列開始）" % [slot_key, next_order.size()]}

func process_facility_production() -> Array:
	## 配置されたスライムが仕事を進めて素材を生産、訓練所ではEXP育成（§2, §3, §24）
	var msgs: Array = []
	for fid in facilities.keys():
		var fmeta: Dictionary = GameCatalog.FACILITIES[fid]
		var flv: int = get_facility_level(fid)
		var workers_list: Array = []
		for u in slimes:
			if u.alive and u.work_facility_id == fid:
				workers_list.append(u)
		if workers_list.is_empty():
			continue
		if fid == "barrack":
			var exp_gain: int = flv * 4
			for wu in workers_list:
				var up: int = wu.add_exp(exp_gain)
				if up > 0:
					msgs.append("訓練所の%sがLv%dに成長した！" % [wu.name, wu.level])
			continue
		var prod_item: String = String(fmeta.get("prod_item", ""))
		if prod_item == "":
			continue
		var fdata: Dictionary = facilities[fid]
		var need: int = maxi(3, 9 - flv)
		fdata["progress"] = int(fdata["progress"]) + workers_list.size()
		if int(fdata["progress"]) >= need:
			fdata["progress"] = 0
			if grant_item_to_storage(prod_item, 1, "PRODUCTION"):
				mark_item_known(prod_item)
				msgs.append("%s(Lv%d)の仲間が%sを生産した！" % [fmeta["name"], flv, GameCatalog.get_item_name(prod_item)])
	return msgs

func to_save_dict() -> Dictionary:
	var s_arr: Array = []
	for u in slimes:
		s_arr.append(u.to_dict())
	return {
		"next_uid": next_uid,
		"king": king.to_dict(),
		"slimes": s_arr,
		"party_order": party_order.duplicate(),
		"storage": storage.duplicate(),
		"gold": gold,
		"known_items": known_items.duplicate(),
		"lifetime_acquired": lifetime_acquired.duplicate(),
		"defeated_fixed_spawns": defeated_fixed_spawns.duplicate(),
		"triggered_events": triggered_events.duplicate(),
		"unlocked_achievements": unlocked_achievements.duplicate(),
		"completed_quests": completed_quests.duplicate(),
		"deepest_dimentia_floor": deepest_dimentia_floor,
		"turn_count": turn_count,
		"total_kills": total_kills,
		"total_recruits": total_recruits,
		"total_expeditions": total_expeditions,
		"facilities": facilities.duplicate(true),
		"group_tactic": group_tactic,
		"party_presets": party_presets.duplicate(true),
		"rng_state": rng_state,
	}

func from_save_dict(d: Dictionary) -> void:
	next_uid = int(d.get("next_uid", 1))
	king = GameModels.SlimeUnit.from_dict(d["king"])
	slimes.clear()
	slime_map.clear()
	for sd in d.get("slimes", []):
		var u := GameModels.SlimeUnit.from_dict(sd)
		slimes.append(u)
		slime_map[u.uid] = u
	party_order = []
	for uid_v in d.get("party_order", []):
		party_order.append(int(uid_v))
	storage = d.get("storage", {}).duplicate()
	gold = int(d.get("gold", 0))
	known_items = d.get("known_items", {}).duplicate()
	lifetime_acquired = d.get("lifetime_acquired", {}).duplicate()
	defeated_fixed_spawns = d.get("defeated_fixed_spawns", {}).duplicate()
	triggered_events = d.get("triggered_events", {}).duplicate()
	unlocked_achievements = d.get("unlocked_achievements", {}).duplicate()
	completed_quests = d.get("completed_quests", {}).duplicate()
	deepest_dimentia_floor = int(d.get("deepest_dimentia_floor", 0))
	turn_count = int(d.get("turn_count", 0))
	total_kills = int(d.get("total_kills", 0))
	total_recruits = int(d.get("total_recruits", 0))
	total_expeditions = int(d.get("total_expeditions", 0))
	facilities = d.get("facilities", {}).duplicate(true)
	group_tactic = String(d.get("group_tactic", "BALANCE"))
	party_presets = d.get("party_presets", {}).duplicate(true)
	rng_state = int(d.get("rng_state", 123456789))

func _get_achievement_metric_value(metric: String) -> int:
	match metric:
		"total_kills": return total_kills
		"total_recruits": return total_recruits
		"total_expeditions": return total_expeditions
		"deepest_dimentia": return deepest_dimentia_floor
		"defeated_fixed_spawns": return defeated_fixed_spawns.size()
		"triggered_events": return triggered_events.size()
		"completed_quests": return completed_quests.size()
	return 0

func check_and_unlock_achievements() -> Array:
	var newly_unlocked: Array = []
	for ach in GameCatalog.ACHIEVEMENTS:
		var aid: String = String(ach["id"])
		if bool(unlocked_achievements.get(aid, false)):
			continue
		var val: int = _get_achievement_metric_value(String(ach["metric"]))
		if val >= int(ach["target"]):
			unlocked_achievements[aid] = true
			newly_unlocked.append(ach)
	return newly_unlocked

func trigger_map_event(ev: Dictionary) -> Dictionary:
	var eid: String = String(ev.get("event_id", ""))
	var is_once: bool = bool(ev.get("once", false))
	var kind: String = String(ev.get("kind", "dialogue"))
	if is_once and eid != "" and bool(triggered_events.get(eid, false)):
		return {"ok": false, "already_done": true, "title": String(ev.get("title", "")), "text": "すでに確認済みだ。", "msg": "ここはすでに調べた。"}
	if eid != "" and is_once:
		triggered_events[eid] = true
	var g: int = int(ev.get("reward_gold", 0))
	var items_dict: Dictionary = ev.get("reward_items", {})
	var rewards: Array = []
	if g > 0:
		gold += g
		rewards.append("%dG" % g)
	for iid in items_dict.keys():
		var cnt: int = int(items_dict[iid])
		if cnt > 0:
			var src_tag: String = "GROUND" if GameCatalog.is_source_allowed(String(iid), "GROUND") else "QUEST"
			grant_item_to_storage(String(iid), cnt, src_tag)
			known_items[String(iid)] = true
			rewards.append("%s x%d" % [GameCatalog.get_item_name(String(iid)), cnt])
	var text_out: String = String(ev.get("text", ""))
	if not rewards.is_empty():
		text_out += "\n\n【獲得】" + " / ".join(rewards)
	var title_out: String = String(ev.get("title", "宝箱" if kind == "chest" else "碑文"))
	return {
		"ok": true,
		"already_done": false,
		"kind": kind,
		"title": title_out,
		"text": text_out,
		"msg": "%sを調べた！" % title_out + ("（" + ", ".join(rewards) + "）" if not rewards.is_empty() else ""),
	}

func save_snapshot_in_memory() -> void:
	last_save_json = JSON.stringify(to_save_dict())

func save_to_disk(path: String = "") -> bool:
	var target: String = path if path != "" else save_path
	save_snapshot_in_memory()
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(last_save_json)
	f.close()
	return true

func load_from_disk(path: String = "") -> bool:
	var target: String = path if path != "" else save_path
	if not FileAccess.file_exists(target):
		return false
	var f := FileAccess.open(target, FileAccess.READ)
	if f == null:
		return false
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	last_save_json = txt
	from_save_dict(parsed)
	return true

func reload_last_save() -> bool:
	## 王様死亡時は前回のセーブからやり直す（§5）
	if last_save_json == "":
		return false
	var parsed = JSON.parse_string(last_save_json)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	from_save_dict(parsed)
	return true
