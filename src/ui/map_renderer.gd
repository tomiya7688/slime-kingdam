class_name MapRenderer
extends Node2D
## 単一_draw()による高速タイル＆軍団描画（視覚座標補間・フローティング数値・投擲軌跡・自動停止対応 §10）

signal danger_auto_paused(message: String)

var state: GameState
var dungeon: DungeonManager
var tile_size: float = 34.0
var view_size: Vector2 = Vector2(900, 560)
var playback_speed: String = "NORMAL" # NORMAL / FAST / SKIP
var auto_pause_on_danger: bool = true
var flash_positions: Dictionary = {} # Vector2i -> float timer
var pending_events: Array = []
var event_timer: float = 0.0
var anim_hint: String = ""

# 視覚補間ステート（TurnEngineとは完全分離し、再生速度で結果が変わらない §10）
var has_visual_snapshot: bool = false
var visual_pos: Dictionary = {} # uid -> Vector2
var visual_emerged: Dictionary = {} # uid -> bool
var visual_alive: Dictionary = {} # uid -> bool
var visual_enemy_pos: Dictionary = {} # enemy_uid -> Vector2
var visual_enemy_alive: Dictionary = {} # enemy_uid -> bool
var popups: Array = [] # {"pos": Vector2, "text": String, "color": Color, "life": float}
var throw_fx: Dictionary = {} # {"from": Vector2, "to": Vector2, "color": Color, "life": float}

func _init(game_state: GameState, dungeon_mgr: DungeonManager) -> void:
	state = game_state
	dungeon = dungeon_mgr

func begin_turn_snapshot() -> void:
	## ターン実行前の視覚状態を保存（NORMAL/FAST再生時に1手ずつ動かすため）
	if playback_speed == "SKIP" or state == null or dungeon == null or dungeon.current_floor == null:
		has_visual_snapshot = false
		return
	visual_pos.clear()
	visual_emerged.clear()
	visual_alive.clear()
	visual_enemy_pos.clear()
	visual_enemy_alive.clear()
	if state.king != null:
		visual_pos[state.king.uid] = Vector2(state.king.pos)
		visual_emerged[state.king.uid] = true
		visual_alive[state.king.uid] = state.king.alive
	for u in state.slimes:
		if u.alive and u.can_accompany():
			visual_pos[u.uid] = Vector2(u.pos)
			visual_emerged[u.uid] = u.emerged
			visual_alive[u.uid] = true
	for e in dungeon.current_floor.enemies:
		if e.alive:
			visual_enemy_pos[e.uid] = Vector2(e.pos)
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
	throw_fx.clear()
	has_visual_snapshot = false
	anim_hint = ""
	queue_redraw()

func _process(delta: float) -> void:
	var dirty: bool = false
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
		"swap":
			var ua: int = int(ev.get("uid_a", 0))
			var ub: int = int(ev.get("uid_b", 0))
			if ev.has("pos_a") and ev.has("pos_b"):
				visual_pos[ua] = Vector2(ev["pos_b"])
				visual_pos[ub] = Vector2(ev["pos_a"])
		"emerge":
			var eu: int = int(ev.get("uid", 0))
			if ev.has("pos"):
				visual_pos[eu] = Vector2(ev["pos"])
				visual_emerged[eu] = true
				visual_alive[eu] = true
		"enemy_move":
			var euid: int = int(ev.get("uid", 0))
			if ev.has("to"):
				visual_enemy_pos[euid] = Vector2(ev["to"])
		"attack":
			if ev.has("pos"):
				flash_positions[ev["pos"]] = 0.26
				popups.append({"pos": Vector2(ev["pos"]), "text": "-%d" % int(ev.get("damage", 1)), "color": Color(1.0, 0.45, 0.35), "life": 0.65})
			if playback_speed == "FAST" and auto_pause_on_danger and bool(ev.get("defender_is_ally", false)):
				var limit_t: String = String(ev.get("defender_limit", "UNLIMITED"))
				var dhp: float = float(ev.get("defender_hp", 100))
				var dmhp: float = maxf(1.0, float(ev.get("defender_max_hp", 100)))
				if limit_t in ["UNIQUE", "FINITE"] and (dhp / dmhp) < 0.30:
					playback_speed = "NORMAL"
					danger_auto_paused.emit("希少な仲間が瀕死のため早送りを通常速度へ戻しました")
		"heal":
			if ev.has("pos"):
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
				visual_emerged[r_uid] = ru.emerged
				visual_alive[r_uid] = true
				popups.append({"pos": Vector2(ru.pos), "text": "JOIN!", "color": Color(1.0, 0.92, 0.35), "life": 0.85})
		"throw_catch", "throw_hit", "throw_drop":
			if ev.has("from") and ev.has("to"):
				var iid: String = String(ev.get("item_id", ""))
				var col := Color.html(String(GameCatalog.ITEMS.get(iid, {}).get("color", "#ffffff")))
				throw_fx = {"from": Vector2(ev["from"]), "to": Vector2(ev["to"]), "color": col, "life": 0.28}
			if kind == "throw_hit" and ev.has("pos"):
				popups.append({"pos": Vector2(ev["pos"]), "text": "-%d" % int(ev.get("damage", 3)), "color": Color(1.0, 0.6, 0.35), "life": 0.6})

func _unit_draw_pos(u: GameModels.SlimeUnit) -> Vector2:
	if has_visual_snapshot and visual_pos.has(u.uid):
		return visual_pos[u.uid]
	return Vector2(u.pos)

func _enemy_draw_pos(e: GameModels.SlimeUnit) -> Vector2:
	if has_visual_snapshot and visual_enemy_pos.has(e.uid):
		return visual_enemy_pos[e.uid]
	return Vector2(e.pos)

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
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2i(x, y)
			var t: int = f.get_tile(p)
			var rect := Rect2(origin + Vector2(x, y) * ts, Vector2(ts, ts))
			if t == 1:
				draw_rect(rect, Color(0.18, 0.21, 0.29))
				draw_rect(rect.grow(-2), Color(0.14, 0.17, 0.24))
			else:
				var floor_col := Color(0.16, 0.30, 0.20) if is_kingdom else Color(0.22, 0.20, 0.18)
				if (x + y) % 2 == 0:
					floor_col = floor_col.lightened(0.06)
				draw_rect(rect, floor_col)
				if t == 2:
					draw_rect(rect.grow(-4), Color(0.12, 0.16, 0.28))
					draw_string(font, rect.position + Vector2(6, ts * 0.72), "▼", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.95, 0.85, 0.35))
				elif t == 3:
					draw_rect(rect.grow(-4), Color(0.25, 0.35, 0.45))
					draw_string(font, rect.position + Vector2(6, ts * 0.72), "▲", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.75, 0.96, 1.0))
				elif t == 4:
					draw_rect(rect.grow(-3), Color(0.45, 0.26, 0.18))
					draw_string(font, rect.position + Vector2(4, ts * 0.72), "門", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.9, 0.55))

	# 施設タイル（Lv表示付き）
	for fpos in f.facility_tiles.keys():
		var fid: String = String(f.facility_tiles[fpos])
		var meta: Dictionary = GameCatalog.FACILITIES[fid]
		var r := Rect2(origin + Vector2(fpos) * ts, Vector2(ts, ts))
		draw_rect(r.grow(-2), Color.html(String(meta["color"])))
		draw_string(font, r.position + Vector2(4, ts * 0.68), String(meta["name"]).substr(0, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
		draw_string(font, r.position + Vector2(19, ts * 0.94), str(state.get_facility_level(fid)), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.95, 0.45))

	# 王国ランドマーク（王座・掲示板・倉庫・広場）
	var lm_meta := {"throne": ["座", Color(0.78, 0.62, 0.18)], "board": ["掲", Color(0.42, 0.52, 0.72)], "storage": ["庫", Color(0.55, 0.42, 0.28)], "plaza": ["軍", Color(0.32, 0.58, 0.65)]}
	for lpos in f.landmark_tiles.keys():
		var lid: String = String(f.landmark_tiles[lpos])
		var info: Array = lm_meta.get(lid, ["?", Color.GRAY])
		var lr := Rect2(origin + Vector2(lpos) * ts, Vector2(ts, ts))
		draw_rect(lr.grow(-3), info[1])
		draw_string(font, lr.position + Vector2(5, ts * 0.72), String(info[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)

	# 床落ちアイテム（既知/未知の視覚区別 §18）
	for gi in f.ground_items:
		var gp: Vector2i = gi["pos"]
		if gp.x < min_x or gp.x > max_x or gp.y < min_y or gp.y > max_y:
			continue
		var iid: String = String(gi["item_id"])
		var cnt: int = int(gi["count"])
		var meta: Dictionary = GameCatalog.ITEMS.get(iid, {})
		var center := origin + (Vector2(gp) + Vector2(0.5, 0.5)) * ts
		var known: bool = state.is_item_known(iid)
		draw_circle(center, ts * 0.26, Color.html(String(meta.get("color", "#aaaaaa"))) if known else Color(0.75, 0.55, 0.95))
		var label: String = String(meta.get("short", "?")) if known else "?"
		draw_string(font, center + Vector2(-7, 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK)
		if cnt > 1:
			draw_string(font, center + Vector2(4, 12), str(cnt), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	# 敵描画
	for e in f.enemies:
		var e_alive: bool = bool(visual_enemy_alive.get(e.uid, e.alive)) if has_visual_snapshot else e.alive
		if not e_alive:
			continue
		var ep: Vector2 = _enemy_draw_pos(e)
		if ep.x < min_x - 1 or ep.x > max_x + 1 or ep.y < min_y - 1 or ep.y > max_y + 1:
			continue
		var center := origin + (ep + Vector2(0.5, 0.58)) * ts
		var col := GameCatalog.get_color_value(e.color)
		if e.is_slime:
			_draw_slime_body(center, ts * 0.34, col, Color(0.95, 0.25, 0.25))
		else:
			draw_rect(Rect2(center - Vector2(ts * 0.28, ts * 0.3), Vector2(ts * 0.56, ts * 0.56)), col.darkened(0.2))
			draw_rect(Rect2(center - Vector2(ts * 0.28, ts * 0.3), Vector2(ts * 0.56, ts * 0.56)), Color(0.95, 0.35, 0.3), false, 2.0)
		draw_string(font, center + Vector2(-12, -ts * 0.34), "L%d" % e.level, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.85, 0.85))
		if e.respawn_mode == "FIXED_ONCE":
			draw_string(font, center + Vector2(-6, ts * 0.34), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.YELLOW)

	# 同行スライム描画（過密時は代表＋人数バッジ）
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
		var center := origin + (up + Vector2(0.5, 0.58)) * ts
		_draw_slime_body(center, ts * 0.32, GameCatalog.get_color_value(u.color), Color(0.15, 0.2, 0.25))
		if u.can_carry:
			draw_circle(center + Vector2(ts * 0.24, ts * 0.18), 4.0, Color(0.98, 0.84, 0.35))
		_draw_overhead_items(u, center, font, ts)

	for pos_k in tile_counts.keys():
		var num: int = int(tile_counts[pos_k])
		if num > 1:
			var c_pos := origin + (Vector2(pos_k) + Vector2(0.5, 0.5)) * ts
			draw_string(font, c_pos + Vector2(-8, 12), "x%d" % num, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.YELLOW)

	# 王様（王冠を被っただけのスライム §1）
	if state.king.alive or (has_visual_snapshot and bool(visual_alive.get(state.king.uid, false))):
		var kc := origin + (king_dpos + Vector2(0.5, 0.6)) * ts
		_draw_slime_body(kc, ts * 0.38, Color(0.28, 0.68, 0.98), Color(1.0, 0.88, 0.32))
		var crown_y: float = kc.y - ts * 0.30
		var crown := PackedVector2Array([
			Vector2(kc.x - 8, crown_y + 2),
			Vector2(kc.x - 10, crown_y - 8),
			Vector2(kc.x - 3, crown_y - 3),
			Vector2(kc.x, crown_y - 11),
			Vector2(kc.x + 3, crown_y - 3),
			Vector2(kc.x + 10, crown_y - 8),
			Vector2(kc.x + 8, crown_y + 2),
		])
		draw_colored_polygon(crown, Color(1.0, 0.84, 0.22))
		draw_polyline(crown, Color(0.55, 0.38, 0.08), 1.2, true)
		_draw_overhead_items(state.king, kc + Vector2(0, -10), font, ts)

	# 投擲飛行軌跡
	if not throw_fx.is_empty():
		var f_pt: Vector2 = origin + (Vector2(throw_fx["from"]) + Vector2(0.5, 0.5)) * ts
		var t_pt: Vector2 = origin + (Vector2(throw_fx["to"]) + Vector2(0.5, 0.5)) * ts
		draw_line(f_pt, t_pt, throw_fx["color"], 3.0)
		draw_circle(t_pt, 5.0, throw_fx["color"])

	# 攻撃フラッシュ
	for fp in flash_positions.keys():
		var fr := Rect2(origin + Vector2(fp) * ts, Vector2(ts, ts))
		draw_rect(fr, Color(1.0, 0.45, 0.3, 0.45))

	# ダメージ/回復/加入ポップアップ
	for pp in popups:
		var p_pt: Vector2 = origin + (Vector2(pp["pos"]) + Vector2(0.25, 0.25)) * ts
		draw_string(font, p_pt, String(pp["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, pp["color"])

	if anim_hint != "":
		draw_rect(Rect2(Vector2(10, 10), Vector2(520, 28)), Color(0, 0, 0, 0.72))
		draw_string(font, Vector2(18, 29), anim_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.95, 0.72))

func _draw_slime_body(center: Vector2, r: float, fill: Color, outline: Color) -> void:
	draw_circle(center, r, fill)
	draw_rect(Rect2(center.x - r, center.y, r * 2.0, r * 0.55), fill)
	draw_arc(center, r, PI, TAU, 14, outline, 1.5)
	draw_circle(center + Vector2(-r * 0.32, -r * 0.08), 2.2, Color(0.08, 0.1, 0.15))
	draw_circle(center + Vector2(r * 0.32, -r * 0.08), 2.2, Color(0.08, 0.1, 0.15))

func _draw_overhead_items(u: GameModels.SlimeUnit, center: Vector2, font: Font, ts: float) -> void:
	for i in range(u.inventory.size()):
		var slot: Dictionary = u.inventory[i]
		var iid: String = String(slot["item_id"])
		var cnt: int = int(slot["count"])
		var meta: Dictionary = GameCatalog.ITEMS.get(iid, {})
		var ic := Color.html(String(meta.get("color", "#dddddd")))
		var pos := center + Vector2(0, -ts * 0.46 - float(i) * 14.0)
		draw_circle(pos, 6.5, ic)
		draw_string(font, pos + Vector2(-5, 4), String(meta.get("short", "?")), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color.BLACK)
		if cnt > 1:
			draw_string(font, pos + Vector2(6, 4), "x%d" % cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color.WHITE)
