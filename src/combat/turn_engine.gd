class_name TurnEngine
extends RefCounted
## 不思議のダンジョン型ターン処理エンジン（決定論的・内部処理と演出の完全分離 §10）

var state: GameState
var dungeon: DungeonManager
var rng := RandomNumberGenerator.new()
var events: Array = [] # 再生速度に関わらず同一内容の演出イベント列

const DIRS_8: Array = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]

func _init(game_state: GameState, dungeon_mgr: DungeonManager, seed_val: int = 20261228) -> void:
	state = game_state
	dungeon = dungeon_mgr
	rng.seed = seed_val
	state.rng_state = rng.state

func set_seed(seed_val: int) -> void:
	rng.seed = seed_val
	state.rng_state = rng.state

func sync_rng_from_state() -> void:
	rng.state = state.rng_state

func _emit(kind: String, msg: String = "", data: Dictionary = {}) -> void:
	var ev: Dictionary = {"kind": kind, "msg": msg}
	for k in data.keys():
		ev[k] = data[k]
	events.append(ev)

func step_action(action: Dictionary) -> Dictionary:
	## 1ターンの全処理を同期・決定論的に実行して結果とeventsを返す（§10）
	events.clear()
	if not state.king.alive:
		return {"ok": false, "king_dead": true, "events": events, "logs": ["王様は倒れている……"]}
	var action_type: String = String(action.get("type", "wait"))
	var king_moved_to_new_tile: bool = false
	var old_king_pos: Vector2i = state.king.pos
	var floor_changed: bool = false

	match action_type:
		"move":
			var dir: Vector2i = action.get("dir", Vector2i.ZERO)
			if dir != Vector2i.ZERO:
				state.king.facing = GameModels.SlimeUnit.dir_to_facing(dir, state.king.facing)
			var np: Vector2i = state.king.pos + dir
			if dir == Vector2i.ZERO:
				_emit("wait", "王様は様子を見た")
			elif not dungeon.current_floor.is_walkable(np):
				return {"ok": false, "king_dead": false, "events": [], "logs": ["壁で進めない"]}
			else:
				var enemy := dungeon.get_enemy_at(np)
				if enemy != null:
					_perform_attack(state.king, enemy, 1.0, "通常攻撃")
				else:
					var ally := dungeon.get_ally_at(np)
					if ally != null:
						# 王様と味方の位置交換（移動詰み防止 §28）
						_swap_units(state.king, ally, "王様は%sと位置を入れ替えた" % ally.name)
						dungeon.record_king_step(state.king.pos)
						king_moved_to_new_tile = true
					else:
						dungeon.update_occ_move(state.king.pos, np, state.king.uid)
						state.king.pos = np
						dungeon.record_king_step(np)
						king_moved_to_new_tile = (np != old_king_pos)
						_emit("move", "", {"uid": state.king.uid, "from": old_king_pos, "to": np, "is_king": true, "facing": state.king.facing})
		"wait":
			_emit("wait", "王様は待機した")
		"skill":
			var sid: String = String(action.get("skill_id", ""))
			if not _king_use_skill(sid):
				return {"ok": false, "king_dead": false, "events": [], "logs": ["そのスキルはクールダウン中です"]}
		"pickup":
			if not _try_pickup_ground(state.king):
				return {"ok": false, "king_dead": false, "events": [], "logs": ["拾えるアイテムがない（または所持枠が満杯）"]}
		"drop":
			var slot_idx: int = int(action.get("slot", 0))
			if state.king.inventory.is_empty():
				return {"ok": false, "king_dead": false, "events": [], "logs": ["置くアイテムを持っていない"]}
			var dropped: Dictionary = state.king.pop_item(slot_idx, -1)
			dungeon.current_floor.add_ground_item(state.king.pos, String(dropped["item_id"]), int(dropped["count"]), "GROUND")
			_emit("drop", "王様は%s x%d を足元に置いた" % [GameCatalog.get_item_name(String(dropped["item_id"])), int(dropped["count"])])
		"throw":
			var tdir: Vector2i = action.get("dir", Vector2i(1, 0))
			var slot_i: int = int(action.get("slot", 0))
			var qty: int = int(action.get("count", 1))
			if not _king_throw_item(tdir, slot_i, qty):
				return {"ok": false, "king_dead": false, "events": [], "logs": ["投げるアイテムを持っていない"]}
		"use_item":
			var use_slot: int = int(action.get("slot", 0))
			var res_use: Dictionary = _king_use_item(use_slot)
			if not bool(res_use["ok"]):
				return {"ok": false, "king_dead": false, "events": [], "logs": [res_use["msg"]]}
			floor_changed = bool(res_use.get("floor_changed", false))
		"stairs":
			var tile: int = dungeon.current_floor.get_tile(state.king.pos)
			if tile == 2:
				var r := dungeon.change_floor(1)
				_emit("floor", r["msg"])
				floor_changed = true
			elif tile == 3:
				var r2 := dungeon.change_floor(-1)
				if not bool(r2["ok"]):
					return {"ok": false, "king_dead": false, "events": [], "logs": [r2["msg"]]}
				_emit("floor", r2["msg"])
				floor_changed = true
			else:
				return {"ok": false, "king_dead": false, "events": [], "logs": ["ここには階段がない"]}
		_:
			_emit("wait", "王様は待機した")

	state.turn_count += 1
	_tick_unit_timers(state.king)
	if not floor_changed:
		_run_ally_turns()
		if king_moved_to_new_tile:
			_emerge_next_ally()
		_run_enemy_turns()
	for pmsg in state.process_facility_production():
		_emit("production", pmsg)
	state.rng_state = rng.state

	var logs: Array = []
	for ev in events:
		if String(ev["msg"]) != "":
			logs.append(String(ev["msg"]))
	return {
		"ok": true,
		"king_dead": not state.king.alive,
		"floor_changed": floor_changed,
		"events": events.duplicate(true),
		"logs": logs,
	}

func _tick_unit_timers(u: GameModels.SlimeUnit) -> void:
	if u.debuff_turns > 0:
		u.debuff_turns -= 1
	if u.buff_turns > 0:
		u.buff_turns -= 1
	var cd_keys: Array = u.skill_cooldowns.keys()
	for k in cd_keys:
		var rem: int = int(u.skill_cooldowns[k]) - 1
		if rem <= 0:
			u.skill_cooldowns.erase(k)
		else:
			u.skill_cooldowns[k] = rem

func _king_use_skill(skill_id: String = "") -> bool:
	var skills: Array = state.king.get_skills()
	if skills.is_empty():
		_emit("wait", "使える技がない")
		return true
	var skill: Dictionary = {}
	if skill_id != "":
		for s in skills:
			if String(s["id"]) == skill_id:
				skill = s
				break
	if skill.is_empty():
		# 既定は王者の号令（無ければ末尾スキル）
		for s in skills:
			if String(s["id"]) == "royal_order":
				skill = s
				break
		if skill.is_empty():
			skill = skills[skills.size() - 1]
	var sid: String = String(skill["id"])
	var cd_rem: int = int(state.king.skill_cooldowns.get(sid, 0))
	if cd_rem > 0:
		return false
	var cd_max: int = int(skill.get("cooldown", 0))
	if cd_max > 0:
		state.king.skill_cooldowns[sid] = cd_max + 1 # このターン末尾で-1されるため
	var kind: String = String(skill.get("kind", "attack"))
	var fx: String = String(skill.get("fx", "slash"))
	var rng_dist: int = int(skill.get("range", 2))

	match kind:
		"king_buff":
			# 王者の号令: 周囲味方＆王様にATK/DEFバフ(5T) + 最寄りの敵へ号令波
			state.king.buff_turns = 5
			var buffed: int = 1
			for u in state.get_effective_party():
				if u.emerged and _chebyshev(state.king.pos, u.pos) <= rng_dist + 2:
					u.buff_turns = 5
					buffed += 1
			_emit("skill_fx", "王者の号令！王様と仲間%d体の攻防が上昇！" % buffed, {"fx": fx, "from": state.king.pos, "to": state.king.pos, "radius": rng_dist})
			var t := _find_closest_enemy(state.king.pos, rng_dist)
			if t != null:
				_perform_attack(state.king, t, float(skill["power"]), String(skill["name"]), fx)
		"king_aoe":
			# 王冠の閃光: 射程内の全敵へ高威力王光攻撃
			var targets: Array = []
			for e in dungeon.current_floor.enemies:
				if e.alive and _chebyshev(state.king.pos, e.pos) <= rng_dist:
					targets.append(e)
			_emit("skill_fx", "王冠の閃光！周囲に黄金の光が迸る！" % [], {"fx": fx, "from": state.king.pos, "to": state.king.pos, "radius": rng_dist})
			if targets.is_empty():
				_emit("skill", "しかし届く敵がいなかった……")
			else:
				for e in targets:
					_perform_attack(state.king, e, float(skill["power"]), String(skill["name"]), fx)
		"king_heal":
			# 慈悲の勅命: 王様と周囲の生存同行スライムをまとめて回復
			var heal_base: int = maxi(18, state.king.level * 5 + 16)
			var healed_cnt: int = 0
			var before_k: int = state.king.hp
			state.king.hp = mini(state.king.max_hp, state.king.hp + heal_base)
			if state.king.hp > before_k:
				healed_cnt += 1
			_emit("skill_fx", "慈悲の勅命！王様と周囲の仲間が癒やされた！" % [], {"fx": "heal", "from": state.king.pos, "to": state.king.pos, "radius": rng_dist})
			_emit("heal", "", {"uid": state.king.uid, "amount": state.king.hp - before_k, "pos": state.king.pos, "facing": state.king.facing})
			for u in state.get_effective_party():
				if u.emerged and _chebyshev(state.king.pos, u.pos) <= rng_dist:
					var bu: int = u.hp
					u.hp = mini(u.max_hp, u.hp + heal_base)
					if u.hp > bu:
						healed_cnt += 1
					_emit("heal", "", {"uid": u.uid, "amount": u.hp - bu, "pos": u.pos, "facing": u.facing})
		_:
			var target := _find_closest_enemy(state.king.pos, rng_dist)
			if target == null:
				_emit("skill_fx", "王様は%sを放ったが対象がいない" % skill["name"], {"fx": fx, "from": state.king.pos, "to": state.king.pos, "radius": 1})
			else:
				_perform_attack(state.king, target, float(skill["power"]), String(skill["name"]), fx)
	return true

func _king_use_item(slot_idx: int) -> Dictionary:
	if slot_idx < 0 or slot_idx >= state.king.inventory.size():
		return {"ok": false, "msg": "アイテムを持っていない"}
	var slot: Dictionary = state.king.inventory[slot_idx]
	var iid: String = String(slot["item_id"])
	if iid == "return_crystal":
		state.king.pop_item(slot_idx, 1)
		var reg: Array = dungeon.return_to_kingdom()
		var extra: String = ""
		if not reg.is_empty():
			extra = " / 既知登録: " + ", ".join(reg.map(func(x): return GameCatalog.get_item_name(String(x))))
		_emit("return", "帰還の結晶で王国へ帰還した！" + extra)
		return {"ok": true, "floor_changed": true, "msg": "帰還成功"}
	var item_meta: Dictionary = GameCatalog.ITEMS.get(iid, {})
	if bool(item_meta.get("full_heal", false)):
		state.king.pop_item(slot_idx, 1)
		var before_f: int = state.king.hp
		state.king.hp = state.king.max_hp
		_emit("heal", "王様は%sを使いHPが全回復した（+%d）" % [GameCatalog.get_item_name(iid), state.king.hp - before_f], {"uid": state.king.uid, "amount": state.king.hp - before_f, "pos": state.king.pos})
		return {"ok": true, "msg": "全回復"}
	var heal_amt: int = int(item_meta.get("heal", 0))
	if heal_amt > 0:
		state.king.pop_item(slot_idx, 1)
		var before: int = state.king.hp
		state.king.hp = mini(state.king.max_hp, state.king.hp + heal_amt)
		_emit("heal", "王様は%sを使いHPが%d回復した" % [GameCatalog.get_item_name(iid), state.king.hp - before], {"uid": state.king.uid, "amount": state.king.hp - before, "pos": state.king.pos})
		return {"ok": true, "msg": "回復"}
	return {"ok": false, "msg": "%sはここでは使えない" % GameCatalog.get_item_name(iid)}

func _king_throw_item(dir: Vector2i, slot_idx: int, qty: int) -> bool:
	## 未知アイテムでも運搬スライムへ投げ渡せる（§16, §18）
	if slot_idx < 0 or slot_idx >= state.king.inventory.size() or dir == Vector2i.ZERO:
		return false
	state.king.facing = GameModels.SlimeUnit.dir_to_facing(dir, state.king.facing)
	var taken: Dictionary = state.king.pop_item(slot_idx, qty)
	if taken.is_empty():
		return false
	var iid: String = String(taken["item_id"])
	var cnt: int = int(taken["count"])
	var cur: Vector2i = state.king.pos
	var landed: Vector2i = cur
	for _step in range(6):
		var np: Vector2i = cur + dir
		if not dungeon.current_floor.is_walkable(np):
			break
		var ally := dungeon.get_ally_at(np)
		if ally != null:
			if ally.can_carry:
				var put: int = ally.add_item(iid, cnt)
				if put > 0:
					_emit("throw_catch", "%sが投げられた%s x%d を頭上でキャッチした！" % [ally.name, GameCatalog.get_item_name(iid), put], {"from": state.king.pos, "to": ally.pos, "uid": ally.uid, "item_id": iid, "facing": state.king.facing})
				var rem: int = cnt - put
				if rem > 0:
					dungeon.current_floor.add_ground_item(np, iid, rem, "GROUND")
					_emit("drop", "%sの枠が満杯で残りx%dが床に落ちた" % [ally.name, rem])
				return true
			# 非運搬味方はそのまま通過
			landed = np
			cur = np
			continue
		var enemy := dungeon.get_enemy_at(np)
		if enemy != null:
			var dmg: int = 3
			enemy.hp -= dmg
			_emit("throw_hit", "投げた%sが%sに命中！（%dダメージ）" % [GameCatalog.get_item_name(iid), enemy.name, dmg], {"from": state.king.pos, "to": enemy.pos, "pos": enemy.pos, "damage": dmg, "item_id": iid, "facing": state.king.facing})
			dungeon.current_floor.add_ground_item(np, iid, cnt, "GROUND")
			if enemy.hp <= 0:
				_handle_enemy_defeat(state.king, enemy)
			return true
		landed = np
		cur = np
	dungeon.current_floor.add_ground_item(landed, iid, cnt, "GROUND")
	_emit("throw_drop", "投げた%s x%d が床に落ちた" % [GameCatalog.get_item_name(iid), cnt], {"from": state.king.pos, "to": landed, "item_id": iid, "facing": state.king.facing})
	return true

func _try_pickup_ground(u: GameModels.SlimeUnit, known_only: bool = false) -> bool:
	var gidx: int = dungeon.current_floor.find_ground_item_idx(u.pos)
	if gidx == -1:
		return false
	var gi: Dictionary = dungeon.current_floor.ground_items[gidx]
	var iid: String = String(gi["item_id"])
	var cnt: int = int(gi["count"])
	if known_only and not state.is_item_known(iid):
		return false # 未知アイテムは運搬スライムが自発拾得しない（§18）
	var added: int = u.add_item(iid, cnt)
	if added <= 0:
		return false
	if added >= cnt:
		dungeon.current_floor.ground_items.remove_at(gidx)
	else:
		gi["count"] = cnt - added
	_emit("pickup", "%sは%s x%d を頭上に乗せた" % [u.name, GameCatalog.get_item_name(iid), added], {"uid": u.uid, "item_id": iid, "pos": u.pos})
	return true

func _run_ally_turns() -> void:
	## 同行隊列の順で1体ずつ順番に1回行動（集団戦術AI対応 §9, §10, §18, §27, §28）
	var party: Array = state.get_effective_party()
	for u in party:
		u.swapped_this_turn = false
	if party.is_empty():
		return
	var goals: Array = dungeon.get_goal_positions(party.size())
	var rank_map: Dictionary = {}
	for i in range(party.size()):
		rank_map[party[i].uid] = i
	var tactic: String = state.group_tactic

	for i in range(party.size()):
		var u: GameModels.SlimeUnit = party[i]
		if not u.alive or not u.emerged:
			continue
		if u.debuff_turns > 0:
			u.debuff_turns -= 1
		# ① 運搬スライムの既知アイテム自動拾得（足元 §18）
		if u.can_carry:
			_try_pickup_ground(u, true)
		# ② 回復支援AI（護衛時は範囲拡大）
		if u.species == "healer" or u.color == "white":
			if _try_ally_heal(u, 3 if tactic == "GUARD" else 2):
				continue
		# ③ 既知アイテムが隣接マスにあれば整列/バランス時は優先拾得（§18）
		if tactic in ["ALIGN", "BALANCE"] and u.can_carry and u.inventory.size() < u.max_slots and _try_carrier_step_to_known_item(u):
			continue
		# ④ 戦闘AI（整列優先時は隣接敵のみ自衛攻撃）
		if tactic != "ALIGN" or _find_closest_enemy(u.pos, 1) != null:
			if _try_ally_attack(u, tactic == "AGGRESSIVE"):
				continue
		# ⑤ 目標隊列に向けた自律整列・空きマス優先すれ違い・位置交換（§27, §28）
		var goal: Vector2i = goals[i]
		if tactic == "GUARD":
			goal = state.king.pos if _chebyshev(u.pos, state.king.pos) > 2 else goals[i]
		_step_ally_toward_goal(u, goal, i, rank_map, goals)

func _try_ally_heal(u: GameModels.SlimeUnit, heal_range: int = 2) -> bool:
	var best_target: GameModels.SlimeUnit = null
	if state.king.alive and state.king.hp < state.king.max_hp and _chebyshev(u.pos, state.king.pos) <= heal_range:
		best_target = state.king
	if best_target == null:
		return false
	u.facing = GameModels.SlimeUnit.dir_to_facing(best_target.pos - u.pos, u.facing)
	var skills: Array = u.get_skills()
	var heal_amt: int = maxi(8, u.level * 3 + 6)
	var sname: String = "ぷるぷるヒール"
	for sk in skills:
		if String(sk["kind"]) == "heal":
			sname = String(sk["name"])
			heal_amt = maxi(heal_amt, int(round(u.get_effective_atk() * float(sk["power"]) * 1.8)))
			break
	var before: int = best_target.hp
	best_target.hp = mini(best_target.max_hp, best_target.hp + heal_amt)
	_emit("heal", "%sの%s！%sのHPが%d回復" % [u.name, sname, best_target.name, best_target.hp - before], {"uid": u.uid, "target_uid": best_target.uid, "amount": best_target.hp - before, "pos": best_target.pos, "facing": u.facing})
	return true

func _try_ally_attack(u: GameModels.SlimeUnit, aggressive: bool = false) -> bool:
	var skills: Array = u.get_skills()
	var best_skill: Dictionary = {"name": "たいあたり", "kind": "attack", "power": 1.0, "range": 1}
	for sk in skills:
		if String(sk["kind"]) in ["attack", "debuff"]:
			if int(sk["range"]) > int(best_skill["range"]) or float(sk["power"]) > float(best_skill["power"]):
				best_skill = sk
	var target := _find_closest_enemy(u.pos, int(best_skill["range"]))
	if target != null:
		if String(best_skill["kind"]) == "debuff":
			target.debuff_turns = 3
		_perform_attack(u, target, float(best_skill["power"]), String(best_skill["name"]), String(best_skill.get("fx", "slash")))
		return true
	if aggressive:
		var chase := _find_closest_enemy(u.pos, 5)
		if chase != null:
			var cur_d: int = _manhattan(u.pos, chase.pos)
			var best_p: Vector2i = Vector2i(-1, -1)
			var best_d: int = cur_d
			for dv in DIRS_8:
				var np: Vector2i = u.pos + dv
				if dungeon.is_tile_empty(np):
					var nd: int = _manhattan(np, chase.pos)
					if nd < best_d:
						best_d = nd
						best_p = np
			if best_p.x >= 0:
				var old_p: Vector2i = u.pos
				u.facing = GameModels.SlimeUnit.dir_to_facing(best_p - old_p, u.facing)
				dungeon.update_occ_move(old_p, best_p, u.uid)
				u.pos = best_p
				_emit("move", "", {"uid": u.uid, "from": old_p, "to": best_p, "facing": u.facing})
				return true
	return false

func _try_carrier_step_to_known_item(u: GameModels.SlimeUnit) -> bool:
	for gi in dungeon.current_floor.ground_items:
		var iid: String = String(gi["item_id"])
		if not state.is_item_known(iid):
			continue
		if not u.can_accept_item(iid, 1):
			continue
		var ip: Vector2i = gi["pos"]
		if _chebyshev(u.pos, ip) == 1 and dungeon.is_tile_empty(ip):
			var old_p: Vector2i = u.pos
			u.facing = GameModels.SlimeUnit.dir_to_facing(ip - old_p, u.facing)
			dungeon.update_occ_move(old_p, ip, u.uid)
			u.pos = ip
			_emit("move", "", {"uid": u.uid, "from": old_p, "to": ip, "facing": u.facing})
			_try_pickup_ground(u, true)
			return true
	return false

func _step_ally_toward_goal(u: GameModels.SlimeUnit, goal: Vector2i, rank: int, rank_map: Dictionary, goals: Array) -> void:
	if u.pos == goal:
		return
	var cur_cheb: int = _chebyshev(u.pos, goal)
	var cur_manh: int = _manhattan(u.pos, goal)
	# 1. 空きマスを最優先で探索（重複通過を厳密に禁止 §28）
	var best_empty: Vector2i = Vector2i(-1, -1)
	var best_score: int = 999999
	for dv in DIRS_8:
		var np: Vector2i = u.pos + dv
		if not dungeon.is_tile_empty(np):
			continue
		var d_cheb: int = _chebyshev(np, goal)
		var d_manh: int = _manhattan(np, goal)
		if d_manh < cur_manh or d_cheb < cur_cheb:
			var sc: int = d_cheb * 20 + d_manh * 10 + (1 if (dv.x != 0 and dv.y != 0) else 0)
			if sc < best_score:
				best_score = sc
				best_empty = np
	if best_empty.x >= 0:
		var old_p: Vector2i = u.pos
		u.facing = GameModels.SlimeUnit.dir_to_facing(best_empty - old_p, u.facing)
		dungeon.update_occ_move(old_p, best_empty, u.uid)
		u.pos = best_empty
		_emit("move", "", {"uid": u.uid, "from": old_p, "to": best_empty, "facing": u.facing})
		return

	# 2. 直近で距離を縮める空きマスが無い場合、周囲の空きマスへ迂回移動（すれ違い優先・Swap禁止 §28）
	var best_detour: Vector2i = Vector2i(-1, -1)
	var best_detour_sc: int = 999999
	var goal_dir: Vector2i = (goal - u.pos)
	for dv in DIRS_8:
		var np2: Vector2i = u.pos + dv
		if not dungeon.is_tile_empty(np2):
			continue
		var d_manh2: int = _manhattan(np2, goal)
		var dot: int = dv.x * goal_dir.x + dv.y * goal_dir.y
		if d_manh2 <= cur_manh + 1 and dot >= 0:
			var sc2: int = d_manh2 * 10 - dot * 2
			if sc2 < best_detour_sc:
				best_detour_sc = sc2
				best_detour = np2
	if best_detour.x >= 0:
		var old_p2: Vector2i = u.pos
		u.facing = GameModels.SlimeUnit.dir_to_facing(best_detour - old_p2, u.facing)
		dungeon.update_occ_move(old_p2, best_detour, u.uid)
		u.pos = best_detour
		_emit("move", "", {"uid": u.uid, "from": old_p2, "to": best_detour, "facing": u.facing})
		return

	# 3. 周囲に利用可能な空きマスが無い場合のみ、隣接する未交換の味方と位置交換（Swap §28）
	for dv in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var np3: Vector2i = u.pos + dv
		var occ_id: int = dungeon.get_occ(np3)
		if occ_id <= 0 or occ_id == state.king.uid:
			continue
		var other: GameModels.SlimeUnit = state.get_slime(occ_id)
		if other == null or not other.alive or not other.emerged or other.swapped_this_turn:
			continue
		var other_rank: int = int(rank_map.get(other.uid, 999999))
		if other_rank >= goals.size():
			continue
		var other_goal: Vector2i = goals[other_rank]
		var before_sum: int = _manhattan(u.pos, goal) + _manhattan(other.pos, other_goal)
		var after_sum: int = _manhattan(other.pos, goal) + _manhattan(u.pos, other_goal)
		if after_sum < before_sum or (other_rank > rank and _manhattan(other.pos, goal) < _manhattan(u.pos, goal)):
			_swap_units(u, other, "")
			return

func _swap_units(a: GameModels.SlimeUnit, b: GameModels.SlimeUnit, msg: String) -> void:
	var pa: Vector2i = a.pos
	var pb: Vector2i = b.pos
	a.facing = GameModels.SlimeUnit.dir_to_facing(pb - pa, a.facing)
	b.facing = GameModels.SlimeUnit.dir_to_facing(pa - pb, b.facing)
	dungeon.update_occ_move(pa, pb, a.uid)
	dungeon.update_occ_move(pb, pa, b.uid)
	a.pos = pb
	b.pos = pa
	a.swapped_this_turn = true
	b.swapped_this_turn = true
	_emit("swap", msg, {"uid_a": a.uid, "uid_b": b.uid, "pos_a": pa, "pos_b": pb, "facing_a": a.facing, "facing_b": b.facing})

func _emerge_next_ally() -> void:
	## 王様が1マス移動するごとに同行スライムが1体ずつ出現（§4）
	while not dungeon.unemerged_queue.is_empty():
		var uid: int = int(dungeon.unemerged_queue.pop_front())
		var u: GameModels.SlimeUnit = state.get_slime(uid)
		if u == null or not u.alive or not u.can_accompany():
			continue
		var spawn: Vector2i = dungeon.entry_pos
		if not dungeon.is_tile_empty(spawn):
			var alt := dungeon.find_nearest_empty_tile(spawn)
			if alt.x >= 0:
				spawn = alt
			# 全マスが埋まる極端な過密時のみ同一マス重複を許容（§4, §28）
		u.pos = spawn
		u.facing = state.king.facing
		u.emerged = true
		dungeon._set_occ(spawn, u.uid)
		_emit("emerge", "", {"uid": u.uid, "pos": spawn, "facing": u.facing})
		return

func _run_enemy_turns() -> void:
	var enemies: Array = dungeon.current_floor.enemies.duplicate()
	for e in enemies:
		if not e.alive:
			continue
		if e.debuff_turns > 0:
			e.debuff_turns -= 1
		var target := _find_closest_ally_target(e.pos, 1)
		if target != null:
			_perform_attack(e, target, 1.0, "攻撃")
			if not state.king.alive:
				return
			continue
		var chase_target := _find_closest_ally_target(e.pos, 7)
		if chase_target != null:
			var cur_d: int = _manhattan(e.pos, chase_target.pos)
			var best_p: Vector2i = Vector2i(-1, -1)
			var best_d: int = cur_d
			for dv in DIRS_8:
				var np: Vector2i = e.pos + dv
				if dungeon.is_tile_empty(np):
					var nd: int = _manhattan(np, chase_target.pos)
					if nd < best_d:
						best_d = nd
						best_p = np
			if best_p.x >= 0:
				var old_p: Vector2i = e.pos
				e.facing = GameModels.SlimeUnit.dir_to_facing(best_p - old_p, e.facing)
				dungeon.update_occ_move(old_p, best_p, -e.uid)
				e.pos = best_p
				_emit("enemy_move", "", {"uid": e.uid, "from": old_p, "to": best_p, "facing": e.facing})

func _perform_attack(attacker: GameModels.SlimeUnit, defender: GameModels.SlimeUnit, power: float, skill_name: String, fx_kind: String = "slash") -> void:
	attacker.facing = GameModels.SlimeUnit.dir_to_facing(defender.pos - attacker.pos, attacker.facing)
	var scaled_atk: float = float(attacker.get_effective_atk()) * power
	var raw: float = maxf(scaled_atk * 0.12, scaled_atk - float(defender.get_effective_def()) * 0.5)
	var variance: int = rng.randi_range(-1, 2)
	var dmg: int = maxi(1, int(round(raw)) + variance)
	defender.hp -= dmg
	var def_is_ally: bool = (not defender.is_king and not dungeon.current_floor.enemies.has(defender))
	_emit("attack", "%sの%s！%sに%dダメージ" % [attacker.name, skill_name, defender.name, dmg], {
		"attacker_uid": attacker.uid, "defender_uid": defender.uid, "damage": dmg, "pos": defender.pos,
		"from": attacker.pos, "to": defender.pos, "fx": fx_kind,
		"facing": attacker.facing,
		"defender_hp": maxi(0, defender.hp), "defender_max_hp": defender.max_hp,
		"defender_is_ally": def_is_ally, "defender_limit": defender.limit_type,
	})
	if defender.hp <= 0:
		defender.hp = 0
		if defender.is_king:
			defender.alive = false
			_emit("king_dead", "スライム王は倒れた……！前回のセーブからやり直せます。")
		elif dungeon.current_floor.enemies.has(defender):
			_handle_enemy_defeat(attacker, defender)
		else:
			# 仲間スライムの永久ロスト（§5）
			defender.alive = false
			defender.emerged = false
			state.party_order.erase(defender.uid)
			dungeon.unemerged_queue.erase(defender.uid)
			dungeon.update_occ_move(defender.pos, Vector2i(-99, -99), defender.uid)
			_emit("ally_dead", "【ロスト】%sは力尽きた……（戻ってきません）" % defender.name, {"uid": defender.uid})

func _handle_enemy_defeat(killer: GameModels.SlimeUnit, enemy: GameModels.SlimeUnit) -> void:
	enemy.alive = false
	dungeon.update_occ_move(enemy.pos, Vector2i(-99, -99), -enemy.uid)
	if enemy.respawn_mode == "FIXED_ONCE" and enemy.spawn_uid != "":
		state.defeated_fixed_spawns[enemy.spawn_uid] = true # 復活しない（§21）
	state.gold += enemy.gold_reward
	var lv_up: int = killer.add_exp(enemy.exp_reward)
	var msg: String = "%sを倒した！（+%dEXP +%dG）" % [enemy.name, enemy.exp_reward, enemy.gold_reward]
	if lv_up > 0:
		msg += " %sはLv%dになった！" % [killer.name, killer.level]
	if not killer.is_king and state.king.alive:
		var k_up: int = state.king.add_exp(maxi(1, int(enemy.exp_reward / 4)))
		if k_up > 0:
			msg += " 王様はLv%dになった！" % state.king.level
	state.total_kills += 1
	_emit("enemy_dead", msg, {"uid": enemy.uid, "pos": enemy.pos})

	# 通常ドロップ
	if not enemy.drops.is_empty() and rng.randf() < 0.55:
		var d_id: String = String(enemy.drops[rng.randi_range(0, enemy.drops.size() - 1)])
		if GameCatalog.is_source_allowed(d_id, "DROP"):
			dungeon.current_floor.add_ground_item(enemy.pos, d_id, 1, "DROP")
			_emit("loot", "%sは%sを落とした" % [enemy.name, GameCatalog.get_item_name(d_id)])

	# 特殊ドロップ（限定素材 SPECIAL_DROP §14）
	if not enemy.special_drop.is_empty():
		var req_c: String = String(enemy.special_drop.get("require_color", ""))
		var ok_cond: bool = (req_c == "" or killer.color == req_c)
		if ok_cond and rng.randf() < float(enemy.special_drop.get("chance", 0.0)):
			var s_id: String = String(enemy.special_drop["item_id"])
			if GameCatalog.is_source_allowed(s_id, "SPECIAL_DROP"):
				dungeon.current_floor.add_ground_item(enemy.pos, s_id, 1, "SPECIAL_DROP")
				_emit("special_loot", "希少ドロップ！%sが落ちた！" % GameCatalog.get_item_name(s_id))

	# スライム系モンスターの確率加入（レベル引き継ぎ＋Lv99上限＋最後尾追加 §6, §24, §25）
	if enemy.is_slime and state.can_acquire_archetype(enemy.archetype_id):
		if rng.randf() < enemy.recruit_rate:
			var join_lv: int = mini(enemy.level, GameCatalog.MAX_ALLY_LEVEL)
			var joined := state.recruit_slime(enemy.archetype_id, join_lv, "", true)
			if joined != null:
				if dungeon.is_tile_empty(enemy.pos):
					joined.pos = enemy.pos
					joined.emerged = true
					dungeon._set_occ(enemy.pos, joined.uid)
				else:
					var alt := dungeon.find_nearest_empty_tile(enemy.pos)
					if alt.x >= 0:
						joined.pos = alt
						joined.emerged = true
						dungeon._set_occ(alt, joined.uid)
					else:
						joined.emerged = false
						dungeon.unemerged_queue.append(joined.uid)
				state.total_recruits += 1
				_emit("recruit", "仲間加入！%s(Lv%d)が隊列の最後尾に加わった！" % [joined.name, joined.level], {"uid": joined.uid})

func _find_closest_enemy(origin: Vector2i, max_range: int) -> GameModels.SlimeUnit:
	var best: GameModels.SlimeUnit = null
	var best_d: int = 999999
	for e in dungeon.current_floor.enemies:
		if not e.alive:
			continue
		var d: int = _chebyshev(origin, e.pos)
		if d <= max_range and d < best_d:
			best_d = d
			best = e
	return best

func _find_closest_ally_target(origin: Vector2i, max_range: int) -> GameModels.SlimeUnit:
	var best: GameModels.SlimeUnit = null
	var best_d: int = 999999
	if state.king.alive:
		var kd: int = _chebyshev(origin, state.king.pos)
		if kd <= max_range:
			best_d = kd
			best = state.king
	for u in state.slimes:
		if not u.alive or not u.emerged or not u.can_accompany():
			continue
		var d: int = _chebyshev(origin, u.pos)
		if d <= max_range and d < best_d:
			best_d = d
			best = u
	return best

func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)
