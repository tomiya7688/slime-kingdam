class_name DungeonManager
extends RefCounted
## 固定/ランダム混合マップ生成、階層状態保持、再生成制御、双方向階段、帰還、空間占有グリッド

var state: GameState
var rng := RandomNumberGenerator.new()
var current_dungeon_id: String = "kingdom"
var current_floor_num: int = 0
var current_floor: GameModels.FloorData = null
var visited_floors: Dictionary = {} # floor_num -> FloorData（1回の冒険中の状態保持 §20）
var adventure_seed: int = 424242
var entry_pos: Vector2i = Vector2i(10, 7)
var king_trail: Array = [] # Array of Vector2i（0=現在地）
var unemerged_queue: Array = [] # Array of uid（順次出現待ち §4）
var cached_goal_positions: Array = []
var cached_goal_trail_head: Vector2i = Vector2i(-999, -999)
var cached_goal_count: int = 0
var occ_grid: PackedInt32Array = PackedInt32Array() # 0=空, >0=味方/王uid, <0=-敵uid
var occ_counts: PackedInt32Array = PackedInt32Array()
var max_cached_infinite_floors: int = 10

func _init(game_state: GameState) -> void:
	state = game_state
	rng.seed = state.rng_state
	enter_kingdom()

func is_in_kingdom() -> bool:
	return current_dungeon_id == "kingdom"

func get_current_dungeon() -> Dictionary:
	if is_in_kingdom():
		return {"id": "kingdom", "name": "スライムの王国", "mode": "FIXED", "floors": 0, "is_infinite": false}
	return GameCatalog.get_dungeon_by_id(current_dungeon_id)

func enter_kingdom() -> void:
	current_dungeon_id = "kingdom"
	current_floor_num = 0
	visited_floors.clear()
	current_floor = _build_kingdom_floor()
	state.apply_home_rest_bonuses(true)
	entry_pos = Vector2i(10, 7)
	_place_king_and_queue_party(entry_pos)

func enter_dungeon(dungeon_id: String, seed_override: int = -1, start_floor: int = 1) -> void:
	current_dungeon_id = dungeon_id
	state.total_expeditions += 1
	visited_floors.clear()
	state.apply_home_rest_bonuses(true)
	if seed_override >= 0:
		adventure_seed = seed_override
	else:
		adventure_seed = randi() & 0x7FFFFFFF
		if adventure_seed == 0:
			adventure_seed = 77777
	current_floor_num = maxi(1, start_floor)
	_load_or_generate_floor(current_floor_num, false)

func change_floor(delta: int) -> Dictionary:
	## 双方向階段による移動。階段移動時は即座に隊列順を確定して順次出現キューへ入れる（§4, §19, §27）
	if is_in_kingdom():
		return {"ok": false, "returned": false, "msg": "自国には階段がありません"}
	var d: Dictionary = get_current_dungeon()
	var is_inf: bool = bool(d.get("is_infinite", false))
	var max_f: int = int(d.get("floors", 1))
	if delta < 0 and is_inf:
		return {"ok": false, "returned": false, "msg": "dimentiaでは階段で戻れません。帰還の結晶を使ってください"}
	var target: int = current_floor_num + delta
	if delta < 0 and target < 1:
		var reg: Array = return_to_kingdom()
		return {"ok": true, "returned": true, "registered": reg, "msg": "王国へ帰還しました"}
	if not is_inf and target > max_f:
		var reg2: Array = return_to_kingdom()
		return {"ok": true, "returned": true, "registered": reg2, "msg": "%sを踏破して王国へ帰還しました！" % d["name"]}
	if current_floor != null:
		visited_floors[current_floor_num] = current_floor
	current_floor_num = target
	_load_or_generate_floor(current_floor_num, delta < 0)
	if is_inf and current_floor_num > state.deepest_dimentia_floor:
		state.deepest_dimentia_floor = current_floor_num
	return {"ok": true, "returned": false, "msg": "%s %dFへ移動しました" % [d["name"], current_floor_num]}

func return_to_kingdom() -> Array:
	## 生存同行スライム全員を所持品ごと帰還させ、既知アイテムを登録し、ダンジョン状態を破棄（§18, §19, §20）
	var registered: Array = state.deposit_carried_items_on_return()
	visited_floors.clear()
	enter_kingdom()
	return registered

func _load_or_generate_floor(floor_num: int, from_down_stairs: bool) -> void:
	var d: Dictionary = get_current_dungeon()
	if visited_floors.has(floor_num):
		current_floor = visited_floors[floor_num]
	else:
		current_floor = _generate_dungeon_floor(d, floor_num)
		visited_floors[floor_num] = current_floor
		if bool(d.get("is_infinite", false)) and visited_floors.size() > max_cached_infinite_floors:
			var keys: Array = visited_floors.keys()
			keys.sort()
			while visited_floors.size() > max_cached_infinite_floors:
				var oldest: int = int(keys.pop_front())
				if oldest != floor_num:
					visited_floors.erase(oldest)
	entry_pos = current_floor.down_stairs if (from_down_stairs and current_floor.down_stairs.x >= 0) else current_floor.up_stairs
	if entry_pos.x < 0 or not current_floor.is_walkable(entry_pos):
		entry_pos = _find_first_walkable(current_floor)
	_place_king_and_queue_party(entry_pos)

func _place_king_and_queue_party(spawn: Vector2i) -> void:
	## 王様だけが移動ポイントから最初に出現し、同行スライム全員は順次出現キューへ（§4, §19, §27）
	state.king.pos = spawn
	state.king.emerged = true
	state.king.swapped_this_turn = false
	king_trail.clear()
	king_trail.append(spawn)
	unemerged_queue.clear()
	var party: Array = state.get_effective_party()
	for u in party:
		u.emerged = false
		u.swapped_this_turn = false
		u.pos = spawn
		unemerged_queue.append(u.uid)
	for u in state.slimes:
		if u.alive and not u.can_accompany():
			u.emerged = false
	invalidate_goal_cache()
	rebuild_occ_grid()

func _build_kingdom_floor() -> GameModels.FloorData:
	var fixed_k := FixedMapRepository.find_map_for("kingdom", 0, state)
	if fixed_k != null:
		return fixed_k
	var f := GameModels.FloorData.new()
	f.dungeon_id = "kingdom"
	f.map_name = "スライムの王国"
	f.map_category = "town"
	f.floor_num = 0
	f.width = 20
	f.height = 16
	f.tiles.resize(f.width * f.height)
	f.tiles.fill(0)
	for x in range(f.width):
		f.set_tile(Vector2i(x, 0), 1)
		f.set_tile(Vector2i(x, f.height - 1), 1)
	for y in range(f.height):
		f.set_tile(Vector2i(0, y), 1)
		f.set_tile(Vector2i(f.width - 1, y), 1)
	# 施設タイル配置（固定マップ §15）
	for fid in GameCatalog.FACILITIES.keys():
		var fpos: Vector2i = GameCatalog.FACILITIES[fid]["pos"]
		f.facility_tiles[fpos] = fid
	# 自国ランドマーク（王座・掲示板・倉庫・軍団広場）
	f.landmark_tiles[Vector2i(10, 7)] = "throne"
	f.landmark_tiles[Vector2i(7, 7)] = "board"
	f.landmark_tiles[Vector2i(13, 7)] = "storage"
	f.landmark_tiles[Vector2i(10, 5)] = "plaza"
	# ダンジョン出発ゲート
	f.set_tile(Vector2i(10, 1), 4)
	f.spawn_pos = Vector2i(10, 7)
	f.up_stairs = Vector2i(10, 7)
	f.down_stairs = Vector2i(10, 1)
	return f

func enter_fixed_map(map_id: String, floor_num: int = 1) -> bool:
	## 街・施設・ストーリー重要地点・固定構造ダンジョンをJSONから直接開く
	var fl := FixedMapRepository.find_map_for(map_id, floor_num, state)
	if fl == null:
		return false
	visited_floors.clear()
	current_dungeon_id = fl.dungeon_id
	current_floor_num = fl.floor_num
	current_floor = fl
	var sp: Vector2i = fl.spawn_pos if (fl.spawn_pos.x >= 0 and fl.is_walkable(fl.spawn_pos)) else fl.up_stairs
	if sp.x < 0 or not fl.is_walkable(sp):
		sp = _find_first_walkable(fl)
	entry_pos = sp
	_place_king_and_queue_party(entry_pos)
	return true

func _generate_dungeon_floor(d: Dictionary, floor_num: int) -> GameModels.FloorData:
	var is_fixed: bool = String(d.get("mode", "RANDOM")) == "FIXED"
	var is_inf: bool = bool(d.get("is_infinite", false))
	if is_fixed:
		var from_json := FixedMapRepository.find_map_for(String(d["id"]), floor_num, state)
		if from_json != null:
			return from_json
	var f := GameModels.FloorData.new()
	f.dungeon_id = String(d["id"])
	f.floor_num = floor_num
	f.width = int(d.get("width", 24))
	f.height = int(d.get("height", 18))
	f.tiles.resize(f.width * f.height)
	f.tiles.fill(1)

	var local_rng := RandomNumberGenerator.new()
	local_rng.seed = (adventure_seed * 131 + floor_num * 9973 + String(d["id"]).hash()) & 0x7FFFFFFF

	if is_fixed:
		# 固定レイアウト（部屋＋幅1マス通路を含む §15, §21, §28）
		_carve_rect(f, Rect2i(2, 2, 6, 5))
		_carve_rect(f, Rect2i(12, 2, 6, 5))
		_carve_rect(f, Rect2i(2, 9, 6, 4))
		_carve_rect(f, Rect2i(12, 9, 6, 4))
		_carve_corridor(f, Vector2i(7, 4), Vector2i(12, 4))
		_carve_corridor(f, Vector2i(7, 11), Vector2i(12, 11))
		_carve_corridor(f, Vector2i(5, 6), Vector2i(5, 9))
		_carve_corridor(f, Vector2i(15, 6), Vector2i(15, 9))
		f.up_stairs = Vector2i(3, 3)
		f.set_tile(f.up_stairs, 3)
		if floor_num < int(d["floors"]):
			f.down_stairs = Vector2i(16, 11)
			f.set_tile(f.down_stairs, 2)
		# 固定出現・再出現モンスターの混在配置（§21）
		var fixed_map: Dictionary = d.get("fixed_spawns", {})
		var spawns: Array = fixed_map.get(floor_num, [])
		for sp in spawns:
			var sp_uid: String = String(sp["spawn_uid"])
			var mode: String = String(sp["respawn_mode"])
			if mode == "FIXED_ONCE" and bool(state.defeated_fixed_spawns.get(sp_uid, false)):
				continue
			var enemy := GameModels.create_from_archetype(state.alloc_uid(), String(sp["archetype"]), int(sp["level"]), "", true)
			enemy.spawn_uid = sp_uid
			enemy.respawn_mode = mode
			var ep: Vector2i = sp["pos"]
			if not f.is_walkable(ep):
				ep = _find_first_walkable(f)
			enemy.pos = ep
			f.enemies.append(enemy)
		# 固定ダンジョン内の床落ち素材
		var f_items: Array = d.get("items", ["herb"])
		for i in range(3):
			var p := _pick_walkable_tile(f, local_rng, f.up_stairs)
			var iid: String = String(f_items[i % f_items.size()])
			if GameCatalog.is_source_allowed(iid, "GROUND"):
				f.add_ground_item(p, iid, 1, "GROUND")
		return f

	# 多様なランダム生成スタイル（ROOMS / CAVERN / MAZE / ARENA / CROSS）で毎回違った構造にする
	var style: String = choose_gen_style(d, floor_num, local_rng)
	var rooms: Array = _carve_floor_by_style(f, style, local_rng)

	var first_center: Vector2i = rooms[0].get_center()
	var last_center: Vector2i = rooms[rooms.size() - 1].get_center()
	if first_center == last_center and f.width > 6:
		last_center = Vector2i(f.width - 3, f.height - 3)
	if not f.is_walkable(first_center):
		first_center = _find_first_walkable(f)
	if not f.is_walkable(last_center) or last_center == first_center:
		last_center = _pick_walkable_tile(f, local_rng, first_center)
	f.up_stairs = first_center
	if not is_inf:
		f.set_tile(f.up_stairs, 3) # dimentiaは帰還アイテム前提で上り階段なし（§23）
	if (is_inf or floor_num < int(d["floors"])) and last_center.x >= 0:
		f.down_stairs = last_center
		f.set_tile(f.down_stairs, 2)

	# 敵出現（階層別レベル、dimentiaは floor/2 §12, §23）
	var pool: Array = d.get("pool", ["green_slime"])
	var enemy_cnt: int = int(d.get("enemy_count", 6))
	var elv: int = GameCatalog.calc_enemy_level(d, floor_num)
	var used_pos: Dictionary = {f.up_stairs: true}
	for _i in range(enemy_cnt):
		var arch: String = String(pool[local_rng.randi_range(0, pool.size() - 1)])
		var ep := _pick_walkable_tile(f, local_rng, f.up_stairs, used_pos)
		if ep.x < 0:
			break
		used_pos[ep] = true
		var enemy := GameModels.create_from_archetype(state.alloc_uid(), arch, elv, "", true)
		enemy.pos = ep
		f.enemies.append(enemy)

	# 床落ち素材（限定素材は絶対に配置しない §14）
	var items: Array = d.get("items", ["herb"])
	for _j in range(5):
		var iid: String = String(items[local_rng.randi_range(0, items.size() - 1)])
		if not GameCatalog.is_source_allowed(iid, "GROUND"):
			continue
		var ip := _pick_walkable_tile(f, local_rng, f.up_stairs)
		if ip.x >= 0:
			var cnt: int = 1
			if GameCatalog.get_item_max_stack(iid) >= 5 and local_rng.randf() < 0.4:
				cnt = 2
			f.add_ground_item(ip, iid, cnt, "GROUND")
	return f

const GEN_STYLES: Array = ["ROOMS", "CAVERN", "MAZE", "ARENA", "CROSS"]

static func choose_gen_style(d: Dictionary, floor_num: int, local_rng: RandomNumberGenerator) -> String:
	var explicit: String = String(d.get("gen_style", ""))
	if GEN_STYLES.has(explicit):
		return explicit
	var did: String = String(d.get("id", ""))
	if bool(d.get("is_infinite", false)):
		return String(GEN_STYLES[(floor_num - 1) % GEN_STYLES.size()])
	if did in ["mine_dungeon", "ice_cave", "volcano", "rust_quarry", "amber_tunnel"]:
		return "CAVERN"
	if did in ["night_citadel", "ancient_ruin", "star_well", "abyss_rift"]:
		return "MAZE"
	if did in ["swarm_valley", "metal_canyon", "dragon_nest", "crown_sanctum"]:
		return "ARENA"
	if did in ["forest", "fog_marsh", "frost_spire", "mushroom_wood"]:
		return "CROSS"
	# 序盤やその他ランダムダンジョンも階層×シードで変化をつける
	return String(GEN_STYLES[local_rng.randi_range(0, GEN_STYLES.size() - 1)])

func preview_floor_with_style(style: String, w: int = 20, h: int = 14, seed_val: int = 1234) -> GameModels.FloorData:
	var f := GameModels.FloorData.new()
	f.dungeon_id = "preview_%s" % style.to_lower()
	f.floor_num = 1
	f.width = w
	f.height = h
	f.tiles.resize(w * h)
	f.tiles.fill(1)
	var lr := RandomNumberGenerator.new()
	lr.seed = seed_val
	var rooms := _carve_floor_by_style(f, style, lr)
	f.up_stairs = rooms[0].get_center()
	f.down_stairs = rooms[rooms.size() - 1].get_center()
	if f.up_stairs == f.down_stairs:
		f.down_stairs = _pick_walkable_tile(f, lr, f.up_stairs)
	f.set_tile(f.up_stairs, 3)
	if f.down_stairs.x >= 0:
		f.set_tile(f.down_stairs, 2)
	return f

func _carve_floor_by_style(f: GameModels.FloorData, style: String, local_rng: RandomNumberGenerator) -> Array:
	var rooms: Array = []
	match style:
		"CAVERN":
			# セルオートマトン風オーガニック洞窟
			for y in range(2, f.height - 2):
				for x in range(2, f.width - 2):
					f.set_tile(Vector2i(x, y), 0 if local_rng.randf() < 0.56 else 1)
			for _pass in range(2):
				var next_tiles := f.tiles.duplicate()
				for y in range(1, f.height - 1):
					for x in range(1, f.width - 1):
						var wall_cnt: int = 0
						for dy in range(-1, 2):
							for dx in range(-1, 2):
								if f.get_tile(Vector2i(x + dx, y + dy)) == 1:
									wall_cnt += 1
						next_tiles[f.idx(Vector2i(x, y))] = 1 if wall_cnt >= 5 else 0
				f.tiles = next_tiles
			# 確実な連結確保のため2室＋曲線通路を保証
			var r1 := Rect2i(2, 2, 4, 4)
			var r2 := Rect2i(maxi(2, f.width - 6), maxi(2, f.height - 6), 4, 4)
			_carve_rect(f, r1)
			_carve_rect(f, r2)
			_carve_corridor(f, r1.get_center(), r2.get_center())
			rooms.append(r1)
			rooms.append(r2)
		"MAZE":
			# 狭い回廊・迷宮型（位置交換や通路戦が活きる §28）
			var grid_pts: Array = []
			for gy in range(2, f.height - 2, 4):
				for gx in range(2, f.width - 2, 5):
					var rm := Rect2i(gx, gy, mini(3, f.width - gx - 1), mini(2, f.height - gy - 1))
					_carve_rect(f, rm)
					grid_pts.append(rm)
			if grid_pts.is_empty():
				var fb := Rect2i(2, 2, f.width - 4, f.height - 4)
				_carve_rect(f, fb)
				grid_pts.append(fb)
			for i in range(1, grid_pts.size()):
				var prev_idx: int = maxi(0, i - (1 if local_rng.randf() < 0.7 else 2))
				_carve_corridor(f, grid_pts[prev_idx].get_center(), grid_pts[i].get_center())
			rooms = grid_pts
		"ARENA":
			# 大広間＋戦略的石柱（大群戦・範囲技向け §11）
			var hall := Rect2i(2, 2, f.width - 4, f.height - 4)
			_carve_rect(f, hall)
			for py in range(4, f.height - 4, 4):
				for px in range(5, f.width - 5, 5):
					if local_rng.randf() < 0.75:
						f.set_tile(Vector2i(px, py), 1)
			rooms.append(Rect2i(2, 2, 3, 3))
			rooms.append(Rect2i(maxi(2, f.width - 5), maxi(2, f.height - 5), 3, 3))
		"CROSS":
			# 中央ハブ部屋＋十字分岐4翼
			var cx: int = int(f.width / 2)
			var cy: int = int(f.height / 2)
			var hub := Rect2i(maxi(2, cx - 3), maxi(2, cy - 2), 6, 4)
			var north := Rect2i(maxi(2, cx - 2), 1, 4, 3)
			var south := Rect2i(maxi(2, cx - 2), maxi(1, f.height - 4), 4, 3)
			var west := Rect2i(1, maxi(2, cy - 2), 4, 4)
			var east := Rect2i(maxi(1, f.width - 5), maxi(2, cy - 2), 4, 4)
			for r in [hub, north, south, west, east]:
				_carve_rect(f, r)
				_carve_corridor(f, hub.get_center(), r.get_center())
			rooms = [west, east, north, south, hub]
		_:
			# ROOMS: 部屋数・サイズをランダム化したクラシック複数部屋
			var room_target: int = local_rng.randi_range(4, 7)
			for _attempt in range(32):
				if rooms.size() >= room_target:
					break
				var rw: int = local_rng.randi_range(4, 7)
				var rh: int = local_rng.randi_range(4, 6)
				var rx: int = local_rng.randi_range(1, maxi(1, f.width - rw - 2))
				var ry: int = local_rng.randi_range(1, maxi(1, f.height - rh - 2))
				var rect := Rect2i(rx, ry, rw, rh)
				var overlap: bool = false
				for other in rooms:
					if rect.grow(1).intersects(other):
						overlap = true
						break
				if not overlap:
					_carve_rect(f, rect)
					rooms.append(rect)
			if rooms.is_empty():
				var fallback := Rect2i(2, 2, f.width - 4, f.height - 4)
				_carve_rect(f, fallback)
				rooms.append(fallback)
			for i in range(1, rooms.size()):
				var prev_c: Vector2i = rooms[i - 1].get_center()
				var cur_c: Vector2i = rooms[i].get_center()
				_carve_corridor(f, prev_c, cur_c)
	return rooms

func _carve_rect(f: GameModels.FloorData, rect: Rect2i) -> void:
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			f.set_tile(Vector2i(x, y), 0)

func _carve_corridor(f: GameModels.FloorData, a: Vector2i, b: Vector2i) -> void:
	var x: int = a.x
	var step_x: int = 1 if b.x >= a.x else -1
	while x != b.x:
		f.set_tile(Vector2i(x, a.y), 0)
		x += step_x
	f.set_tile(Vector2i(b.x, a.y), 0)
	var y: int = a.y
	var step_y: int = 1 if b.y >= a.y else -1
	while y != b.y:
		f.set_tile(Vector2i(b.x, y), 0)
		y += step_y
	f.set_tile(b, 0)

func _find_first_walkable(f: GameModels.FloorData) -> Vector2i:
	for y in range(f.height):
		for x in range(f.width):
			var p := Vector2i(x, y)
			if f.is_walkable(p):
				return p
	return Vector2i(1, 1)

func _pick_walkable_tile(f: GameModels.FloorData, local_rng: RandomNumberGenerator, avoid: Vector2i, used: Dictionary = {}) -> Vector2i:
	for _t in range(120):
		var p := Vector2i(local_rng.randi_range(1, f.width - 2), local_rng.randi_range(1, f.height - 2))
		if f.is_walkable(p) and p != avoid and not used.has(p):
			return p
	for y in range(f.height):
		for x in range(f.width):
			var p := Vector2i(x, y)
			if f.is_walkable(p) and p != avoid and not used.has(p):
				return p
	return Vector2i(-1, -1)

func record_king_step(new_pos: Vector2i) -> void:
	king_trail.erase(new_pos)
	king_trail.push_front(new_pos)
	if king_trail.size() > 64:
		king_trail.resize(64)
	invalidate_goal_cache()

func invalidate_goal_cache() -> void:
	cached_goal_count = 0

func get_goal_positions(needed_count: int) -> Array:
	## 隊列順位 rank=0..needed_count-1 の目標座標を移動履歴＋BFS展開で算出（§4, §27）
	var head: Vector2i = state.king.pos
	if cached_goal_trail_head == head and cached_goal_count >= needed_count and cached_goal_positions.size() >= needed_count:
		return cached_goal_positions
	var goals: Array = []
	var seen: Dictionary = {head: true}
	for p in king_trail:
		if p != head and current_floor.is_walkable(p) and not seen.has(p):
			goals.append(p)
			seen[p] = true
			if goals.size() >= needed_count:
				break
	if goals.size() < needed_count:
		var bfs_queue: Array = []
		if goals.is_empty():
			bfs_queue.append(head)
		else:
			for g in goals:
				bfs_queue.append(g)
		var q_idx: int = 0
		var dirs: Array = [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
		while q_idx < bfs_queue.size() and goals.size() < needed_count:
			var cur: Vector2i = bfs_queue[q_idx]
			q_idx += 1
			for dv in dirs:
				var np: Vector2i = cur + dv
				if not seen.has(np) and current_floor.is_walkable(np):
					seen[np] = true
					goals.append(np)
					bfs_queue.append(np)
					if goals.size() >= needed_count:
						break
	while goals.size() < needed_count:
		goals.append(head) # 全マス満杯の過密時フォールバック（§4）
	cached_goal_positions = goals
	cached_goal_trail_head = head
	cached_goal_count = needed_count
	return goals

func rebuild_occ_grid() -> void:
	if current_floor == null:
		return
	var sz: int = current_floor.width * current_floor.height
	if occ_grid.size() != sz:
		occ_grid.resize(sz)
		occ_counts.resize(sz)
	occ_grid.fill(0)
	occ_counts.fill(0)
	if state.king != null and state.king.alive:
		_set_occ(state.king.pos, state.king.uid)
	for u in state.slimes:
		if u.alive and u.emerged and u.can_accompany():
			_set_occ(u.pos, u.uid)
	for e in current_floor.enemies:
		if e.alive:
			_set_occ(e.pos, -e.uid)

func _set_occ(p: Vector2i, id_val: int) -> void:
	if not current_floor.in_bounds(p):
		return
	var i: int = current_floor.idx(p)
	if occ_grid[i] == 0:
		occ_grid[i] = id_val
	occ_counts[i] += 1

func get_occ(p: Vector2i) -> int:
	if not current_floor.in_bounds(p):
		return 0
	return occ_grid[current_floor.idx(p)]

func is_tile_empty(p: Vector2i) -> bool:
	return current_floor.is_walkable(p) and get_occ(p) == 0

func has_any_empty_walkable_tile() -> bool:
	var sz: int = current_floor.width * current_floor.height
	for i in range(sz):
		if int(current_floor.tiles[i]) != 1 and occ_counts[i] == 0:
			return true
	return false

func find_nearest_empty_tile(origin: Vector2i) -> Vector2i:
	if is_tile_empty(origin):
		return origin
	var visited: Dictionary = {origin: true}
	var queue: Array = [origin]
	var qi: int = 0
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	while qi < queue.size():
		var cur: Vector2i = queue[qi]
		qi += 1
		for dv in dirs:
			var np: Vector2i = cur + dv
			if visited.has(np) or not current_floor.is_walkable(np):
				continue
			visited[np] = true
			if is_tile_empty(np):
				return np
			queue.append(np)
	return Vector2i(-1, -1)

func update_occ_move(old_p: Vector2i, new_p: Vector2i, id_val: int) -> void:
	if old_p == new_p:
		return
	if current_floor.in_bounds(old_p):
		var oi: int = current_floor.idx(old_p)
		occ_counts[oi] = maxi(0, occ_counts[oi] - 1)
		if occ_counts[oi] == 0:
			occ_grid[oi] = 0
		elif occ_grid[oi] == id_val:
			occ_grid[oi] = _scan_occupant(old_p, id_val)
	if current_floor.in_bounds(new_p):
		var ni: int = current_floor.idx(new_p)
		if occ_grid[ni] == 0:
			occ_grid[ni] = id_val
		occ_counts[ni] += 1

func _scan_occupant(p: Vector2i, exclude_id: int) -> int:
	if state.king.alive and state.king.pos == p and state.king.uid != exclude_id:
		return state.king.uid
	for u in state.slimes:
		if u.alive and u.emerged and u.can_accompany() and u.pos == p and u.uid != exclude_id:
			return u.uid
	for e in current_floor.enemies:
		if e.alive and e.pos == p and -e.uid != exclude_id:
			return -e.uid
	return 0

func get_enemy_by_uid(e_uid: int) -> GameModels.SlimeUnit:
	for e in current_floor.enemies:
		if e.uid == e_uid and e.alive:
			return e
	return null

func get_enemy_at(p: Vector2i) -> GameModels.SlimeUnit:
	for e in current_floor.enemies:
		if e.alive and e.pos == p:
			return e
	return null

func get_ally_at(p: Vector2i) -> GameModels.SlimeUnit:
	for u in state.slimes:
		if u.alive and u.emerged and u.can_accompany() and u.pos == p:
			return u
	return null

func set_custom_floor_for_test(floor_data: GameModels.FloorData, spawn: Vector2i) -> void:
	current_dungeon_id = floor_data.dungeon_id
	current_floor_num = floor_data.floor_num
	current_floor = floor_data
	visited_floors[floor_num_key(floor_data.floor_num)] = floor_data
	entry_pos = spawn
	_place_king_and_queue_party(spawn)

func floor_num_key(n: int) -> int:
	return n
