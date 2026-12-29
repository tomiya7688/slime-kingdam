class_name FixedMapRepository
extends RefCounted
## 固定マップ管理リポジトリ（街・施設・ストーリー重要地点・固定構造ダンジョン）

const BUILTIN_DIR: String = "res://data/fixed_maps/"
const USER_DIR: String = "user://fixed_maps/"

const CATEGORIES: Array = ["town", "facility", "story", "fixed_dungeon"]
const CATEGORY_LABELS: Dictionary = {
	"town": "街・拠点",
	"facility": "施設（内装）",
	"story": "ストーリー重要地点",
	"fixed_dungeon": "固定構造ダンジョン",
}

static func get_category_label(cat: String) -> String:
	return String(CATEGORY_LABELS.get(cat, cat))

static func ensure_user_dir() -> void:
	if not DirAccess.dir_exists_absolute(USER_DIR):
		DirAccess.make_dir_recursive_absolute(USER_DIR)

static func save_floor_to_json(f: GameModels.FloorData, path: String) -> bool:
	if f == null:
		return false
	if path.begins_with("user://"):
		var dir_path := path.get_base_dir()
		if not DirAccess.dir_exists_absolute(dir_path):
			DirAccess.make_dir_recursive_absolute(dir_path)
	var tiles_arr: Array = []
	for i in range(f.tiles.size()):
		tiles_arr.append(int(f.tiles[i]))
	var fac_arr: Array = []
	for pos_key in f.facility_tiles.keys():
		var p: Vector2i = pos_key
		fac_arr.append({"id": String(f.facility_tiles[pos_key]), "pos": [p.x, p.y]})
	var lm_arr: Array = []
	for pos_key in f.landmark_tiles.keys():
		var p2: Vector2i = pos_key
		lm_arr.append({"id": String(f.landmark_tiles[pos_key]), "pos": [p2.x, p2.y]})
	var items_arr: Array = []
	for gi in f.ground_items:
		var ip: Vector2i = gi["pos"]
		items_arr.append({
			"item_id": String(gi["item_id"]),
			"count": int(gi.get("count", 1)),
			"source": String(gi.get("source", "GROUND")),
			"pos": [ip.x, ip.y],
		})
	var spawns_arr: Array = []
	for en in f.enemies:
		spawns_arr.append({
			"spawn_uid": en.spawn_uid if en.spawn_uid != "" else "%s_f%d_%d_%d" % [f.dungeon_id, f.floor_num, en.pos.x, en.pos.y],
			"archetype": en.archetype_id,
			"level": en.level,
			"respawn_mode": en.respawn_mode if en.respawn_mode != "" else "RESPAWN_ON_REENTRY",
			"pos": [en.pos.x, en.pos.y],
		})
	var evs_arr: Array = []
	for ev in f.events:
		var evp: Vector2i = ev["pos"]
		evs_arr.append({
			"event_id": String(ev.get("event_id", "")),
			"pos": [evp.x, evp.y],
			"kind": String(ev.get("kind", "dialogue")),
			"once": bool(ev.get("once", false)),
			"title": String(ev.get("title", "")),
			"text": String(ev.get("text", "")),
			"reward_gold": int(ev.get("reward_gold", 0)),
			"reward_items": ev.get("reward_items", {}).duplicate(),
		})
	var sp: Vector2i = f.spawn_pos if f.spawn_pos.x >= 0 else f.up_stairs
	var payload := {
		"version": 2,
		"map_id": f.dungeon_id,
		"map_name": f.map_name if f.map_name != "" else f.dungeon_id,
		"category": f.map_category if f.map_category != "" else "fixed_dungeon",
		"bgm_id": f.bgm_override,
		"floor_num": f.floor_num,
		"width": f.width,
		"height": f.height,
		"tiles": tiles_arr,
		"spawn_pos": [sp.x, sp.y],
		"up_stairs": [f.up_stairs.x, f.up_stairs.y],
		"down_stairs": [f.down_stairs.x, f.down_stairs.y],
		"facility_tiles": fac_arr,
		"landmark_tiles": lm_arr,
		"fixed_items": items_arr,
		"fixed_spawns": spawns_arr,
		"events": evs_arr,
	}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload, "  ") + "\n")
	file.close()
	return true

static func load_floor_from_json(path: String, state: GameState = null) -> GameModels.FloorData:
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var ver: int = int(parsed.get("version", 0))
	if ver != 1 and ver != 2:
		return null
	var f := GameModels.FloorData.new()
	f.dungeon_id = String(parsed.get("map_id", parsed.get("dungeon_id", "custom")))
	f.map_name = String(parsed.get("map_name", f.dungeon_id))
	f.map_category = String(parsed.get("category", "fixed_dungeon"))
	f.bgm_override = String(parsed.get("bgm_id", ""))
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
	var dn: Array = parsed.get("down_stairs", [-1, -1])
	f.up_stairs = Vector2i(int(up[0]), int(up[1]))
	f.down_stairs = Vector2i(int(dn[0]), int(dn[1]))
	var sp: Array = parsed.get("spawn_pos", [f.up_stairs.x, f.up_stairs.y])
	f.spawn_pos = Vector2i(int(sp[0]), int(sp[1]))
	for fac in parsed.get("facility_tiles", []):
		if typeof(fac) == TYPE_DICTIONARY:
			var fp: Array = fac.get("pos", [0, 0])
			f.facility_tiles[Vector2i(int(fp[0]), int(fp[1]))] = String(fac.get("id", ""))
	for lm in parsed.get("landmark_tiles", []):
		if typeof(lm) == TYPE_DICTIONARY:
			var lp: Array = lm.get("pos", [0, 0])
			f.landmark_tiles[Vector2i(int(lp[0]), int(lp[1]))] = String(lm.get("id", ""))
	for gi in parsed.get("fixed_items", []):
		if typeof(gi) == TYPE_DICTIONARY:
			var iid: String = String(gi.get("item_id", "herb"))
			var src: String = String(gi.get("source", "GROUND"))
			if GameCatalog.is_source_allowed(iid, src):
				var gp: Array = gi.get("pos", [1, 1])
				f.add_ground_item(Vector2i(int(gp[0]), int(gp[1])), iid, int(gi.get("count", 1)), src)
	for sp_raw in parsed.get("fixed_spawns", []):
		if typeof(sp_raw) != TYPE_DICTIONARY:
			continue
		var sp_uid: String = String(sp_raw.get("spawn_uid", ""))
		var mode: String = String(sp_raw.get("respawn_mode", "RESPAWN_ON_REENTRY"))
		if state != null and mode == "FIXED_ONCE" and bool(state.defeated_fixed_spawns.get(sp_uid, false)):
			continue
		var uid: int = state.alloc_uid() if state != null else 0
		var arch: String = String(sp_raw.get("archetype", "green_slime"))
		var lv: int = int(sp_raw.get("level", 1))
		var enemy := GameModels.create_from_archetype(uid, arch, lv, "", true)
		enemy.spawn_uid = sp_uid
		enemy.respawn_mode = mode
		var ep_arr: Array = sp_raw.get("pos", [1, 1])
		enemy.pos = Vector2i(int(ep_arr[0]), int(ep_arr[1]))
		f.enemies.append(enemy)
	for ev_raw in parsed.get("events", []):
		if typeof(ev_raw) != TYPE_DICTIONARY:
			continue
		var ev_pos: Array = ev_raw.get("pos", [1, 1])
		f.events.append({
			"event_id": String(ev_raw.get("event_id", "")),
			"pos": Vector2i(int(ev_pos[0]), int(ev_pos[1])),
			"kind": String(ev_raw.get("kind", "dialogue")),
			"once": bool(ev_raw.get("once", false)),
			"title": String(ev_raw.get("title", "")),
			"text": String(ev_raw.get("text", "")),
			"reward_gold": int(ev_raw.get("reward_gold", 0)),
			"reward_items": ev_raw.get("reward_items", {}).duplicate(),
		})
	return f

static func list_maps() -> Array:
	## BUILTIN_DIR と USER_DIR の固定マップ一覧を返す（同 map_id+floor_num は user 版を優先）
	var by_key: Dictionary = {}
	for base_dir in [BUILTIN_DIR, USER_DIR]:
		var d := DirAccess.open(base_dir)
		if d == null:
			continue
		d.list_dir_begin()
		var fname := d.get_next()
		while fname != "":
			if not d.current_is_dir() and fname.ends_with(".json"):
				var full_path: String = base_dir + fname
				var parsed = JSON.parse_string(FileAccess.get_file_as_string(full_path))
				if typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("version", 0)) in [1, 2]:
					var mid: String = String(parsed.get("map_id", parsed.get("dungeon_id", fname.get_basename())))
					var fnum: int = int(parsed.get("floor_num", 1))
					var key := "%s#%d" % [mid, fnum]
					by_key[key] = {
						"map_id": mid,
						"map_name": String(parsed.get("map_name", mid)),
						"category": String(parsed.get("category", "fixed_dungeon")),
						"bgm_id": String(parsed.get("bgm_id", "")),
						"floor_num": fnum,
						"path": full_path,
						"is_user": base_dir == USER_DIR,
					}
			fname = d.get_next()
		d.list_dir_end()
	var out: Array = by_key.values()
	out.sort_custom(func(a, b):
		var ca: String = String(a["category"])
		var cb: String = String(b["category"])
		if ca != cb:
			return CATEGORIES.find(ca) < CATEGORIES.find(cb)
		if String(a["map_id"]) != String(b["map_id"]):
			return String(a["map_id"]) < String(b["map_id"])
		return int(a["floor_num"]) < int(b["floor_num"])
	)
	return out

static func find_map_for(map_id: String, floor_num: int = 1, state: GameState = null) -> GameModels.FloorData:
	for info in list_maps():
		if String(info["map_id"]) == map_id and int(info["floor_num"]) == floor_num:
			return load_floor_from_json(String(info["path"]), state)
	return null

static func build_user_save_path(map_id: String, floor_num: int = 1) -> String:
	var safe_id: String = map_id.strip_edges().replace(" ", "_").replace("/", "_")
	if safe_id == "":
		safe_id = "custom_fixed_map"
	if floor_num <= 0:
		return USER_DIR + "%s.json" % safe_id
	return USER_DIR + "%s_f%d.json" % [safe_id, floor_num]

static func delete_user_override(map_id: String, floor_num: int = 1) -> bool:
	var path: String = build_user_save_path(map_id, floor_num)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK
