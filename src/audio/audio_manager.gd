class_name AudioManager
extends Node
## BGM・効果音再生マネージャ（演出層に閉じ込めて §10 の再生速度不変性を維持）

const BGM_PATHS: Dictionary = {
	"kingdom": "res://assets/audio/bgm/kingdom.wav",
	"dungeon_meadow": "res://assets/audio/bgm/dungeon_meadow.wav",
	"dungeon_deep": "res://assets/audio/bgm/dungeon_deep.wav",
	"dungeon_dimentia": "res://assets/audio/bgm/dungeon_dimentia.wav",
	"game_over": "res://assets/audio/bgm/game_over.wav",
}

const SFX_PATHS: Dictionary = {
	"move": "res://assets/audio/sfx/move.wav",
	"attack": "res://assets/audio/sfx/attack.wav",
	"skill_royal_order": "res://assets/audio/sfx/skill_royal_order.wav",
	"skill_crown_flare": "res://assets/audio/sfx/skill_crown_flare.wav",
	"skill_heal": "res://assets/audio/sfx/skill_heal.wav",
	"damage": "res://assets/audio/sfx/damage.wav",
	"pickup": "res://assets/audio/sfx/pickup.wav",
	"throw": "res://assets/audio/sfx/throw.wav",
	"stairs": "res://assets/audio/sfx/stairs.wav",
	"recruit": "res://assets/audio/sfx/recruit.wav",
	"quest_complete": "res://assets/audio/sfx/quest_complete.wav",
	"level_up": "res://assets/audio/sfx/level_up.wav",
	"ally_dead": "res://assets/audio/sfx/ally_dead.wav",
	"ui_click": "res://assets/audio/sfx/ui_click.wav",
}

const LOOPING_BGMS: Array = ["kingdom", "dungeon_meadow", "dungeon_deep", "dungeon_dimentia"]
const SFX_POOL_SIZE: int = 8

var muted: bool = false
var bgm_volume_db: float = -8.0
var sfx_volume_db: float = -4.0
var current_bgm_key: String = ""
var _bgm_player: AudioStreamPlayer
var _sfx_pool: Array = []
var _sfx_idx: int = 0
var _stream_cache: Dictionary = {}

func _ready() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.volume_db = bgm_volume_db
	add_child(_bgm_player)
	for _i in range(SFX_POOL_SIZE):
		var sp := AudioStreamPlayer.new()
		sp.volume_db = sfx_volume_db
		add_child(sp)
		_sfx_pool.append(sp)

static func resolve_bgm_for_location(dungeon_id: String, dungeon_group: String = "") -> String:
	if dungeon_id == "kingdom" or dungeon_id == "":
		return "kingdom"
	if dungeon_id == "dimentia":
		return "dungeon_dimentia"
	if dungeon_group in ["序盤"] or dungeon_id in ["meadow", "forest", "wind_hill", "river_bank", "old_bridge"]:
		return "dungeon_meadow"
	return "dungeon_deep"

func set_muted(flag: bool) -> void:
	muted = flag
	if _bgm_player != null:
		_bgm_player.stream_paused = muted

func set_bgm_volume_linear(val: float) -> void:
	var clamped: float = clampf(val, 0.0, 1.0)
	bgm_volume_db = -60.0 if clamped <= 0.01 else linear_to_db(clamped * 0.5)
	if _bgm_player != null:
		_bgm_player.volume_db = bgm_volume_db

func load_audio_stream(res_path: String) -> AudioStream:
	if _stream_cache.has(res_path):
		return _stream_cache[res_path]
	if not ResourceLoader.exists(res_path):
		return null
	var stream := load(res_path) as AudioStream
	if stream != null:
		_stream_cache[res_path] = stream
	return stream

func play_bgm(key: String) -> bool:
	if not BGM_PATHS.has(key):
		return false
	if current_bgm_key == key and _bgm_player != null and _bgm_player.playing:
		return true
	current_bgm_key = key
	if _bgm_player == null:
		return true
	var stream := load_audio_stream(String(BGM_PATHS[key]))
	if stream == null:
		return false
	if stream is AudioStreamWAV and LOOPING_BGMS.has(key):
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.data.size() / 2)
	_bgm_player.stream = stream
	_bgm_player.volume_db = bgm_volume_db
	_bgm_player.play()
	_bgm_player.stream_paused = muted
	return true

func play_bgm_for_dungeon(dungeon_info: Dictionary) -> void:
	var key := resolve_bgm_for_location(String(dungeon_info.get("id", "kingdom")), String(dungeon_info.get("group", "")))
	play_bgm(key)

func play_sfx(key: String) -> bool:
	if muted or not SFX_PATHS.has(key) or _sfx_pool.is_empty():
		return false
	var stream := load_audio_stream(String(SFX_PATHS[key]))
	if stream == null:
		return false
	var player: AudioStreamPlayer = _sfx_pool[_sfx_idx]
	_sfx_idx = (_sfx_idx + 1) % _sfx_pool.size()
	player.stream = stream
	player.volume_db = sfx_volume_db
	player.play()
	return true

func play_events_sfx(events: Array) -> void:
	## TurnEngineイベント列から代表的な効果音だけを1〜2音鳴らす（大量仲間時も耳が壊れない設計）
	var played: Dictionary = {}
	for ev in events:
		var kind: String = String(ev.get("kind", ""))
		match kind:
			"king_dead":
				play_bgm("game_over")
				return
			"ally_dead":
				if not played.has("ally_dead"):
					play_sfx("ally_dead")
					played["ally_dead"] = true
			"recruit":
				if not played.has("recruit"):
					play_sfx("recruit")
					played["recruit"] = true
			"skill_fx":
				var fx: String = String(ev.get("fx", ""))
				if fx == "royal_order" and not played.has("skill"):
					play_sfx("skill_royal_order")
					played["skill"] = true
				elif fx == "crown_flare" and not played.has("skill"):
					play_sfx("skill_crown_flare")
					played["skill"] = true
				elif fx == "heal" and not played.has("skill"):
					play_sfx("skill_heal")
					played["skill"] = true
			"attack":
				var is_ally_def: bool = bool(ev.get("defender_is_ally", false))
				var sfx_k: String = "damage" if is_ally_def else "attack"
				if not played.has(sfx_k):
					play_sfx(sfx_k)
					played[sfx_k] = true
			"heal":
				if not played.has("heal") and int(ev.get("amount", 0)) > 0:
					play_sfx("skill_heal")
					played["heal"] = true
			"pickup":
				if not played.has("pickup"):
					play_sfx("pickup")
					played["pickup"] = true
			"throw_catch", "throw_hit", "throw_drop":
				if not played.has("throw"):
					play_sfx("throw")
					played["throw"] = true
			"floor", "return":
				if not played.has("stairs"):
					play_sfx("stairs")
					played["stairs"] = true
			"move":
				if bool(ev.get("is_king", false)) and not played.has("move"):
					play_sfx("move")
					played["move"] = true
