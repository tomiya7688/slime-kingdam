class_name MapRenderer
extends Node2D
## 単一_draw()による高速タイル＆軍団描画（dot_editor 6方向ドット絵・視覚座標補間・フローティング数値・投擲軌跡・自動停止対応 §10）

signal danger_auto_paused(message: String)

var state: GameState
var dungeon: DungeonManager
var sprites: DotSpriteRegistry
var tile_size: float = 34.0
var view_size: Vector2 = Vector2(900, 560)
var playback_speed: String = "NORMAL" # NORMAL / FAST / SKIP
var view_angle_mode: String = "RPG" # RPG(前後左右) / TOP(上俯瞰) / BOTTOM(下仰視)
var auto_pause_on_danger: bool = true
var flash_positions: Dictionary = {} # Vector2i -> float timer
var pending_events: Array = []
var event_timer: float = 0.0
var anim_hint: String = ""

# 視覚補間ステート（TurnEngineとは完全分離し、再生速度で結果が変わらない §10）
var has_visual_snapshot: bool = false
var visual_pos: Dictionary = {} # uid -> Vector2
var visual_facing: Dictionary = {} # uid -> String
var visual_emerged: Dictionary = {} # uid -> bool
var visual_alive: Dictionary = {} # uid -> bool
var visual_enemy_pos: Dictionary = {} # enemy_uid -> Vector2
var visual_enemy_facing: Dictionary = {} # enemy_uid -> String
var visual_enemy_alive: Dictionary = {} # enemy_uid -> bool
var popups: Array = [] # {"pos": Vector2, "text": String, "color": Color, "life": float}
var skill_effects: Array = [] # {"fx": String, "from": Vector2, "to": Vector2, "radius": float, "life": float, "max_life": float}
var throw_fx: Dictionary = {} # {"from": Vector2, "to": Vector2, "color": Color, "item_id": String, "life": float}
var poyo_enabled: bool = true
var poyo_time: float = 0.0
var unit_jiggle: Dictionary = {} # uid -> float (残りぷるん振幅タイマー)
var show_minimap: bool = true

func _init(game_state: GameState, dungeon_mgr: DungeonManager, sprite_registry: DotSpriteRegistry = null) -> void:
	state = game_state
	dungeon = dungeon_mgr
	sprites = sprite_registry if sprite_registry != null else DotSpriteRegistry.new()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func begin_turn_snapshot() -> void:
	## ターン実行前の視覚状態を保存（NORMAL/FAST再生時に1手ずつ動かすため）
	if playback_speed == "SKIP" or state == null or dungeon == null or dungeon.current_floor == null:
		has_visual_snapshot = false
		return
	visual_pos.clear()
	visual_facing.clear()
	visual_emerged.clear()
	visual_alive.clear()
	visual_enemy_pos.clear()
	visual_enemy_facing.clear()
	visual_enemy_alive.clear()
	if state.king != null:
		visual_pos[state.king.uid] = Vector2(state.king.pos)
		visual_facing[state.king.uid] = state.king.facing
		visual_emerged[state.king.uid] = true
		visual_alive[state.king.uid] = state.king.alive
	for u in state.slimes:
		if u.alive and u.can_accompany():
			visual_pos[u.uid] = Vector2(u.pos)
			visual_facing[u.uid] = u.facing
			visual_emerged[u.uid] = u.emerged
			visual_alive[u.uid] = true
	for e in dungeon.current_floor.enemies:
		if e.alive:
			visual_enemy_pos[e.uid] = Vector2(e.pos)
			visual_enemy_facing[e.uid] = e.facing
			visual_enemy_alive[e.uid] = true
	has_visual_snapshot = true

func queue_events(events: Array) -> void:
	if playback_speed == "SKIP" or events.is_empty():
		skip_pending_events()
		return
	var floor_changed: bool = false
	for ev in events:
		if String(ev.get("kind", "")) in ["floor", "return"]:
			floor_changed = true
			break
	if floor_changed:
		skip_pending_events()
		return
	pending_events.append_array(events)
	event_timer = 0.0
	queue_redraw()

func skip_pending_events() -> void:
	pending_events.clear()
	flash_positions.clear()
	popups.clear()
	skill_effects.clear()
	throw_fx.clear()
	has_visual_snapshot = false
	anim_hint = ""
	queue_redraw()

func _process(delta: float) -> void:
	var dirty: bool = false
	if poyo_enabled and playback_speed != "SKIP":
		poyo_time += delta * (1.35 if playback_speed == "FAST" else 1.0)
		dirty = true
	for jk in unit_jiggle.keys():
		var nv: float = float(unit_jiggle[jk]) - delta
		if nv <= 0.0:
			unit_jiggle.erase(jk)
		else:
			unit_jiggle[jk] = nv
		dirty = true
	for k in flash_positions.keys():
		flash_positions[k] = float(flash_positions[k]) - delta
		if float(flash_positions[k]) <= 0.0:
			flash_positions.erase(k)
		dirty = true
	var p_i: int = popups.size() - 1
	while p_i >= 0:
		var pp: Dictionary = popups[p_i]
		pp["life"] = float(pp["life"]) - delta
		pp["pos"] = pp["pos"] + Vector2(0, -18.0 * delta)
		if float(pp["life"]) <= 0.0:
			popups.remove_at(p_i)
		dirty = true
		p_i -= 1
	var fx_i: int = skill_effects.size() - 1
	while fx_i >= 0:
		var fx: Dictionary = skill_effects[fx_i]
		fx["life"] = float(fx["life"]) - delta
		if float(fx["life"]) <= 0.0:
			skill_effects.remove_at(fx_i)
		dirty = true
		fx_i -= 1
	if not throw_fx.is_empty():
		throw_fx["life"] = float(throw_fx["life"]) - delta
		if float(throw_fx["life"]) <= 0.0:
			throw_fx.clear()
		dirty = true

	if not pending_events.is_empty():
		var step_dur: float = 0.22 if playback_speed == "NORMAL" else 0.045
		event_timer += delta
		while event_timer >= step_dur and not pending_events.is_empty():
			event_timer -= step_dur
			var ev: Dictionary = pending_events.pop_front()
			_apply_visual_event(ev)
			dirty = true
		if pending_events.is_empty():
			has_visual_snapshot = false
			anim_hint = ""
			dirty = true
	if dirty:
		queue_redraw()

func trigger_jiggle(uid: int, duration: float = 0.42) -> void:
	unit_jiggle[uid] = maxf(float(unit_jiggle.get(uid, 0.0)), duration)

func _apply_visual_event(ev: Dictionary) -> void:
	var kind: String = String(ev.get("kind", ""))
	if String(ev.get("msg", "")) != "":
		anim_hint = String(ev["msg"])
	match kind:
		"move":
			var uid: int = int(ev.get("uid", 0))
			if ev.has("to"):
				visual_pos[uid] = Vector2(ev["to"])
				visual_emerged[uid] = true
				trigger_jiggle(uid, 0.34)
			if ev.has("facing"):
				visual_facing[uid] = String(ev["facing"])
		"swap":
			var ua: int = int(ev.get("uid_a", 0))
			var ub: int = int(ev.get("uid_b", 0))
			if ev.has("pos_a") and ev.has("pos_b"):
				visual_pos[ua] = Vector2(ev["pos_b"])
				visual_pos[ub] = Vector2(ev["pos_a"])
				trigger_jiggle(ua, 0.36)
				trigger_jiggle(ub, 0.36)
			if ev.has("facing_a"):
				visual_facing[ua] = String(ev["facing_a"])
			if ev.has("facing_b"):
				visual_facing[ub] = String(ev["facing_b"])
		"emerge":
			var eu: int = int(ev.get("uid", 0))
			if ev.has("pos"):
				visual_pos[eu] = Vector2(ev["pos"])
				visual_emerged[eu] = true
				visual_alive[eu] = true
				trigger_jiggle(eu, 0.45)
			if ev.has("facing"):
				visual_facing[eu] = String(ev["facing"])
		"enemy_move":
			var euid: int = int(ev.get("uid", 0))
			if ev.has("to"):
				visual_enemy_pos[euid] = Vector2(ev["to"])
				trigger_jiggle(euid, 0.30)
			if ev.has("facing"):
				visual_enemy_facing[euid] = String(ev["facing"])
		"skill_fx":
			var fx_t: String = String(ev.get("fx", "royal_order"))
			var f_pos: Vector2 = Vector2(ev.get("from", state.king.pos))
			var t_pos: Vector2 = Vector2(ev.get("to", f_pos))
			var rad: float = float(ev.get("radius", 2.0))
			skill_effects.append({"fx": fx_t, "from": f_pos, "to": t_pos, "radius": rad, "life": 0.48, "max_life": 0.48})
			trigger_jiggle(state.king.uid, 0.48)
		"attack":
			if ev.has("attacker_uid"):
				trigger_jiggle(int(ev["attacker_uid"]), 0.44)
			if ev.has("defender_uid"):
				trigger_jiggle(int(ev["defender_uid"]), 0.48)
			if ev.has("attacker_uid") and ev.has("facing"):
				var auid: int = int(ev["attacker_uid"])
				if visual_facing.has(auid):
					visual_facing[auid] = String(ev["facing"])
				elif visual_enemy_facing.has(auid):
					visual_enemy_facing[auid] = String(ev["facing"])
			if ev.has("pos"):
				flash_positions[ev["pos"]] = 0.26
				var atk_fx: String = String(ev.get("fx", "slash"))
				var from_p: Vector2 = Vector2(ev.get("from", ev["pos"]))
				skill_effects.append({"fx": atk_fx, "from": from_p, "to": Vector2(ev["pos"]), "radius": 1.0, "life": 0.34, "max_life": 0.34})
				popups.append({"pos": Vector2(ev["pos"]), "text": "-%d" % int(ev.get("damage", 1)), "color": Color(1.0, 0.45, 0.35), "life": 0.65})
			if playback_speed == "FAST" and auto_pause_on_danger and bool(ev.get("defender_is_ally", false)):
				var limit_t: String = String(ev.get("defender_limit", "UNLIMITED"))
				var dhp: float = float(ev.get("defender_hp", 100))
				var dmhp: float = maxf(1.0, float(ev.get("defender_max_hp", 100)))
				if limit_t in ["UNIQUE", "FINITE"] and (dhp / dmhp) < 0.30:
					playback_speed = "NORMAL"
					danger_auto_paused.emit("希少な仲間が瀕死のため早送りを通常速度へ戻しました")
		"heal":
			if ev.has("uid") and ev.has("facing"):
				visual_facing[int(ev["uid"])] = String(ev["facing"])
			if ev.has("pos"):
				skill_effects.append({"fx": "heal", "from": Vector2(ev["pos"]), "to": Vector2(ev["pos"]), "radius": 1.0, "life": 0.36, "max_life": 0.36})
				if int(ev.get("amount", 0)) > 0:
					popups.append({"pos": Vector2(ev["pos"]), "text": "+%d" % int(ev.get("amount", 1)), "color": Color(0.45, 1.0, 0.58), "life": 0.65})
		"enemy_dead":
			var de_uid: int = int(ev.get("uid", 0))
			visual_enemy_alive[de_uid] = false
			if ev.has("pos"):
				flash_positions[ev["pos"]] = 0.32
		"ally_dead":
			var da_uid: int = int(ev.get("uid", 0))
			visual_alive[da_uid] = false
			if playback_speed == "FAST" and auto_pause_on_danger:
				playback_speed = "NORMAL"
				danger_auto_paused.emit("仲間の死亡を検知し早送りを通常速度へ戻しました")
		"recruit":
			var r_uid: int = int(ev.get("uid", 0))
			var ru: GameModels.SlimeUnit = state.get_slime(r_uid)
			if ru != null:
				visual_pos[r_uid] = Vector2(ru.pos)
				visual_facing[r_uid] = ru.facing
				visual_emerged[r_uid] = ru.emerged
				visual_alive[r_uid] = true
				popups.append({"pos": Vector2(ru.pos), "text": "JOIN!", "color": Color(1.0, 0.92, 0.35), "life": 0.85})
		"throw_catch", "throw_hit", "throw_drop":
			if ev.has("from") and ev.has("to"):
				var iid: String = String(ev.get("item_id", ""))
				var col := Color.html(String(GameCatalog.ITEMS.get(iid, {}).get("color", "#ffffff")))
				throw_fx = {"from": Vector2(ev["from"]), "to": Vector2(ev["to"]), "color": col, "item_id": iid, "life": 0.28}
			if kind == "throw_hit" and ev.has("pos"):
				popups.append({"pos": Vector2(ev["pos"]), "text": "-%d" % int(ev.get("damage", 3)), "color": Color(1.0, 0.6, 0.35), "life": 0.6})

func _unit_draw_pos(u: GameModels.SlimeUnit) -> Vector2:
	if has_visual_snapshot and visual_pos.has(u.uid):
		return visual_pos[u.uid]
	return Vector2(u.pos)

func _unit_draw_view(u: GameModels.SlimeUnit) -> String:
	if view_angle_mode == "TOP":
		return "top"
	if view_angle_mode == "BOTTOM":
		return "bottom"
	if has_visual_snapshot and visual_facing.has(u.uid):
		return String(visual_facing[u.uid])
	return u.facing

func _enemy_draw_pos(e: GameModels.SlimeUnit) -> Vector2:
	if has_visual_snapshot and visual_enemy_pos.has(e.uid):
		return visual_enemy_pos[e.uid]
	return Vector2(e.pos)

func _enemy_draw_view(e: GameModels.SlimeUnit) -> String:
	if view_angle_mode == "TOP":
		return "top"
	if view_angle_mode == "BOTTOM":
		return "bottom"
	if has_visual_snapshot and visual_enemy_facing.has(e.uid):
		return String(visual_enemy_facing[e.uid])
	return e.facing

func _static_view() -> String:
	if view_angle_mode == "TOP":
		return "top"
	if view_angle_mode == "BOTTOM":
		return "bottom"
	return "front"

func get_tile_at_screen_pos(local_pos: Vector2) -> Vector2i:
	var ts: float = tile_size
	var cam_center: Vector2 = view_size * 0.5
	var origin: Vector2 = cam_center - (_unit_draw_pos(state.king) + Vector2(0.5, 0.5)) * ts
	var g: Vector2 = (local_pos - origin) / ts
	return Vector2i(int(floor(g.x)), int(floor(g.y)))

func _draw() -> void:
	if dungeon == null or dungeon.current_floor == null or state == null or state.king == null:
		return
	var f: GameModels.FloorData = dungeon.current_floor
	var font: Font = ThemeDB.fallback_font
	var ts: float = tile_size
	var cam_center: Vector2 = view_size * 0.5
	var king_dpos: Vector2 = _unit_draw_pos(state.king)
	var origin: Vector2 = cam_center - (king_dpos + Vector2(0.5, 0.5)) * ts

	var min_x: int = maxi(0, int(floor(-origin.x / ts)) - 1)
	var min_y: int = maxi(0, int(floor(-origin.y / ts)) - 1)
	var max_x: int = mini(f.width - 1, int(ceil((view_size.x - origin.x) / ts)) + 1)
	var max_y: int = mini(f.height - 1, int(ceil((view_size.y - origin.y) / ts)) + 1)

	draw_rect(Rect2(Vector2.ZERO, view_size), Color(0.06, 0.08, 0.12))

	var is_kingdom: bool = dungeon.is_in_kingdom()
	var s_view: String = _static_view()
	var t_grass_a := sprites.get_tile_texture("kingdom_grass_a")
	var t_grass_b := sprites.get_tile_texture("kingdom_grass_b")
	var t_k_wall := sprites.get_tile_texture("kingdom_wall")
	var t_d_fl_a := sprites.get_tile_texture("dungeon_floor_a")
	var t_d_fl_b := sprites.get_tile_texture("dungeon_floor_b")
	var t_d_wall := sprites.get_tile_texture("dungeon_wall")
	var t_down := sprites.get_tile_texture("stairs_down")
	var t_up := sprites.get_tile_texture("stairs_up")
	var t_gate := sprites.get_tile_texture("dungeon_gate")
	var t_unk := sprites.get_tile_texture("unknown_item")

	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2i(x, y)
			var t: int = f.get_tile(p)
			var rect := Rect2(origin + Vector2(x, y) * ts, Vector2(ts, ts))
			if t == 1:
				var wtex := t_k_wall if is_kingdom else t_d_wall
				if wtex != null:
					draw_texture_rect(wtex, rect, false)
				else:
					draw_rect(rect, Color(0.18, 0.21, 0.29))
			else:
				var ftex := (t_grass_a if (x + y) % 2 == 0 else t_grass_b) if is_kingdom else (t_d_fl_a if (x + y) % 2 == 0 else t_d_fl_b)
				if ftex != null:
					draw_texture_rect(ftex, rect, false)
				else:
					draw_rect(rect, Color(0.16, 0.30, 0.20) if is_kingdom else Color(0.22, 0.20, 0.18))
				if t == 2 and t_down != null:
					draw_texture_rect(t_down, rect, false)
				elif t == 3 and t_up != null:
					draw_texture_rect(t_up, rect, false)
				elif t == 4 and t_gate != null:
					draw_texture_rect(t_gate, rect, false)

	# 施設タイル（32x32・複数マス2x2相当・6ビュー対応・Lv表示付き）
	for fpos in f.facility_tiles.keys():
		var fid: String = String(f.facility_tiles[fpos])
		var r_off: Vector2 = Vector2(-0.5, -0.9) if s_view == "front" else Vector2(-0.5, -0.5)
		var r := Rect2(origin + (Vector2(fpos) + r_off) * ts, Vector2(ts * 2.0, ts * 2.0))
		var fac_tex := sprites.get_facility_texture(fid, s_view)
		if fac_tex != null:
			draw_texture_rect(fac_tex, r, false)
		draw_string(font, r.position + Vector2(ts * 1.4, ts * 1.9), "L%d" % state.get_facility_level(fid), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.95, 0.45))

	# 王国ランドマーク（32x32・1.6x1.6相当・6ビュー対応）
	for lpos in f.landmark_tiles.keys():
		var lid: String = String(f.landmark_tiles[lpos])
		var lr := Rect2(origin + (Vector2(lpos) - Vector2(0.3, 0.5)) * ts, Vector2(ts * 1.6, ts * 1.6))
		var ltex := sprites.get_facility_texture(lid, s_view)
		if ltex != null:
			draw_texture_rect(ltex, lr, false)

	# 床落ちアイテム（既知/未知の視覚区別 §18）
	for gi in f.ground_items:
		var gp: Vector2i = gi["pos"]
		if gp.x < min_x or gp.x > max_x or gp.y < min_y or gp.y > max_y:
			continue
		var iid: String = String(gi["item_id"])
		var cnt: int = int(gi["count"])
		var rect_i := Rect2(origin + Vector2(gp) * ts + Vector2(ts * 0.16, ts * 0.16), Vector2(ts * 0.68, ts * 0.68))
		if state.is_item_known(iid):
			var itex := sprites.get_item_texture(iid, s_view)
			if itex != null:
				draw_texture_rect(itex, rect_i, false)
		elif t_unk != null:
			draw_texture_rect(t_unk, rect_i, false)
		if cnt > 1:
			draw_string(font, rect_i.position + Vector2(ts * 0.36, ts * 0.66), str(cnt), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	# 固定マップイベント（会話碑文・宝箱マーカー）
	for ev in f.events:
		var evp: Vector2i = ev["pos"]
		if evp.x < min_x or evp.x > max_x or evp.y < min_y or evp.y > max_y:
			continue
		var ev_id: String = String(ev.get("event_id", ""))
		var ev_once: bool = bool(ev.get("once", false))
		var ev_done: bool = ev_once and ev_id != "" and bool(state.triggered_events.get(ev_id, false))
		var bob: float = sin(poyo_time * 4.2 + float(evp.x + evp.y)) * 2.5 if (poyo_enabled and playback_speed != "SKIP" and not ev_done) else 0.0
		var ep_px := origin + Vector2(evp) * ts + Vector2(ts * 0.16, ts * 0.12 + bob)
		var ev_kind: String = String(ev.get("kind", "dialogue"))
		if ev_kind == "chest":
			var c_col := Color(0.45, 0.40, 0.35) if ev_done else Color(0.95, 0.72, 0.18)
			draw_rect(Rect2(ep_px, Vector2(ts * 0.68, ts * 0.56)), c_col)
			draw_rect(Rect2(ep_px, Vector2(ts * 0.68, ts * 0.56)), Color(0.25, 0.16, 0.06), false, 1.5)
			draw_string(font, ep_px + Vector2(4, ts * 0.44), "済" if ev_done else "宝", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		else:
			var d_col := Color(0.45, 0.52, 0.62) if ev_done else Color(1.0, 0.92, 0.32)
			draw_rect(Rect2(ep_px + Vector2(3, 0), Vector2(ts * 0.52, ts * 0.56)), Color(0.08, 0.12, 0.22, 0.85))
			draw_string(font, ep_px + Vector2(8, ts * 0.44), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, d_col)

	# 敵描画（6方向ドット絵＋スライムはぽよぽよ伸縮アニメーション）
	for e in f.enemies:
		var e_alive: bool = bool(visual_enemy_alive.get(e.uid, e.alive)) if has_visual_snapshot else e.alive
		if not e_alive:
			continue
		var ep: Vector2 = _enemy_draw_pos(e)
		if ep.x < min_x - 1 or ep.x > max_x + 1 or ep.y < min_y - 1 or ep.y > max_y + 1:
			continue
		var er := Rect2(origin + ep * ts, Vector2(ts, ts))
		var etex := sprites.get_unit_texture(e.archetype_id, _enemy_draw_view(e))
		var drawn_er: Rect2 = er
		if etex != null:
			drawn_er = _draw_unit_poyo(etex, er, e.uid, e.is_slime, false)
		if e.hp < e.max_hp:
			_draw_unit_hp_bar(drawn_er, e.hp, e.max_hp, Color(1.0, 0.35, 0.30))
		draw_string(font, er.position + Vector2(2, 9), "L%d" % e.level, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.85, 0.85))
		if e.respawn_mode == "FIXED_ONCE":
			draw_string(font, er.position + Vector2(ts - 11, 10), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.YELLOW)

	# 同行スライム描画（6方向ドット絵・ぽよぽよ伸縮・過密時は代表＋人数バッジ）
	var tile_counts: Dictionary = {}
	for u in state.slimes:
		var u_alive: bool = bool(visual_alive.get(u.uid, u.alive)) if has_visual_snapshot else u.alive
		var u_em: bool = bool(visual_emerged.get(u.uid, u.emerged)) if has_visual_snapshot else u.emerged
		if not u_alive or not u_em or not u.can_accompany():
			continue
		var up: Vector2 = _unit_draw_pos(u)
		if up.x < min_x - 1 or up.x > max_x + 1 or up.y < min_y - 1 or up.y > max_y + 1:
			continue
		var key_p := Vector2i(int(round(up.x)), int(round(up.y)))
		var tc: int = int(tile_counts.get(key_p, 0)) + 1
		tile_counts[key_p] = tc
		if tc > 1:
			continue
		var ur := Rect2(origin + up * ts, Vector2(ts, ts))
		var uview := _unit_draw_view(u)
		var utex := sprites.get_unit_texture(u.archetype_id, uview)
		var drawn_r: Rect2 = ur
		if utex != null:
			drawn_r = _draw_unit_poyo(utex, ur, u.uid, u.is_slime, false)
		if u.hp < u.max_hp:
			_draw_unit_hp_bar(drawn_r, u.hp, u.max_hp, Color(0.35, 0.92, 0.52))
		_draw_overhead_items(u, Vector2(ur.position.x + ts * 0.5, drawn_r.position.y + ts * 0.08), font, uview)

	for pos_k in tile_counts.keys():
		var num: int = int(tile_counts[pos_k])
		if num > 1:
			var c_pos := origin + (Vector2(pos_k) + Vector2(0.5, 0.5)) * ts
			draw_string(font, c_pos + Vector2(-8, 12), "x%d" % num, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.YELLOW)

	# 王様（王冠を被ったスライム 6方向ドット絵・威厳あるぽよぽよ伸縮 §1）
	if state.king.alive or (has_visual_snapshot and bool(visual_alive.get(state.king.uid, false))):
		var kr := Rect2(origin + king_dpos * ts, Vector2(ts, ts))
		var kview := _unit_draw_view(state.king)
		var ktex := sprites.get_unit_texture("king_slime", kview)
		var drawn_kr: Rect2 = kr
		if ktex != null:
			drawn_kr = _draw_unit_poyo(ktex, kr, state.king.uid, true, true)
		if state.king.hp < state.king.max_hp:
			_draw_unit_hp_bar(drawn_kr, state.king.hp, state.king.max_hp, Color(1.0, 0.88, 0.25))
		if poyo_enabled and playback_speed != "SKIP":
			var sp_a: float = 0.45 + 0.45 * sin(poyo_time * 5.2)
			var sp_b: float = 0.45 + 0.45 * sin(poyo_time * 5.2 + 2.1)
			draw_rect(Rect2(drawn_kr.position + Vector2(drawn_kr.size.x * 0.18, 2.0), Vector2(3, 3)), Color(1.0, 0.96, 0.48, sp_a))
			draw_rect(Rect2(drawn_kr.position + Vector2(drawn_kr.size.x * 0.78, 4.0), Vector2(2, 2)), Color(1.0, 0.92, 0.35, sp_b))
		_draw_overhead_items(state.king, Vector2(kr.position.x + ts * 0.5, drawn_kr.position.y - 2.0), font, kview)

	# 投擲飛行軌跡＋アイテムドット
	if not throw_fx.is_empty():
		var f_pt: Vector2 = origin + (Vector2(throw_fx["from"]) + Vector2(0.5, 0.5)) * ts
		var t_pt: Vector2 = origin + (Vector2(throw_fx["to"]) + Vector2(0.5, 0.5)) * ts
		draw_line(f_pt, t_pt, throw_fx["color"], 2.0)
		var titex := sprites.get_item_texture(String(throw_fx.get("item_id", "")), s_view)
		if titex != null:
			draw_texture_rect(titex, Rect2(t_pt - Vector2(9, 9), Vector2(18, 18)), false)

	# 攻撃フラッシュ
	for fp in flash_positions.keys():
		var fr := Rect2(origin + Vector2(fp) * ts, Vector2(ts, ts))
		draw_rect(fr, Color(1.0, 0.45, 0.3, 0.42))

	# 技エフェクト描画（斬撃・炎・氷・雷・闇・回復・王者の号令・王冠の閃光）
	for fx in skill_effects:
		var ratio: float = clampf(float(fx["life"]) / maxf(0.01, float(fx["max_life"])), 0.0, 1.0)
		var f_pt2: Vector2 = origin + (Vector2(fx["from"]) + Vector2(0.5, 0.5)) * ts
		var t_pt2: Vector2 = origin + (Vector2(fx["to"]) + Vector2(0.5, 0.5)) * ts
		var rad_px: float = (float(fx["radius"]) * ts) * (1.25 - ratio * 0.55)
		match String(fx["fx"]):
			"slash":
				draw_line(t_pt2 + Vector2(-12, -12), t_pt2 + Vector2(12, 12), Color(1.0, 0.96, 0.85, ratio), 3.0)
				draw_line(t_pt2 + Vector2(12, -12), t_pt2 + Vector2(-12, 12), Color(1.0, 0.65, 0.4, ratio), 2.0)
			"fire":
				draw_circle(t_pt2, ts * (0.48 - ratio * 0.12), Color(1.0, 0.38, 0.12, ratio * 0.65))
				draw_arc(t_pt2, ts * 0.55, 0, TAU, 12, Color(1.0, 0.85, 0.25, ratio), 2.5)
			"ice":
				var ice_poly := PackedVector2Array([
					t_pt2 + Vector2(0, -16), t_pt2 + Vector2(10, 0),
					t_pt2 + Vector2(0, 16), t_pt2 + Vector2(-10, 0),
				])
				draw_colored_polygon(ice_poly, Color(0.45, 0.90, 1.0, ratio * 0.7))
			"thunder":
				draw_line(f_pt2, (f_pt2 + t_pt2) * 0.5 + Vector2(6, -6), Color(1.0, 0.95, 0.25, ratio), 3.0)
				draw_line((f_pt2 + t_pt2) * 0.5 + Vector2(6, -6), t_pt2, Color(1.0, 1.0, 0.85, ratio), 2.5)
			"dark":
				draw_arc(t_pt2, ts * (0.6 - ratio * 0.2), 0, TAU, 12, Color(0.65, 0.28, 0.92, ratio), 3.0)
			"heal":
				draw_arc(t_pt2, maxf(10.0, rad_px * 0.45), 0, TAU, 16, Color(0.35, 1.0, 0.55, ratio), 2.5)
				draw_line(t_pt2 + Vector2(-6, -4), t_pt2 + Vector2(6, -4), Color(0.75, 1.0, 0.82, ratio), 2.5)
				draw_line(t_pt2 + Vector2(0, -10), t_pt2 + Vector2(0, 2), Color(0.75, 1.0, 0.82, ratio), 2.5)
			"royal_ray", "crown_flare":
				draw_arc(t_pt2, maxf(14.0, rad_px), 0, TAU, 20, Color(1.0, 0.86, 0.22, ratio), 4.0)
				draw_line(f_pt2, t_pt2, Color(1.0, 0.95, 0.55, ratio), 4.0)
			"royal_order":
				draw_arc(t_pt2, maxf(16.0, rad_px), 0, TAU, 24, Color(1.0, 0.84, 0.28, ratio), 3.5)
				draw_arc(t_pt2, maxf(8.0, rad_px * 0.65), 0, TAU, 18, Color(0.45, 0.85, 1.0, ratio), 2.0)

	# ダメージ/回復/加入ポップアップ
	for pp in popups:
		var p_pt: Vector2 = origin + (Vector2(pp["pos"]) + Vector2(0.25, 0.25)) * ts
		draw_string(font, p_pt, String(pp["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, pp["color"])

	if anim_hint != "":
		draw_rect(Rect2(Vector2(10, 10), Vector2(540, 28)), Color(0, 0, 0, 0.72))
		draw_string(font, Vector2(18, 29), anim_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.95, 0.72))

	if show_minimap:
		_draw_minimap(f, font)

func _draw_minimap(f: GameModels.FloorData, font: Font) -> void:
	var cell: float = 4.0 if (f.width <= 30 and f.height <= 22) else 3.0
	var pad: float = 6.0
	var mw: float = f.width * cell
	var mh: float = f.height * cell
	var origin_m := Vector2(view_size.x - mw - pad - 10.0, 10.0)
	draw_rect(Rect2(origin_m - Vector2(pad, pad), Vector2(mw + pad * 2.0, mh + pad * 2.0 + 14.0)), Color(0.04, 0.06, 0.10, 0.78))
	draw_rect(Rect2(origin_m - Vector2(pad, pad), Vector2(mw + pad * 2.0, mh + pad * 2.0 + 14.0)), Color(0.45, 0.62, 0.85, 0.6), false, 1.0)
	for y in range(f.height):
		for x in range(f.width):
			var t: int = f.get_tile(Vector2i(x, y))
			var col := Color(0.24, 0.30, 0.38, 0.85)
			if t == 1:
				continue
			elif t == 2:
				col = Color(0.95, 0.82, 0.25)
			elif t == 3:
				col = Color(0.35, 0.80, 1.0)
			elif t == 4:
				col = Color(0.95, 0.55, 0.28)
			draw_rect(Rect2(origin_m + Vector2(x, y) * cell, Vector2(cell, cell)), col)
	for gi in f.ground_items:
		var gp: Vector2i = gi["pos"]
		draw_rect(Rect2(origin_m + Vector2(gp) * cell, Vector2(cell, cell)), Color(0.50, 1.0, 0.55))
	for e in f.enemies:
		if e.alive:
			draw_rect(Rect2(origin_m + Vector2(e.pos) * cell, Vector2(cell, cell)), Color(1.0, 0.32, 0.32))
	for u in state.slimes:
		if u.alive and u.emerged and u.can_accompany():
			draw_rect(Rect2(origin_m + Vector2(u.pos) * cell, Vector2(cell, cell)), Color(0.45, 0.85, 1.0))
	if state.king != null and state.king.alive:
		draw_rect(Rect2(origin_m + Vector2(state.king.pos) * cell - Vector2(1, 1), Vector2(cell + 2, cell + 2)), Color(1.0, 0.96, 0.45))
	draw_string(font, origin_m + Vector2(0, mh + 12.0), "MAP (M)", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.82, 0.90, 1.0))

func _draw_overhead_items(u: GameModels.SlimeUnit, top_center: Vector2, font: Font, view: String) -> void:
	for i in range(u.inventory.size()):
		var slot: Dictionary = u.inventory[i]
		var iid: String = String(slot["item_id"])
		var cnt: int = int(slot["count"])
		var sz: float = 16.0
		var pos := top_center + Vector2(-sz * 0.5, -sz * 0.5 - float(i) * 14.0)
		var itex := sprites.get_item_texture(iid, view)
		if itex != null:
			draw_texture_rect(itex, Rect2(pos, Vector2(sz, sz)), false)
		else:
			var meta: Dictionary = GameCatalog.ITEMS.get(iid, {})
			draw_circle(pos + Vector2(sz * 0.5, sz * 0.5), 6.0, Color.html(String(meta.get("color", "#dddddd"))))
		if cnt > 1:
			draw_string(font, pos + Vector2(sz - 2, sz), "x%d" % cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color.WHITE)

func compute_poyo_rect(base_rect: Rect2, uid: int, is_slime: bool, is_king: bool) -> Rect2:
	## スライムのぽよぽよ伸縮（Squash & Stretch + 微小バウンス + 行動後ぷるん減衰振動）を計算
	if not poyo_enabled or playback_speed == "SKIP":
		return base_rect
	var phase: float = float(uid) * 1.37
	var t: float = poyo_time
	var sx: float = 1.0
	var sy: float = 1.0
	var lift: float = 0.0
	if is_slime:
		var speed: float = 4.0 if is_king else 4.9
		var amp: float = 0.065 if is_king else 0.095
		var w: float = sin(t * speed + phase)
		# 体積保存に近い縦横逆位相の伸縮
		sy = 1.0 + w * amp
		sx = 1.0 - w * amp * 0.78
		# 上に伸びる瞬間にわずかに浮くホップ感
		lift = maxf(0.0, w) * (base_rect.size.y * (0.045 if is_king else 0.075))
	else:
		# 非スライムは控えめな呼吸のみ
		var b: float = sin(t * 2.8 + phase)
		sy = 1.0 + b * 0.025
		sx = 1.0 - b * 0.015
	# 移動・攻撃・被弾・出現直後の減衰ぷるん振動
	var jig: float = float(unit_jiggle.get(uid, 0.0))
	if jig > 0.0:
		var j_amp: float = clampf(jig / 0.45, 0.0, 1.0) * (0.20 if is_slime else 0.07)
		var jw: float = sin(jig * 28.0) * j_amp
		sy += jw
		sx -= jw * 0.85
		lift += absf(jw) * base_rect.size.y * 0.22
	var new_w: float = base_rect.size.x * sx
	var new_h: float = base_rect.size.y * sy
	var foot_x: float = base_rect.position.x + base_rect.size.x * 0.5
	var foot_y: float = base_rect.position.y + base_rect.size.y
	return Rect2(Vector2(foot_x - new_w * 0.5, foot_y - new_h - lift), Vector2(new_w, new_h))

func _draw_unit_poyo(tex: Texture2D, base_rect: Rect2, uid: int, is_slime: bool, is_king: bool) -> Rect2:
	var drawn_r: Rect2 = compute_poyo_rect(base_rect, uid, is_slime, is_king)
	# 足元に薄い接地影を描画して跳ね感を強調
	if is_slime:
		var sh_cx: float = base_rect.position.x + base_rect.size.x * 0.5
		var sh_cy: float = base_rect.position.y + base_rect.size.y - 3.0
		var sh_scale: float = clampf(drawn_r.size.x / maxf(1.0, base_rect.size.x), 0.78, 1.18)
		draw_rect(Rect2(Vector2(sh_cx - base_rect.size.x * 0.28 * sh_scale, sh_cy), Vector2(base_rect.size.x * 0.56 * sh_scale, 4.0)), Color(0.0, 0.0, 0.0, 0.28))
	draw_texture_rect(tex, drawn_r, false)
	return drawn_r

func _draw_unit_hp_bar(drawn_rect: Rect2, hp: int, max_hp: int, fill_color: Color) -> void:
	var ratio: float = clampf(float(hp) / maxf(1.0, float(max_hp)), 0.0, 1.0)
	var bar_w: float = maxf(16.0, drawn_rect.size.x * 0.82)
	var bar_h: float = 4.0
	var bx: float = drawn_rect.position.x + (drawn_rect.size.x - bar_w) * 0.5
	var by: float = drawn_rect.position.y - 6.0
	draw_rect(Rect2(Vector2(bx - 1.0, by - 1.0), Vector2(bar_w + 2.0, bar_h + 2.0)), Color(0.05, 0.05, 0.08, 0.85))
	draw_rect(Rect2(Vector2(bx, by), Vector2(bar_w * ratio, bar_h)), fill_color)

