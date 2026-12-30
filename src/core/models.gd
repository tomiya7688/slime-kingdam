class_name GameModels
extends RefCounted
## ゲーム内データモデル（スライム個体、敵、床落ちアイテム、マップ階層状態）

class SlimeUnit:
	var uid: int = 0
	var name: String = ""
	var archetype_id: String = "green_slime"
	var species: String = "normal"
	var color: String = "green"
	var is_king: bool = false
	var is_slime: bool = true
	var can_carry: bool = false
	var limit_type: String = "UNLIMITED"
	var level: int = 1
	var exp: int = 0
	var max_hp: int = 20
	var hp: int = 20
	var atk: int = 6
	var def: int = 3
	var debuff_turns: int = 0
	var buff_turns: int = 0
	var skill_cooldowns: Dictionary = {} # skill_id -> remaining turns
	var alive: bool = true
	var home_facility_id: String = ""
	var home_bonus_hp: int = 0
	var work_facility_id: String = ""
	var in_party: bool = false
	var inventory: Array = [] # Array of {"item_id": String, "count": int}
	var max_slots: int = 0
	var pos: Vector2i = Vector2i.ZERO
	var facing: String = "front" # front / back / left / right
	var emerged: bool = true
	var swapped_this_turn: bool = false
	var spawn_uid: String = ""
	var respawn_mode: String = ""
	var exp_reward: int = 8
	var gold_reward: int = 5
	var recruit_rate: float = 0.0
	var drops: Array = []
	var special_drop: Dictionary = {}

	static func dir_to_facing(dir: Vector2i, fallback: String = "front") -> String:
		if dir == Vector2i.ZERO:
			return fallback
		if absi(dir.x) > 0 and absi(dir.x) >= absi(dir.y):
			return "right" if dir.x > 0 else "left"
		return "back" if dir.y < 0 else "front"

	func can_accompany() -> bool:
		## 配置と同行が競合する場合は配置を優先する（§3）。民家居住は同行を阻害しない。
		return alive and in_party and work_facility_id == ""

	func get_effective_atk() -> int:
		var mult: float = 1.0
		if debuff_turns > 0:
			mult *= 0.75
		if buff_turns > 0:
			mult *= 1.30
		return maxi(1, int(round(atk * mult)))

	func get_effective_def() -> int:
		var mult: float = 1.0
		if debuff_turns > 0:
			mult *= 0.75
		if buff_turns > 0:
			mult *= 1.20
		return maxi(0, int(round(def * mult)))

	func get_exp_to_next() -> int:
		return 15 + level * 12

	func add_exp(amount: int) -> int:
		## 味方（王様含む）のレベル上限はLv99（§24）
		if amount <= 0 or level >= GameCatalog.MAX_ALLY_LEVEL:
			return 0
		var gained: int = 0
		exp += amount
		while level < GameCatalog.MAX_ALLY_LEVEL and exp >= get_exp_to_next():
			exp -= get_exp_to_next()
			level += 1
			gained += 1
			var hp_up: int = 5 if not is_king else 8
			max_hp += hp_up
			hp = mini(max_hp, hp + hp_up)
			atk += 2 if species in ["warrior", "mage", "royal_guard", "prism", "king"] else 1
			def += 2 if species in ["metal", "royal_guard", "carrier"] else 1
		if level >= GameCatalog.MAX_ALLY_LEVEL:
			exp = 0
		return gained

	func get_role_label() -> String:
		if is_king:
			return "王様"
		if can_carry:
			return "運搬"
		if species == "healer":
			return "回復"
		return "戦闘"

	func get_skills() -> Array:
		return GameCatalog.get_skills_for(species, color, level)

	func total_item_count() -> int:
		var total: int = 0
		for slot in inventory:
			total += int(slot["count"])
		return total

	func has_items() -> bool:
		return not inventory.is_empty()

	func can_accept_item(item_id: String, count: int = 1) -> bool:
		if max_slots <= 0 or count <= 0:
			return false
		var cap: int = GameCatalog.get_item_max_stack(item_id)
		var free_capacity: int = 0
		for slot in inventory:
			if String(slot["item_id"]) == item_id:
				free_capacity += maxi(0, cap - int(slot["count"]))
		var empty_slots: int = maxi(0, max_slots - inventory.size())
		free_capacity += empty_slots * cap
		return free_capacity >= count

	func add_item(item_id: String, count: int = 1) -> int:
		## 枠とスタック上限の範囲内で追加し、実際に入った個数を返す（§16, §17）
		if max_slots <= 0 or count <= 0:
			return 0
		var cap: int = GameCatalog.get_item_max_stack(item_id)
		var left: int = count
		for slot in inventory:
			if left <= 0:
				break
			if String(slot["item_id"]) == item_id:
				var cur: int = int(slot["count"])
				if cur < cap:
					var put: int = mini(left, cap - cur)
					slot["count"] = cur + put
					left -= put
		while left > 0 and inventory.size() < max_slots:
			var put2: int = mini(left, cap)
			inventory.append({"item_id": item_id, "count": put2})
			left -= put2
		return count - left

	func pop_item(slot_idx: int = 0, count: int = -1) -> Dictionary:
		if slot_idx < 0 or slot_idx >= inventory.size():
			return {}
		var slot: Dictionary = inventory[slot_idx]
		var cur: int = int(slot["count"])
		var take: int = cur if count <= 0 else mini(cur, count)
		var out_id: String = String(slot["item_id"])
		if take >= cur:
			inventory.remove_at(slot_idx)
		else:
			slot["count"] = cur - take
		return {"item_id": out_id, "count": take}

	func find_item_slot(item_id: String) -> int:
		for i in range(inventory.size()):
			if String(inventory[i]["item_id"]) == item_id:
				return i
		return -1

	func to_dict() -> Dictionary:
		var inv_copy: Array = []
		for slot in inventory:
			inv_copy.append({"item_id": String(slot["item_id"]), "count": int(slot["count"])})
		return {
			"uid": uid,
			"name": name,
			"archetype_id": archetype_id,
			"species": species,
			"color": color,
			"is_king": is_king,
			"is_slime": is_slime,
			"can_carry": can_carry,
			"limit_type": limit_type,
			"level": level,
			"exp": exp,
			"max_hp": max_hp,
			"hp": hp,
			"atk": atk,
			"def": def,
			"debuff_turns": debuff_turns,
			"buff_turns": buff_turns,
			"skill_cooldowns": skill_cooldowns.duplicate(),
			"alive": alive,
			"home_facility_id": home_facility_id,
			"home_bonus_hp": home_bonus_hp,
			"work_facility_id": work_facility_id,
			"in_party": in_party,
			"inventory": inv_copy,
			"max_slots": max_slots,
			"pos": [pos.x, pos.y],
			"facing": facing,
			"emerged": emerged,
		}

	static func from_dict(d: Dictionary) -> SlimeUnit:
		var u := SlimeUnit.new()
		u.uid = int(d.get("uid", 0))
		u.name = String(d.get("name", "スライム"))
		u.archetype_id = String(d.get("archetype_id", "green_slime"))
		u.species = String(d.get("species", "normal"))
		u.color = String(d.get("color", "green"))
		u.is_king = bool(d.get("is_king", false))
		u.is_slime = bool(d.get("is_slime", true))
		u.can_carry = bool(d.get("can_carry", false))
		u.limit_type = String(d.get("limit_type", "UNLIMITED"))
		u.level = int(d.get("level", 1))
		u.exp = int(d.get("exp", 0))
		u.max_hp = int(d.get("max_hp", 20))
		u.hp = int(d.get("hp", 20))
		u.atk = int(d.get("atk", 6))
		u.def = int(d.get("def", 3))
		u.debuff_turns = int(d.get("debuff_turns", 0))
		u.buff_turns = int(d.get("buff_turns", 0))
		u.skill_cooldowns = d.get("skill_cooldowns", {}).duplicate()
		u.alive = bool(d.get("alive", true))
		u.home_facility_id = String(d.get("home_facility_id", ""))
		u.home_bonus_hp = int(d.get("home_bonus_hp", 0))
		u.work_facility_id = String(d.get("work_facility_id", ""))
		u.in_party = bool(d.get("in_party", false))
		u.max_slots = int(d.get("max_slots", 1 if (u.is_king or u.can_carry) else 0))
		u.inventory = []
		for slot in d.get("inventory", []):
			u.inventory.append({"item_id": String(slot["item_id"]), "count": int(slot["count"])})
		var p: Array = d.get("pos", [0, 0])
		u.pos = Vector2i(int(p[0]), int(p[1]))
		u.facing = String(d.get("facing", "front"))
		u.emerged = bool(d.get("emerged", true))
		return u

static func create_king(uid: int = 1) -> SlimeUnit:
	var k := SlimeUnit.new()
	k.uid = uid
	k.name = "スライム王"
	k.archetype_id = "king_slime"
	k.species = "king"
	k.color = "blue"
	k.is_king = true
	k.is_slime = true
	k.can_carry = true
	k.limit_type = "UNIQUE"
	k.level = 1
	k.max_hp = 60
	k.hp = 60
	k.atk = 12
	k.def = 6
	k.max_slots = 1 # 初期所持上限は1個（§16）
	k.in_party = true
	return k

static func create_from_archetype(uid: int, archetype_id: String, level: int, custom_name: String = "", for_enemy: bool = false) -> SlimeUnit:
	var info: Dictionary = GameCatalog.MONSTERS.get(archetype_id, GameCatalog.MONSTERS["green_slime"])
	var lv: int = maxi(1, level) if for_enemy else clampi(level, 1, GameCatalog.MAX_ALLY_LEVEL)
	var u := SlimeUnit.new()
	u.uid = uid
	u.archetype_id = archetype_id
	u.name = custom_name if custom_name != "" else String(info["name"])
	u.species = String(info["species"])
	u.color = String(info["color"])
	u.is_slime = bool(info["is_slime"])
	u.can_carry = bool(info["can_carry"])
	u.limit_type = String(info["limit_type"])
	u.level = lv
	# 無限に仲間を増やせる前提で、敵側を手応えあるバランスに強化（§11の数の優位は維持）
	if for_enemy:
		u.max_hp = int(round((int(info["base_hp"]) + (lv - 1) * 9) * 1.35))
		u.atk = int(round((int(info["base_atk"]) + (lv - 1) * 3) * 1.25))
		u.def = int(round((int(info["base_def"]) + (lv - 1) * 1.1) * 1.15))
	else:
		u.max_hp = int(info["base_hp"]) + (lv - 1) * 5
		u.atk = int(info["base_atk"]) + (lv - 1) * 2
		u.def = int(info["base_def"]) + (lv - 1) * 1
	u.hp = u.max_hp
	u.max_slots = 1 if (not for_enemy and u.can_carry) else 0
	u.exp_reward = int(info["exp"]) + (lv - 1) * 6
	u.gold_reward = int(info["gold"]) + (lv - 1) * 3
	u.recruit_rate = float(info["recruit_rate"])
	u.drops = info.get("drops", []).duplicate()
	u.special_drop = info.get("special_drop", {}).duplicate()
	return u

class FloorData:
	var dungeon_id: String = "kingdom"
	var floor_num: int = 0
	var width: int = 20
	var height: int = 16
	var map_category: String = "" # "" | "town" | "facility" | "story" | "fixed_dungeon"
	var map_name: String = ""
	var bgm_override: String = ""
	var spawn_pos: Vector2i = Vector2i(-1, -1)
	## tiles: 0=床, 1=壁, 2=下り階段, 3=上り階段/帰還, 4=ダンジョン入口(王国)
	var tiles: PackedByteArray = PackedByteArray()
	var up_stairs: Vector2i = Vector2i(-1, -1)
	var down_stairs: Vector2i = Vector2i(-1, -1)
	var enemies: Array = [] # Array of SlimeUnit
	var ground_items: Array = [] # Array of {"pos": Vector2i, "item_id": String, "count": int, "source": String}
	var facility_tiles: Dictionary = {} # Vector2i -> facility_id
	var landmark_tiles: Dictionary = {} # Vector2i -> landmark_id (throne/board/storage/plaza)
	var events: Array = [] # Array of {"event_id", "pos": Vector2i, "kind": "dialogue"|"chest", "once": bool, "title", "text", "reward_gold", "reward_items"}

	func find_event_near(p: Vector2i, max_dist: int = 1) -> Dictionary:
		for ev in events:
			var ep: Vector2i = ev["pos"]
			if maxi(absi(ep.x - p.x), absi(ep.y - p.y)) <= max_dist:
				return ev
		return {}

	func in_bounds(p: Vector2i) -> bool:
		return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height

	func idx(p: Vector2i) -> int:
		return p.y * width + p.x

	func get_tile(p: Vector2i) -> int:
		if not in_bounds(p):
			return 1
		return int(tiles[idx(p)])

	func set_tile(p: Vector2i, val: int) -> void:
		if in_bounds(p):
			tiles[idx(p)] = val

	func is_walkable(p: Vector2i) -> bool:
		return in_bounds(p) and int(tiles[idx(p)]) != 1

	func find_ground_item_idx(p: Vector2i) -> int:
		for i in range(ground_items.size()):
			if ground_items[i]["pos"] == p:
				return i
		return -1

	func add_ground_item(p: Vector2i, item_id: String, count: int, source: String = "DROP") -> void:
		var cap: int = GameCatalog.get_item_max_stack(item_id)
		var existing: int = find_ground_item_idx(p)
		if existing != -1 and String(ground_items[existing]["item_id"]) == item_id:
			var cur: int = int(ground_items[existing]["count"])
			if cur + count <= cap:
				ground_items[existing]["count"] = cur + count
				return
		ground_items.append({"pos": p, "item_id": item_id, "count": count, "source": source})
