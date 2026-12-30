class_name GameCatalog
extends RefCounted
## マスタデータ定義（色・種族・技・入手制限・素材・スタック上限・限定経路・施設・クエスト・ダンジョン）

const MAX_ALLY_LEVEL: int = 99
const MAX_PARTY_FOLLOW: int = 5000

const COLOR_INFO: Dictionary = {
	"green": {"label": "緑", "hex": "#45c466", "element": "自然"},
	"red": {"label": "赤", "hex": "#e85445", "element": "火炎"},
	"blue": {"label": "青", "hex": "#4198f5", "element": "水氷"},
	"yellow": {"label": "黄", "hex": "#f2c94c", "element": "雷"},
	"white": {"label": "白", "hex": "#eef3f8", "element": "回復支援"},
	"black": {"label": "黒", "hex": "#463d58", "element": "闇弱体"},
	"silver": {"label": "銀", "hex": "#b7c4d6", "element": "鋼鉄"},
	"gold": {"label": "金", "hex": "#ffcf40", "element": "王光"},
}

const SPECIES_INFO: Dictionary = {
	"king": {"label": "キング", "role": "王様", "can_carry": true},
	"normal": {"label": "ノーマル", "role": "バランス", "can_carry": false},
	"carrier": {"label": "キャリア", "role": "運搬", "can_carry": true},
	"warrior": {"label": "ウォリアー", "role": "戦闘", "can_carry": false},
	"mage": {"label": "メイジ", "role": "攻撃術", "can_carry": false},
	"healer": {"label": "ヒーラー", "role": "回復支援", "can_carry": false},
	"metal": {"label": "メタル", "role": "防御", "can_carry": false},
	"royal_guard": {"label": "ロイヤルガード", "role": "精鋭", "can_carry": false},
	"prism": {"label": "プリズム", "role": "特殊", "can_carry": false},
	"monster": {"label": "モンスター", "role": "非スライム", "can_carry": false},
}

## limit_type: "UNLIMITED" / "FINITE" / "UNIQUE"
const MONSTERS: Dictionary = {
	"green_slime": {
		"name": "グリーンスライム", "is_slime": true, "species": "normal", "color": "green",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.50,
		"base_hp": 18, "base_atk": 6, "base_def": 3, "exp": 8, "gold": 5, "drops": ["herb", "seed"],
	},
	"blue_slime": {
		"name": "ブルースライム", "is_slime": true, "species": "mage", "color": "blue",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.35,
		"base_hp": 20, "base_atk": 8, "base_def": 3, "exp": 11, "gold": 7, "drops": ["herb", "ice_crystal"],
	},
	"carrier_slime": {
		"name": "ハコビスライム", "is_slime": true, "species": "carrier", "color": "green",
		"can_carry": true, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.30,
		"base_hp": 16, "base_atk": 4, "base_def": 4, "exp": 10, "gold": 6, "drops": ["branch", "seed"],
	},
	"fire_knight": {
		"name": "ファイアナイト", "is_slime": true, "species": "warrior", "color": "red",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.20,
		"base_hp": 28, "base_atk": 11, "base_def": 5, "exp": 18, "gold": 12, "drops": ["fire_ore", "iron_ore"],
	},
	"heal_slime": {
		"name": "ヒールスライム", "is_slime": true, "species": "healer", "color": "white",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.18,
		"base_hp": 22, "base_atk": 5, "base_def": 5, "exp": 15, "gold": 10, "drops": ["herb"],
	},
	"thunder_slime": {
		"name": "サンダースライム", "is_slime": true, "species": "mage", "color": "yellow",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.15,
		"base_hp": 21, "base_atk": 12, "base_def": 3, "exp": 19, "gold": 13, "drops": ["stone", "iron_ore"],
	},
	"shadow_slime": {
		"name": "シャドウスライム", "is_slime": true, "species": "mage", "color": "black",
		"can_carry": false, "limit_type": "FINITE", "max_acquire": 5, "recruit_rate": 0.12,
		"base_hp": 30, "base_atk": 13, "base_def": 6, "exp": 28, "gold": 20, "drops": ["stone"],
		"special_drop": {"item_id": "magic_crystal", "chance": 0.25, "require_color": ""},
	},
	"king_carrier": {
		"name": "キングキャリア", "is_slime": true, "species": "carrier", "color": "blue",
		"can_carry": true, "limit_type": "FINITE", "max_acquire": 5, "recruit_rate": 0.12,
		"base_hp": 34, "base_atk": 8, "base_def": 8, "exp": 26, "gold": 18, "drops": ["big_log", "iron_ore"],
	},
	"metal_slime": {
		"name": "メタルスライム", "is_slime": true, "species": "metal", "color": "silver",
		"can_carry": false, "limit_type": "FINITE", "max_acquire": 3, "recruit_rate": 0.05,
		"base_hp": 20, "base_atk": 10, "base_def": 18, "exp": 60, "gold": 45, "drops": ["iron_ore"],
		"special_drop": {"item_id": "magic_crystal", "chance": 0.45, "require_color": ""},
	},
	"golden_slime": {
		"name": "ゴールデンスライム", "is_slime": true, "species": "royal_guard", "color": "gold",
		"can_carry": false, "limit_type": "UNIQUE", "max_acquire": 1, "recruit_rate": 0.25,
		"base_hp": 50, "base_atk": 16, "base_def": 12, "exp": 120, "gold": 150, "drops": ["iron_ore"],
		"special_drop": {"item_id": "magic_crystal", "chance": 1.0, "require_color": ""},
	},
	"ancient_slime": {
		"name": "エンシェントスライム", "is_slime": true, "species": "royal_guard", "color": "silver",
		"can_carry": false, "limit_type": "UNIQUE", "max_acquire": 1, "recruit_rate": 1.0,
		"base_hp": 72, "base_atk": 18, "base_def": 13, "exp": 160, "gold": 180, "drops": ["stone"],
		"special_drop": {"item_id": "magic_crystal", "chance": 1.0, "require_color": ""},
	},
	"prism_slime": {
		"name": "プリズムスライム", "is_slime": true, "species": "prism", "color": "white",
		"can_carry": false, "limit_type": "UNIQUE", "max_acquire": 1, "recruit_rate": 0.30,
		"base_hp": 60, "base_atk": 17, "base_def": 11, "exp": 140, "gold": 120, "drops": ["ice_crystal", "fire_ore"],
		"special_drop": {"item_id": "magic_crystal", "chance": 1.0, "require_color": ""},
	},
	# 非スライム系モンスター（仲間にならない）
	"goblin": {
		"name": "ゴブリン", "is_slime": false, "species": "monster", "color": "green",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 20, "base_atk": 7, "base_def": 3, "exp": 10, "gold": 8, "drops": ["branch", "stone"],
	},
	"cave_bat": {
		"name": "ケイブバット", "is_slime": false, "species": "monster", "color": "black",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 16, "base_atk": 8, "base_def": 2, "exp": 12, "gold": 9, "drops": ["herb"],
	},
	"orc_warrior": {
		"name": "オーク戦士", "is_slime": false, "species": "monster", "color": "red",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 36, "base_atk": 13, "base_def": 6, "exp": 24, "gold": 18, "drops": ["iron_ore", "big_log"],
	},
	"stone_golem": {
		"name": "ストーンゴーレム", "is_slime": false, "species": "monster", "color": "silver",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 52, "base_atk": 14, "base_def": 10, "exp": 36, "gold": 25, "drops": ["stone", "iron_ore"],
		"special_drop": {"item_id": "magic_crystal", "chance": 0.35, "require_color": ""},
	},
	"flame_drake": {
		"name": "フレイムドレイク", "is_slime": false, "species": "monster", "color": "red",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 68, "base_atk": 19, "base_def": 9, "exp": 58, "gold": 48, "drops": ["fire_ore"],
		"special_drop": {"item_id": "magic_crystal", "chance": 0.50, "require_color": ""},
	},
	"abyss_lord": {
		"name": "アビスロード", "is_slime": false, "species": "monster", "color": "black",
		"can_carry": false, "limit_type": "UNLIMITED", "max_acquire": 0, "recruit_rate": 0.0,
		"base_hp": 110, "base_atk": 24, "base_def": 14, "exp": 120, "gold": 100, "drops": ["fire_ore", "ice_crystal"],
		"special_drop": {"item_id": "magic_crystal", "chance": 1.0, "require_color": ""},
	},
}

const ITEMS: Dictionary = {
	"seed": {
		"name": "たね", "short": "種", "max_stack": 20, "price": 5, "heal": 0,
		"color": "#a8d86b", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST", "SHOP"],
		"desc": "農場で育つ軽いたね。",
	},
	"herb": {
		"name": "やくそう", "short": "草", "max_stack": 10, "price": 15, "heal": 30,
		"color": "#55df7b", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST", "SHOP"],
		"desc": "HPを30回復する。",
	},
	"branch": {
		"name": "木の枝", "short": "枝", "max_stack": 5, "price": 8, "heal": 0,
		"color": "#b98552", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST"],
		"desc": "建築や工作に使う枝。",
	},
	"stone": {
		"name": "石材", "short": "石", "max_stack": 5, "price": 10, "heal": 0,
		"color": "#9ca6b2", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST"],
		"desc": "丈夫な建築用の石。",
	},
	"iron_ore": {
		"name": "鉄鉱石", "short": "鉄", "max_stack": 3, "price": 25, "heal": 0,
		"color": "#7b8ca3", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST"],
		"desc": "鍛冶や合成に使う鉱石。",
	},
	"ice_crystal": {
		"name": "氷結晶", "short": "氷", "max_stack": 3, "price": 40, "heal": 0,
		"color": "#7de2ff", "allowed_sources": ["GROUND", "DROP", "QUEST"],
		"desc": "冷気を宿した結晶。",
	},
	"fire_ore": {
		"name": "火炎鉱石", "short": "炎", "max_stack": 3, "price": 45, "heal": 0,
		"color": "#ff7a48", "allowed_sources": ["GROUND", "DROP", "QUEST"],
		"desc": "熱を帯びた赤い鉱石。",
	},
	"big_log": {
		"name": "大きな丸太", "short": "木", "max_stack": 1, "price": 30, "heal": 0,
		"color": "#8a562c", "allowed_sources": ["GROUND", "DROP", "PRODUCTION", "QUEST"],
		"desc": "重くて1枠に1本しか運べない。",
	},
	# 限定素材（§14）
	"magic_crystal": {
		"name": "魔力結晶", "short": "魔", "max_stack": 3, "price": 0, "heal": 0,
		"color": "#c97aff", "allowed_sources": ["SPECIAL_DROP"],
		"desc": "【特殊ドロップ限定】希少敵が落とす魔力の結晶。",
	},
	"royal_crest": {
		"name": "王家の紋章片", "short": "紋", "max_stack": 5, "price": 0, "heal": 0,
		"color": "#ffd85a", "allowed_sources": ["QUEST_ONLY"],
		"desc": "【クエスト限定】素材収集クエストの報酬でのみ入手。",
	},
	"catalyst": {
		"name": "特殊触媒", "short": "触", "max_stack": 3, "price": 80, "heal": 0,
		"color": "#44e2d3", "allowed_sources": ["SHOP_ONLY"],
		"desc": "【購入限定】商店でのみ購入可能な合成触媒。",
	},
	"magic_alloy": {
		"name": "魔力合金", "short": "合", "max_stack": 1, "price": 0, "heal": 0,
		"color": "#f4a2ff", "allowed_sources": ["SYNTHESIS_ONLY"],
		"desc": "【合成限定】鍛冶合成ミニゲームでのみ生成可能。",
	},
	"elixir_drop": {
		"name": "聖霊の雫", "short": "雫", "max_stack": 3, "price": 0, "heal": 9999, "full_heal": true,
		"color": "#80ffea", "allowed_sources": ["SYNTHESIS_ONLY"],
		"desc": "【合成限定】鍛冶合成所Lv2で精錬可能。HPを全回復する。",
	},
	# dimentia 帰還用アイテム（§23）
	"return_crystal": {
		"name": "帰還の結晶", "short": "帰", "max_stack": 1, "price": 60, "heal": 0,
		"color": "#6be8ff", "allowed_sources": ["SHOP_ONLY", "QUEST_ONLY"],
		"desc": "ダンジョン（dimentia含む）から王国へ帰還する。",
	},
}

const SHOP_ITEMS: Array = ["herb", "seed", "catalyst", "return_crystal"]

const RECIPES: Array = [
	{
		"id": "synth_magic_alloy",
		"name": "魔力合金の精錬",
		"output_item": "magic_alloy",
		"output_count": 1,
		"ingredients": {"iron_ore": 3, "magic_crystal": 1, "catalyst": 1},
		"source": "SYNTHESIS_ONLY",
		"min_smithy_level": 1,
	},
	{
		"id": "synth_elixir_drop",
		"name": "聖霊の雫の調合",
		"output_item": "elixir_drop",
		"output_count": 1,
		"ingredients": {"herb": 5, "magic_crystal": 1, "catalyst": 1},
		"source": "SYNTHESIS_ONLY",
		"min_smithy_level": 2,
	},
]

const FACILITIES: Dictionary = {
	"house": {
		"name": "民家", "kind": "home", "pos": Vector2i(4, 3), "prod_item": "", "color": "#d49a6a",
		"max_level": 5, "base_cost": {"branch": 3, "stone": 2}, "base_gold": 60,
		"desc": "居住登録した仲間に最大HPボーナスと出発/帰還時の全回復を付与。",
	},
	"farm": {
		"name": "農場", "kind": "work", "pos": Vector2i(10, 3), "prod_item": "herb", "minigame": "farm", "color": "#67b855",
		"max_level": 5, "base_cost": {"branch": 3, "seed": 4}, "base_gold": 50,
		"desc": "配置でやくそうを生産。Lv上昇で生産速度と収穫量アップ。",
	},
	"mine": {
		"name": "鉱山", "kind": "work", "pos": Vector2i(15, 3), "prod_item": "iron_ore", "minigame": "mine", "color": "#7c8899",
		"max_level": 5, "base_cost": {"stone": 4, "branch": 2}, "base_gold": 80,
		"desc": "配置で鉄鉱石を生産。Lv上昇で生産速度と採掘量アップ。",
	},
	"lumber": {
		"name": "木こり小屋", "kind": "work", "pos": Vector2i(4, 10), "prod_item": "branch", "minigame": "lumber", "color": "#9b6b43",
		"max_level": 5, "base_cost": {"branch": 4, "stone": 2}, "base_gold": 50,
		"desc": "配置で木の枝を生産。ミニゲームで枝と大きな丸太を獲得。",
	},
	"smithy": {
		"name": "鍛冶合成所", "kind": "work", "pos": Vector2i(10, 10), "prod_item": "stone", "minigame": "smithy", "color": "#c95b42",
		"max_level": 5, "base_cost": {"stone": 4, "iron_ore": 2}, "base_gold": 120,
		"desc": "限定素材の合成所。Lv2で聖霊の雫のレシピを解放。",
	},
	"shop": {
		"name": "商店", "kind": "shop", "pos": Vector2i(15, 10), "prod_item": "", "color": "#e2b842",
		"max_level": 5, "base_cost": {"big_log": 1, "stone": 3}, "base_gold": 100,
		"desc": "購入限定の特殊触媒・帰還の結晶などを扱う。",
	},
	"barrack": {
		"name": "訓練所", "kind": "work", "pos": Vector2i(10, 13), "prod_item": "", "color": "#5878c4",
		"max_level": 5, "base_cost": {"big_log": 1, "iron_ore": 2}, "base_gold": 90,
		"desc": "配置中のスライムが毎ターンEXPを得て成長（Lv99上限）。",
	},
}

const QUESTS: Array = [
	{
		"id": "q_herb_1", "title": "薬草の補充", "repeatable": true,
		"req": {"herb": 3}, "reward_gold": 60, "reward_items": {"royal_crest": 1},
		"reward_king_slots": 0, "desc": "やくそう3個を納品して王家の紋章片を得る。",
	},
	{
		"id": "q_branch_stone", "title": "民家の増築資材", "repeatable": false,
		"req": {"branch": 4, "stone": 3}, "reward_gold": 120,
		"reward_items": {"royal_crest": 2, "return_crystal": 1},
		"reward_king_slots": 2, "desc": "枝4・石材3を納品。王様の所持枠が2に拡張！",
	},
	{
		"id": "q_seed_garden", "title": "王立薬園の種まき", "repeatable": true,
		"req": {"seed": 8}, "reward_gold": 70,
		"reward_items": {"royal_crest": 1},
		"reward_king_slots": 0, "desc": "たね8個を納品して王家の紋章片と報酬金を得る。",
	},
	{
		"id": "q_lumber_bridge", "title": "城門の補修丸太", "repeatable": false,
		"req": {"big_log": 2, "branch": 5}, "reward_gold": 160,
		"reward_items": {"royal_crest": 2, "return_crystal": 1},
		"reward_king_slots": 0, "desc": "大きな丸太2・木の枝5を納品する。",
	},
	{
		"id": "q_iron_alloy", "title": "王国の魔力兵装", "repeatable": false,
		"req": {"iron_ore": 4, "magic_crystal": 1}, "reward_gold": 250,
		"reward_items": {"royal_crest": 3, "return_crystal": 2},
		"reward_king_slots": 3, "desc": "鉄鉱石4・魔力結晶1を納品。王様の所持枠が3に拡張！",
	},
	{
		"id": "q_elem_crystals", "title": "二属性鉱物の調査", "repeatable": false,
		"req": {"ice_crystal": 3, "fire_ore": 3}, "reward_gold": 320,
		"reward_items": {"royal_crest": 3, "return_crystal": 2},
		"reward_king_slots": 0, "desc": "氷結晶3・火炎鉱石3を納品して探索を加速させる。",
	},
	{
		"id": "q_alloy_proof", "title": "魔力合金の献上", "repeatable": false,
		"req": {"magic_alloy": 1}, "reward_gold": 500,
		"reward_items": {"royal_crest": 5, "return_crystal": 3},
		"reward_king_slots": 0, "desc": "合成限定の魔力合金を納品する。",
	},
	{
		"id": "q_dimentia_prep", "title": "dimentia遠征準備", "repeatable": false,
		"req": {"elixir_drop": 1, "royal_crest": 4}, "reward_gold": 800,
		"reward_items": {"return_crystal": 5},
		"reward_king_slots": 0, "desc": "聖霊の雫1・王家の紋章片4を納品し帰還の結晶を大量確保。",
	},
]

static func is_source_allowed(item_id: String, source: String) -> bool:
	if not ITEMS.has(item_id):
		return false
	var allowed: Array = ITEMS[item_id]["allowed_sources"]
	return allowed.has(source)

static func get_item_max_stack(item_id: String) -> int:
	if not ITEMS.has(item_id):
		return 1
	return int(ITEMS[item_id]["max_stack"])

static func get_item_name(item_id: String) -> String:
	if not ITEMS.has(item_id):
		return item_id
	return String(ITEMS[item_id]["name"])

static func get_color_label(color_id: String) -> String:
	return String(COLOR_INFO.get(color_id, {"label": color_id})["label"])

static func get_color_value(color_id: String) -> Color:
	return Color.html(String(COLOR_INFO.get(color_id, {"hex": "#45c466"})["hex"]))

static func get_species_label(species_id: String) -> String:
	return String(SPECIES_INFO.get(species_id, {"label": species_id})["label"])

static func get_skills_for(species_id: String, color_id: String, level: int) -> Array:
	## 色×種族×レベルに応じた習得技リストを返す（§6）
	var skills: Array = []
	match color_id:
		"green":
			skills.append({"id": "leaf_strike", "name": "リーフアタック", "kind": "attack", "fx": "slash", "power": 1.25, "range": 1})
			if level >= 5:
				skills.append({"id": "nature_breeze", "name": "緑のそよ風", "kind": "heal", "fx": "heal", "power": 0.6, "range": 1})
		"red":
			skills.append({"id": "ember", "name": "ひのこ", "kind": "attack", "fx": "fire", "power": 1.35, "range": 2})
			if level >= 8:
				skills.append({"id": "flame_wave", "name": "火炎波", "kind": "attack", "fx": "fire", "power": 1.7, "range": 2})
		"blue":
			skills.append({"id": "ice_shard", "name": "アイスシャード", "kind": "attack", "fx": "ice", "power": 1.3, "range": 2})
			if level >= 8:
				skills.append({"id": "aqua_guard", "name": "水幕", "kind": "heal", "fx": "heal", "power": 0.7, "range": 1})
		"yellow":
			skills.append({"id": "spark", "name": "スパーク", "kind": "attack", "fx": "thunder", "power": 1.35, "range": 2})
		"white":
			skills.append({"id": "slime_heal", "name": "ぷるぷるヒール", "kind": "heal", "fx": "heal", "power": 1.0, "range": 2})
		"black":
			skills.append({"id": "dark_mist", "name": "ダークミスト", "kind": "debuff", "fx": "dark", "power": 1.15, "range": 2})
		"silver":
			skills.append({"id": "iron_tackle", "name": "鋼体タックル", "kind": "attack", "fx": "slash", "power": 1.3, "range": 1})
		"gold":
			skills.append({"id": "royal_ray", "name": "ロイヤルレイ", "kind": "attack", "fx": "royal_ray", "power": 1.65, "range": 2})
	# 種族固有技
	match species_id:
		"king":
			# 王様固有スキル3種（号令バフ・範囲王光・範囲回復）
			skills.append({"id": "royal_order", "name": "王者の号令", "kind": "king_buff", "fx": "royal_order", "power": 1.4, "range": 3, "cooldown": 4})
			skills.append({"id": "crown_flare", "name": "王冠の閃光", "kind": "king_aoe", "fx": "crown_flare", "power": 1.75, "range": 3, "cooldown": 5})
			skills.append({"id": "royal_mend", "name": "慈悲の勅命", "kind": "king_heal", "fx": "heal", "power": 1.2, "range": 3, "cooldown": 5})
		"carrier":
			skills.append({"id": "sturdy_dash", "name": "しっかり運搬", "kind": "attack", "fx": "slash", "power": 1.05, "range": 1})
		"warrior":
			skills.append({"id": "power_slash", "name": "パワースラッシュ", "kind": "attack", "fx": "slash", "power": 1.55, "range": 1})
		"mage":
			skills.append({"id": "arcane_bolt", "name": "魔弾", "kind": "attack", "fx": "thunder", "power": 1.45, "range": 3})
		"healer":
			skills.append({"id": "high_heal", "name": "王国ヒール", "kind": "heal", "fx": "heal", "power": 1.35, "range": 2})
		"metal":
			skills.append({"id": "metal_bash", "name": "メタルクラッシュ", "kind": "attack", "fx": "slash", "power": 1.4, "range": 1})
		"royal_guard":
			skills.append({"id": "guard_strike", "name": "近衛の一撃", "kind": "attack", "fx": "royal_ray", "power": 1.7, "range": 1})
		"prism":
			skills.append({"id": "prism_burst", "name": "プリズムバースト", "kind": "attack", "fx": "crown_flare", "power": 1.8, "range": 3})
	return skills

static func get_dungeons() -> Array:
	## 目標30個規模＋無限ダンジョン dimentia（§22, §23）
	var list: Array = [
		{
			"id": "meadow", "name": "始まりの草原", "group": "序盤", "mode": "RANDOM",
			"floors": 5, "is_infinite": false, "base_level": 1, "level_step": 1,
			"width": 24, "height": 18, "enemy_count": 8,
			"pool": ["green_slime", "carrier_slime", "goblin"],
			"items": ["herb", "seed", "branch"],
		},
		{
			"id": "forest", "name": "深緑の森", "group": "序盤", "mode": "RANDOM",
			"floors": 8, "is_infinite": false, "base_level": 3, "level_step": 1,
			"width": 26, "height": 18, "enemy_count": 11,
			"pool": ["green_slime", "carrier_slime", "blue_slime", "goblin", "cave_bat"],
			"items": ["herb", "branch", "big_log", "seed"],
		},
		{
			"id": "ancient_shrine", "name": "古代の祠", "group": "ストーリー", "mode": "FIXED",
			"floors": 3, "is_infinite": false, "base_level": 5, "level_step": 2,
			"width": 20, "height": 15, "enemy_count": 7,
			"pool": ["blue_slime", "heal_slime", "goblin"],
			"items": ["stone", "herb", "iron_ore"],
			"fixed_spawns": {
				1: [
					{"spawn_uid": "shrine_f1_ancient", "archetype": "ancient_slime", "level": 6, "pos": Vector2i(15, 3), "respawn_mode": "FIXED_ONCE"},
					{"spawn_uid": "shrine_f1_respawn_1", "archetype": "green_slime", "level": 4, "pos": Vector2i(10, 7), "respawn_mode": "RESPAWN_ON_REENTRY"},
					{"spawn_uid": "shrine_f1_respawn_2", "archetype": "goblin", "level": 5, "pos": Vector2i(13, 11), "respawn_mode": "RESPAWN_ON_REENTRY"},
				],
				2: [
					{"spawn_uid": "shrine_f2_metal", "archetype": "metal_slime", "level": 8, "pos": Vector2i(14, 5), "respawn_mode": "FIXED_ONCE"},
					{"spawn_uid": "shrine_f2_respawn_1", "archetype": "cave_bat", "level": 6, "pos": Vector2i(8, 8), "respawn_mode": "RESPAWN_ON_REENTRY"},
				],
				3: [
					{"spawn_uid": "shrine_f3_gold", "archetype": "golden_slime", "level": 10, "pos": Vector2i(16, 7), "respawn_mode": "FIXED_ONCE"},
					{"spawn_uid": "shrine_f3_respawn_1", "archetype": "shadow_slime", "level": 9, "pos": Vector2i(11, 7), "respawn_mode": "RESPAWN_ON_REENTRY"},
				],
			},
		},
		{
			"id": "mine_dungeon", "name": "地下鉱山", "group": "中盤", "mode": "RANDOM",
			"floors": 12, "is_infinite": false, "base_level": 6, "level_step": 1,
			"width": 26, "height": 18, "enemy_count": 14,
			"pool": ["fire_knight", "thunder_slime", "shadow_slime", "orc_warrior", "stone_golem"],
			"items": ["stone", "iron_ore", "fire_ore"],
		},
		{
			"id": "ice_cave", "name": "氷結洞窟", "group": "中盤", "mode": "RANDOM",
			"floors": 15, "is_infinite": false, "base_level": 12, "level_step": 2,
			"width": 26, "height": 18, "enemy_count": 15,
			"pool": ["blue_slime", "king_carrier", "heal_slime", "stone_golem"],
			"items": ["ice_crystal", "stone", "herb"],
		},
		{
			"id": "swarm_valley", "name": "大群の渓谷", "group": "特殊", "mode": "RANDOM",
			"floors": 10, "is_infinite": false, "base_level": 8, "level_step": 2,
			"width": 32, "height": 24, "enemy_count": 40,
			"pool": ["green_slime", "blue_slime", "fire_knight", "goblin", "orc_warrior"],
			"items": ["herb", "iron_ore", "seed"],
		},
		{
			"id": "dimentia", "name": "dimentia", "group": "無限", "mode": "RANDOM",
			"floors": 0, "is_infinite": true, "base_level": 1, "level_step": 0,
			"width": 28, "height": 20, "enemy_count": 16,
			"pool": ["green_slime", "blue_slime", "fire_knight", "thunder_slime", "shadow_slime", "metal_slime", "orc_warrior", "stone_golem", "flame_drake", "abyss_lord"],
			"items": ["herb", "iron_ore", "ice_crystal", "fire_ore", "big_log"],
		},
	]
	# 目標30ダンジョン構成（§22）を満たす残り23ダンジョンをデータ生成
	var extras: Array = [
		["wind_hill", "風の丘", "序盤", "RANDOM", 4, 2, ["green_slime", "carrier_slime"], ["seed", "branch"]],
		["river_bank", "せせらぎ水辺", "序盤", "RANDOM", 5, 3, ["blue_slime", "green_slime"], ["herb", "stone"]],
		["old_bridge", "古びた橋跡", "序盤", "FIXED", 3, 4, ["goblin", "carrier_slime"], ["branch", "stone"]],
		["mushroom_wood", "茸の樹海", "中盤", "RANDOM", 10, 7, ["green_slime", "heal_slime", "cave_bat"], ["herb", "seed", "big_log"]],
		["rust_quarry", "赤錆の採石場", "中盤", "RANDOM", 12, 9, ["fire_knight", "stone_golem"], ["stone", "iron_ore"]],
		["thunder_plain", "雷鳴の平原", "中盤", "RANDOM", 12, 11, ["thunder_slime", "orc_warrior"], ["stone", "iron_ore"]],
		["fog_marsh", "霧の沼地", "中盤", "RANDOM", 14, 13, ["shadow_slime", "blue_slime", "cave_bat"], ["herb", "ice_crystal"]],
		["sunken_crypt", "水没の地下墓", "中盤", "FIXED", 5, 14, ["shadow_slime", "heal_slime"], ["stone", "ice_crystal"]],
		["amber_tunnel", "琥珀の坑道", "中盤", "RANDOM", 15, 16, ["king_carrier", "metal_slime", "stone_golem"], ["iron_ore", "stone"]],
		["volcano", "灼熱火山", "終盤", "RANDOM", 25, 22, ["fire_knight", "flame_drake", "metal_slime"], ["fire_ore", "iron_ore"]],
		["frost_spire", "凍てつく尖塔", "終盤", "RANDOM", 25, 26, ["blue_slime", "king_carrier", "stone_golem"], ["ice_crystal", "iron_ore"]],
		["night_citadel", "常夜の城塞", "終盤", "RANDOM", 30, 32, ["shadow_slime", "orc_warrior", "abyss_lord"], ["stone", "iron_ore"]],
		["ancient_ruin", "古代遺跡", "終盤", "RANDOM", 30, 36, ["metal_slime", "stone_golem", "prism_slime"], ["stone", "ice_crystal", "fire_ore"]],
		["star_well", "星見の縦穴", "終盤", "RANDOM", 28, 42, ["thunder_slime", "flame_drake"], ["ice_crystal", "fire_ore"]],
		["dragon_nest", "竜の巣窟", "終盤", "RANDOM", 25, 48, ["flame_drake", "abyss_lord", "fire_knight"], ["fire_ore", "big_log"]],
		["crown_sanctum", "王冠の聖域", "終盤", "RANDOM", 30, 55, ["golden_slime", "metal_slime", "abyss_lord"], ["iron_ore", "ice_crystal"]],
		["old_fortress", "旧王城跡", "ストーリー", "FIXED", 4, 15, ["fire_knight", "orc_warrior"], ["iron_ore", "stone"]],
		["royal_vault", "王家の宝物庫", "ストーリー", "FIXED", 3, 25, ["metal_slime", "king_carrier"], ["iron_ore", "fire_ore"]],
		["mirror_hall", "鏡の回廊", "ストーリー", "FIXED", 5, 35, ["prism_slime", "shadow_slime"], ["ice_crystal", "fire_ore"]],
		["eclipse_gate", "蝕の門", "ストーリー", "FIXED", 5, 45, ["abyss_lord", "shadow_slime"], ["stone", "fire_ore"]],
		["hidden_garden", "隠れ庭園", "隠し", "RANDOM", 50, 20, ["heal_slime", "golden_slime", "carrier_slime"], ["herb", "seed", "big_log"]],
		["metal_canyon", "鋼鉄の峡谷", "隠し", "RANDOM", 50, 40, ["metal_slime", "stone_golem"], ["iron_ore", "stone"]],
		["abyss_rift", "深淵の裂け目", "隠し", "RANDOM", 99, 60, ["abyss_lord", "flame_drake", "prism_slime"], ["fire_ore", "ice_crystal"]],
	]
	for e in extras:
		var entry: Dictionary = {
			"id": e[0], "name": e[1], "group": e[2], "mode": e[3],
			"floors": e[4], "is_infinite": false, "base_level": e[5], "level_step": 2,
			"width": 26, "height": 18, "enemy_count": 8, "pool": e[6], "items": e[7],
		}
		if String(e[3]) == "FIXED":
			entry["fixed_spawns"] = {
				1: [
					{"spawn_uid": "%s_boss_1" % e[0], "archetype": e[6][0], "level": int(e[5]) + 2, "pos": Vector2i(18, 6), "respawn_mode": "FIXED_ONCE"},
					{"spawn_uid": "%s_guard_1" % e[0], "archetype": e[6][min(1, e[6].size() - 1)], "level": int(e[5]), "pos": Vector2i(12, 9), "respawn_mode": "RESPAWN_ON_REENTRY"},
				],
			}
		list.append(entry)
	return list

static func get_dungeon_by_id(dungeon_id: String) -> Dictionary:
	for d in get_dungeons():
		if String(d["id"]) == dungeon_id:
			return d
	return get_dungeons()[0]

static func calc_enemy_level(dungeon: Dictionary, floor_num: int) -> int:
	## dimentia: 階層数 ÷ 2（切り捨て、最低1）。敵には味方上限Lv99を適用しない（§23, §24）
	if bool(dungeon.get("is_infinite", false)):
		return maxi(1, int(floor_num / 2))
	return maxi(1, int(dungeon["base_level"]) + (floor_num - 1) * int(dungeon["level_step"]))

const ACHIEVEMENTS: Array = [
	{"id": "first_kill", "title": "初陣の王", "desc": "敵を1体撃破する", "metric": "total_kills", "target": 1},
	{"id": "slayer_10", "title": "討伐隊の指揮官", "desc": "累計10体撃破する", "metric": "total_kills", "target": 10},
	{"id": "slayer_100", "title": "百戦錬磨のスライム王", "desc": "累計100体撃破する", "metric": "total_kills", "target": 100},
	{"id": "first_recruit", "title": "最初の仲間", "desc": "スライムを1体仲間にする", "metric": "total_recruits", "target": 1},
	{"id": "army_10", "title": "スライム小隊", "desc": "累計10体仲間にする", "metric": "total_recruits", "target": 10},
	{"id": "army_50", "title": "スライム大軍団", "desc": "累計50体仲間にする", "metric": "total_recruits", "target": 50},
	{"id": "dimentia_10", "title": "無限迷宮の探求者", "desc": "dimentia 10Fに到達する", "metric": "deepest_dimentia", "target": 10},
	{"id": "dimentia_50", "title": "深層の覇者", "desc": "dimentia 50Fに到達する", "metric": "deepest_dimentia", "target": 50},
	{"id": "boss_hunter", "title": "古の守護者討伐", "desc": "固定強敵(FIXED_ONCE)を1体討伐する", "metric": "defeated_fixed_spawns", "target": 1},
	{"id": "chest_finder", "title": "王国のトレジャーハンター", "desc": "初回イベント/宝箱を1件発見する", "metric": "triggered_events", "target": 1},
]
