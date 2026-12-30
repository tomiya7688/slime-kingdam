extends SceneTree
## バランス自動検証スクリプト（headless実行: godot --headless -s res://scripts/sim_balance.gd）
## 序盤〜dimentia 100F/500Fの敵ステータスと、単体/軍団/王者の号令バフ時の戦闘目安を確認する。

func _init() -> void:
	print("=== スライムの王国 バランスシミュレーション ===")
	var scenarios := [
		{"label": "meadow 1F (序盤)", "dungeon": "meadow", "floor": 1, "enemy_arch": "green_slime", "ally_lv": 1, "ally_count": 1},
		{"label": "meadow 5F (序盤終)", "dungeon": "meadow", "floor": 5, "enemy_arch": "goblin", "ally_lv": 5, "ally_count": 3},
		{"label": "mine 6F (中盤)", "dungeon": "mine_dungeon", "floor": 6, "enemy_arch": "orc_warrior", "ally_lv": 12, "ally_count": 8},
		{"label": "dimentia 50F", "dungeon": "dimentia", "floor": 50, "enemy_arch": "stone_golem", "ally_lv": 25, "ally_count": 20},
		{"label": "dimentia 100F", "dungeon": "dimentia", "floor": 100, "enemy_arch": "flame_drake", "ally_lv": 50, "ally_count": 30},
		{"label": "dimentia 200F", "dungeon": "dimentia", "floor": 200, "enemy_arch": "abyss_lord", "ally_lv": 99, "ally_count": 50},
		{"label": "dimentia 500F", "dungeon": "dimentia", "floor": 500, "enemy_arch": "abyss_lord", "ally_lv": 99, "ally_count": 100},
	]
	for sc in scenarios:
		var d: Dictionary = GameCatalog.get_dungeon_by_id(String(sc["dungeon"]))
		var elv: int = GameCatalog.calc_enemy_level(d, int(sc["floor"]))
		var enemy := GameModels.create_from_archetype(9000, String(sc["enemy_arch"]), elv, "", true)
		var ally := GameModels.create_from_archetype(100, "fire_knight", int(sc["ally_lv"]), "", false)
		var n: int = int(sc["ally_count"])
		var atk_f: float = float(ally.get_effective_atk())
		var ally_dmg: int = maxi(1, int(round(maxf(atk_f * 0.12, atk_f - float(enemy.def) * 0.5))))
		var buff_atk: float = atk_f * 1.30
		var buff_dmg: int = maxi(1, int(round(maxf(buff_atk * 0.12, buff_atk - float(enemy.def) * 0.5))))
		var enemy_dmg: int = maxi(1, int(round(maxf(float(enemy.get_effective_atk()) * 0.12, float(enemy.get_effective_atk()) - float(ally.def) * 0.5))))
		var ttk: int = int(ceil(float(enemy.max_hp) / float(maxi(1, ally_dmg * mini(n, 4)))))
		var ttk_buff: int = int(ceil(float(enemy.max_hp) / float(maxi(1, buff_dmg * mini(n, 4)))))
		var hits_to_die: int = int(ceil(float(ally.max_hp) / float(maxi(1, enemy_dmg))))
		print("  %-18s | 敵Lv%3d HP:%4d DEF:%3d | 撃破:%2dT (号令:%2dT) | 前衛耐久:%2d発" % [
			String(sc["label"]), elv, enemy.max_hp, enemy.def, ttk, ttk_buff, hits_to_die
		])
	print("=== シミュレーション完了 ===")
	quit(0)
